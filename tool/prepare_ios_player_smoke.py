"""Build the minimal simulator target from the app's resolved Dart packages."""
import json
from pathlib import Path
import shutil
import sys
from urllib.parse import urljoin, urlparse
from urllib.request import url2pathname


def prepare(host: Path) -> None:
    root = Path(__file__).resolve().parent.parent
    config = root / ".dart_tool/package_config.json"
    packages = {p["name"]: p for p in json.loads(config.read_text(encoding="utf-8"))["packages"]}
    language = packages["PiliPlus"]["languageVersion"]
    source = root / "lib/plugin/pl_player"
    modules = [
        "widgets/app_bar_ani.dart", "widgets/common_btn.dart",
        "widgets/play_pause_btn.dart", "models/play_status.dart",
        "ios_native/foreground_recovery.dart",
        "ios_native/mpv_player.dart", "ios_native/player_wire.dart", "ios_native/options.dart",
        "ios_native/playback_route.dart", "ios_native/presentation.dart", "output/subtitle_clock.dart",
        "ios_native/sdr_output.dart", "ios_native/viewport.dart", "ios_native/native_dash.dart",
        "hdr/diagnostics_sanitizer.dart", "hdr/hevc_color.dart",
        "hdr/avc_color.dart", "hdr/nal_reader.dart",
        "output/system_input.dart", "output/system_player.dart",
    ]
    modules.extend(p.relative_to(source) for p in (source / "output/dash").glob("*.dart"))

    def copy_dart(original: Path, target: Path) -> None:
        target.parent.mkdir(exist_ok=True, parents=True)
        dart = original.read_text(encoding="utf-8")
        dart = dart.replace("package:PiliPlus/plugin/pl_player/", "package:player_smoke/")
        dart = dart.replace("package:PiliPlus/common/widgets/svg/play_icon.dart",
                            "package:player_smoke/play_icon.dart")
        dart = dart.replace("package:PiliPlus/common/widgets/view_safe_area.dart",
                            "package:player_smoke/view_safe_area.dart")
        target.write_text(dart, encoding="utf-8")

    if host.resolve() == root:
        raise ValueError("Use a separate simulator target directory")
    copy_dart(root / "tool/ios_player_smoke.dart", host / "lib/main.dart")
    copy_dart(root / "tool/ios_player_flutter_controls.dart", host / "lib/ios_player_flutter_controls.dart")
    copy_dart(root / "lib/common/widgets/svg/play_icon.dart", host / "lib/play_icon.dart")
    copy_dart(root / "lib/common/widgets/view_safe_area.dart", host / "lib/view_safe_area.dart")
    for name in modules:
        copy_dart(source / name, host / "lib" / name)
    (host / "ios").mkdir(exist_ok=True)
    shutil.copyfile(root / "ios/Podfile", host / "ios/Podfile")
    shutil.copyfile(root / "pubspec.lock", host / "pubspec.lock")
    shutil.copytree(root / "assets/images/paycoins", host / "assets/images/paycoins", dirs_exist_ok=True)
    for path in ("assets/images/loading.webp", "assets/images/loading.png"):
        shutil.copyfile(root / path, host / path)
    deps = {"flutter": {"sdk": "flutter"}}
    for name in ("material_ui", "media_kit", "media_kit_video", "media_kit_native_event_loop", "media_kit_libs_ios_video"):
        uri = urljoin(config.as_uri(), packages[name]["rootUri"])
        deps[name] = {"path": url2pathname(urlparse(uri).path)}
    spec = {
        "name": "player_smoke", "publish_to": "none",
        "environment": {"sdk": f"^{language}.0"},
        "flutter": {"uses-material-design": True, "assets": ["assets/images/paycoins/", "assets/images/loading.webp", "assets/images/loading.png"]},
        "dependencies": deps,
        "dependency_overrides": {"media_kit": deps["media_kit"]},
    }
    (host / "pubspec.yaml").write_text(json.dumps(spec, indent=2), encoding="utf-8")


if __name__ == "__main__":
    prepare(Path(sys.argv[1]))
