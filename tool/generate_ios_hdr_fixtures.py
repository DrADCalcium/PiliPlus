"""Rebuild synthetic fMP4 range-test vectors with FFmpeg, libx264 and libx265."""
import json
from pathlib import Path
import struct
import subprocess

OUT = Path(__file__).resolve().parents[1] / "test/fixtures/ios"


def encode(name, source, options, *, streaming=False, delayed=False, fragment_us=1_000_000):
    path = OUT / (name + ".mp4")
    moov_mode = "delay_moov" if delayed else "empty_moov"
    subprocess.run([
        "ffmpeg", "-nostdin", "-v", "error", "-y", "-f", "lavfi", "-i", source,
        "-map_metadata", "-1", "-fflags", "+bitexact", *options, "-movflags",
        moov_mode + "+default_base_moof+global_sidx+frag_keyframe+skip_trailer",
        "-frag_duration", str(fragment_us), str(path)
    ], check=True)
    # Drop the muxer-specific user metadata. Padding keeps every offset intact.
    data = bytearray(path.read_bytes())
    moov = data.index(b"moov") - 4
    end = moov + int.from_bytes(data[moov:moov + 4], "big")
    pos = moov + 8
    while pos < end:
        size = int.from_bytes(data[pos:pos + 4], "big")
        assert size >= 8 and pos + size <= end
        if not streaming and data[pos + 4:pos + 8] == b"udta":
            data[pos + 4:pos + size] = b"free" + bytes(size - 8)
        pos += size
    # movenc signals starts_with_SAP but omits its type. Declare SAP 1 only
    # for our closed GOPs / independent AAC frames after checking packet flags.
    keyframes = [int(p["pos"]) for p in json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_packets", "-show_entries",
        "packet=pos,flags", "-of", "json", str(path)
    ]))["packets"] if "K" in p["flags"]]
    idx = data.index(b"sidx", end) - 4
    assert data[idx + 8] == 1
    pos = idx + int.from_bytes(data[idx:idx + 4], "big")
    for entry in range(idx + 40, pos, 12):
        assert data[pos + 4:pos + 8] == b"moof"
        payload = pos + int.from_bytes(data[pos:pos + 4], "big") + 8
        assert payload in keyframes and data[entry + 8] in (0x80, 0x90)
        data[entry + 8] = 0x90
        pos += int.from_bytes(data[entry:entry + 4], "big")
    assert pos == len(data)
    if streaming:
        # Include the empty track extension and user metadata seen in DASH.
        # All media offsets are moof-relative, and sidx follows the init.
        mvex = data.index(b"mvex", moov, end) - 4
        size = struct.unpack_from(">I", data, mvex)[0]
        trep = struct.pack(">I4sII", 16, b"trep", 0, 1)
        data[mvex + size:mvex + size] = trep
        struct.pack_into(">I", data, mvex, size + len(trep))
        struct.pack_into(">I", data, moov, end - moov + len(trep))
        assert b"udta" in data[:end + len(trep)]
    path.write_bytes(data)
    return json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", str(path)
    ]))["streams"][0]


def sdr60():
    # Synthetic moving rectangle, B-frames and 16/17 ms packet durations.
    video = encode(
        "avc60",
        "color=size=1920x1080:rate=60:color=0x0a2645:duration=2[bg];"
        "color=size=220x220:rate=60:color=0xf5aa2c:duration=2[box];"
        "[bg][box]overlay=x='t*825+24':y=410:shortest=1,"
        "settb=1/1000,setpts=round(N*1000/60)",
        ["-fps_mode", "passthrough", "-enc_time_base", "1:1000",
         "-video_track_timescale", "16000", "-c:v", "libx264", "-preset", "veryfast",
         "-pix_fmt", "yuv420p", "-tag:v", "avc1", "-color_range", "tv",
         "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709",
         "-x264-params", "threads=2:bframes=3:keyint=60:scenecut=0:open-gop=0:"
         "colorprim=bt709:transfer=bt709:colormatrix=bt709"],
        streaming=True, delayed=True,
    )
    assert video["has_b_frames"] and video["avg_frame_rate"] == "60/1"
    assert b"elst" in (OUT / "avc60.mp4").read_bytes()
    audio = encode(
        "silence", "anullsrc=channel_layout=stereo:sample_rate=48000:duration=1.98",
        ["-c:a", "aac", "-b:a", "96k"], streaming=True,
    )
    assert audio["codec_name"] == "aac" and audio["channels"] == 2


def portrait60():
    # A 23.7 s portrait clip with five 5 s / partial segments. Use the
    # source time base so samples alternate between 266 and 267 ticks.
    encode(
        "portrait60",
        "color=size=1080x1920:rate=60:color=0x0a2645:duration=23.7[bg];"
        "color=size=160x160:rate=60:color=0xf5aa2c:duration=23.7[box];"
        "[bg][box]overlay=x=460:y='100+t*60':shortest=1",
        ["-fps_mode", "passthrough", "-video_track_timescale", "16000",
         "-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuv420p",
         "-tag:v", "avc1", "-color_range", "tv", "-color_primaries", "bt709",
         "-color_trc", "bt709", "-colorspace", "bt709", "-x264-params",
         "threads=2:bframes=3:keyint=300:scenecut=0:open-gop=0:"
         "colorprim=bt709:transfer=bt709:colormatrix=bt709"],
        streaming=True, delayed=True, fragment_us=5_000_000,
    )
    # End the last displayed sample one tick later, as seen in an online
    # VFR stream. Keep tfdt, sample sizes and the whole decode timeline.
    path = OUT / "portrait60.mp4"
    data = bytearray(path.read_bytes())
    index = data.index(b"sidx") - 4
    assert struct.unpack_from(">I", data, index)[0] == 100
    last_duration = index + 40 + 4 * 12 + 4
    assert struct.unpack_from(">I", data, last_duration)[0] == 59200
    run = data.rindex(b"trun") + 4
    assert struct.unpack_from(">II", data, run) == (0xb05, 222)
    last_offset = run + 24 + 221 * 12
    assert struct.unpack_from(">I", data, last_offset)[0] == 533
    struct.pack_into(">I", data, last_duration, 59201)
    struct.pack_into(">I", data, last_offset, 534)
    path.write_bytes(data)
    encode(
        "silence24", "anullsrc=channel_layout=stereo:sample_rate=44100:duration=23.67",
        ["-c:a", "aac", "-b:a", "96k"], streaming=True, fragment_us=5_000_000,
    )


def avc_control():
    stream = encode(
        "avc", "testsrc2=size=160x96:rate=25:duration=2",
        ["-c:v", "libx264", "-preset", "fast", "-pix_fmt", "yuv420p",
         "-tag:v", "avc1", "-color_range", "tv", "-color_primaries", "bt709",
         "-color_trc", "bt709", "-colorspace", "bt709", "-x264-params",
         "threads=1:bframes=0:keyint=25:scenecut=0:open-gop=0:"
         "colorprim=bt709:transfer=bt709:colormatrix=bt709"]
    )
    assert stream["codec_name"] == "h264" and stream["color_transfer"] == "bt709"
    print("avc", stream["profile"], stream["color_primaries"], stream["duration"])


if __name__ == "__main__":
    avc_control()
    sdr60()
    portrait60()
    # Legal-range *code values* with a moving marker. No SDR footage is relabelled.
    for name, transfer in (("pq", "smpte2084"), ("hlg", "arib-std-b67")):
        stream = encode(
            name,
            "nullsrc=size=160x90:rate=25:duration=2,format=yuv420p10le,"
            "geq=lum='if(lt(abs(X-3*N),2),940,64+876*X/(W-1))':cb=512:cr=512",
            ["-c:v", "libx265", "-preset", "fast", "-pix_fmt", "yuv420p10le",
             "-tag:v", "hvc1", "-color_range", "tv", "-color_primaries", "bt2020",
             "-color_trc", transfer, "-colorspace", "bt2020nc", "-x265-params",
             "log-level=error:pools=1:frame-threads=1:info=0:bframes=0:keyint=25:"
             f"scenecut=0:open-gop=0:colorprim=9:colormatrix=9:transfer={16 if name == 'pq' else 18}"]
        )
        assert stream["profile"] == "Main 10" and stream["color_transfer"] == transfer
        assert stream["color_primaries"] == "bt2020" and stream["pix_fmt"] == "yuv420p10le"
        print(name, stream["profile"], stream["color_primaries"], transfer)
    audio = encode("aac", "sine=frequency=440:sample_rate=48000:duration=1.98",
                   ["-c:a", "aac", "-b:a", "32k"])
    assert audio["codec_name"] == "aac"
    print("audio", audio["profile"], audio["duration"])
