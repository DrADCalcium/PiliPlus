"""Exercise a packaged libmpv against local test clips in a hidden Win32 host."""
import argparse
import ctypes as c
from ctypes import wintypes as w
import hashlib
import json
from pathlib import Path
import time
import tempfile
import threading


def host_window(ready, stop, x, y):
    user = c.windll.user32
    user.CreateWindowExW.restype = w.HWND
    hwnd = user.CreateWindowExW(0x08000080, "STATIC", "", 0x80000000,
                                x, y, 640, 360, None, None, None, None)
    ready.append(hwnd)
    msg = w.MSG()
    while not stop.wait(.01):
        while user.PeekMessageW(c.byref(msg), None, 0, 0, 1):
            user.TranslateMessage(c.byref(msg))
            user.DispatchMessageW(c.byref(msg))
    user.DestroyWindow(w.HWND(hwnd))


def verify_dolby(read, hwnd, x, y, sdr_x, seconds):
    # Inspect fresh renders, not only the source metadata. A move should
    # renegotiate the target without interrupting the existing media.
    duration = float(read('duration'))
    limit = min(duration, seconds) if seconds else duration
    deadline = time.monotonic() + limit + 30
    samples = 0
    metadata = set()
    on_sdr = False
    settle = 0
    while time.monotonic() < deadline:
        position = float(read('time-pos') or 0)
        if sdr_x is not None:
            expected = limit / 3 <= position < limit * 2 / 3
            if expected != on_sdr:
                on_sdr = expected
                if not c.windll.user32.SetWindowPos(
                        w.HWND(hwnd), None, sdr_x if on_sdr else x, y,
                        640, 360, 0x14):
                    raise RuntimeError('Could not move the video host')
                settle = time.monotonic() + 1
        passes = json.loads(read('vo-passes') or '{}')
        reshape = any('reshaping' in p['desc'].split(', ')
                      for p in passes.get('fresh', []))
        if (not reshape or read('current-vo') != 'gpu-next'
                or read('video-out-params/colormatrix') != 'dolbyvision'
                or read('video-out-params/gamma') != 'pq'):
            raise RuntimeError(f'Dolby mapping missing at {position:.3f}s')
        target = (read('video-target-params/gamma'), read('video-target-params/primaries'))
        valid = (target[0] in ('srgb', 'gamma2.2', 'gamma2.4', 'bt.1886')
                 and target[1] == 'bt.709') if on_sdr else target == ('pq', 'bt.2020')
        if time.monotonic() >= settle and not valid:
            raise RuntimeError(f'Unexpected target {target} at {position:.3f}s')
        metadata.add((read('video-params/max-pq-y'), read('video-params/avg-pq-y')))
        samples += 1
        if read('eof-reached') == 'yes' or (seconds and position >= seconds):
            print('Dolby Vision', position, 'samples', samples, 'PQ pairs', len(metadata),
                  'drops', read('frame-drop-count'), flush=True)
            return
        time.sleep(.25)
    raise RuntimeError('Dolby Vision playback timed out')


def run(dll, clips, x, y, base_layer, dv, software, rounds, sdr_x, seconds):
    print("DLL SHA256", hashlib.sha256(dll.read_bytes()).hexdigest())
    lib = c.CDLL(str(dll.resolve()))
    ptr, string = c.c_void_p, c.c_char_p

    def bind(name, result, *args):
        fn = getattr(lib, 'mpv_' + name)
        fn.restype, fn.argtypes = result, args
        return fn

    ctx = bind('create', ptr)()
    if not ctx:
        raise RuntimeError('mpv_create failed')
    option = bind('set_option_string', c.c_int, ptr, string, string)
    get = bind('get_property_string', ptr, ptr, string)
    free = bind('free', None, ptr)
    command = bind('command', c.c_int, ptr, c.POINTER(string))

    def read(key):
        data = get(ctx, key.encode())
        if not data:
            return ''
        value = c.string_at(data).decode(errors='replace')
        free(data)
        return value

    ready, stop = [], threading.Event()
    thread = threading.Thread(target=host_window, args=(ready, stop, x, y), daemon=True)
    thread.start()
    with tempfile.TemporaryDirectory() as folder:
        log = Path(folder, 'gpu.log')
        try:
            while not ready and thread.is_alive():
                time.sleep(.01)
            if not ready or not ready[0]:
                raise RuntimeError('CreateWindow failed')
            for key, value in {'config': 'no', 'wid': str(ready[0]), 'vo': 'gpu-next',
                               'gpu-api': 'd3d11', 'hwdec': 'no' if software else 'd3d11va',
                               'audio': 'no',
                               'keep-open': 'yes', 'target-colorspace-hint': 'yes',
                               **({'vf': 'format=dolbyvision=no'} if base_layer else {}),
                               'log-file': str(log)}.items():
                if option(ctx, key.encode(), value.encode()) < 0:
                    raise RuntimeError('mpv rejected ' + key)
            if bind('initialize', c.c_int, ptr)(ctx) < 0:
                raise RuntimeError('mpv_initialize failed')
            print(read('mpv-version'), read('ffmpeg-version'))
            for index, clip in enumerate(clips * rounds):
                if not clip.is_file():
                    raise ValueError('Expected a local file')
                if command(ctx, (string * 4)(b'loadfile', str(clip.resolve()).encode(),
                                             b'replace', None)) < 0:
                    raise RuntimeError('loadfile failed')
                # keep-open leaves the player paused after reaching EOF.
                if command(ctx, (string * 4)(b'set', b'pause', b'no', None)) < 0:
                    raise RuntimeError('Could not resume playback')
                deadline = time.monotonic() + 10
                while time.monotonic() < deadline:
                    if read('path') == str(clip.resolve()) and read('current-vo') and float(read('time-pos') or 0) > .1:
                        break
                    time.sleep(.05)
                else:
                    raise RuntimeError('No playback progress')
                print(index + 1, {key: read(key) for key in (
                    'current-vo', 'hwdec-current', 'video-params/gamma',
                    'video-out-params/gamma', 'video-out-params/colormatrix',
                    'video-target-params/gamma', 'video-target-params/primaries',
                    'vo-configured', 'video-frame-info/picture-type', 'frame-drop-count')})
                if dv:
                    verify_dolby(read, ready[0], x, y, sdr_x, seconds)
                if command(ctx, (string * 2)(b'stop', None)) < 0:
                    raise RuntimeError('stop failed')
                deadline = time.monotonic() + 5
                while read('path') or read('current-vo'):
                    if time.monotonic() > deadline:
                        raise RuntimeError('Output did not detach')
                    time.sleep(.025)
        finally:
            bind('terminate_destroy', None, ptr)(ctx)
            stop.set()
            thread.join(2)
            if log.exists():
                for line in log.read_text(errors='replace').splitlines():
                    if 'vo/gpu-next/' in line and 'color-profile' not in line and any(t in line.lower() for t in
                            ('swapchain', 'swap chain', 'color space', 'colorspace',
                             'libplacebo version', 'dxgi_format', 'd3d11 device')):
                        print(line)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('dll', type=Path)
    parser.add_argument('clips', nargs='+', type=Path)
    parser.add_argument('--x', type=int, default=0)
    parser.add_argument('--y', type=int, default=0)
    parser.add_argument('--software', action='store_true', help='Use software decoding')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--base-layer', action='store_true',
                      help='Disable DV metadata on verified compatible clips')
    mode.add_argument('--dv', '--profile5', action='store_true',
                      help='Check Dolby reshaping and output through end of clip')
    parser.add_argument('--sdr-x', type=int, help='Move to SDR for the middle third of each DV run')
    parser.add_argument('--rounds', type=int, default=1, help='Repeat the clip sequence')
    parser.add_argument('--seconds', type=int, help='Limit each DV run to N seconds')
    args = parser.parse_args()
    if args.rounds < 1 or (args.seconds is not None and args.seconds < 6):
        parser.error('Expected positive rounds and at least six seconds')
    if not args.dv and (args.sdr_x is not None or args.seconds is not None):
        parser.error('--sdr-x and --seconds require --dv')
    run(**vars(args))
