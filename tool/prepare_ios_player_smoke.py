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
        "ios_native/mpv_player.dart", "ios_native/player_wire.dart", "ios_native/options.dart",
        "ios_native/sdr_output.dart", "ios_native/viewport.dart", "ios_native/native_dash.dart",
        "hdr/diagnostics_sanitizer.dart", "hdr/hevc_color.dart",
        "hdr/avc_color.dart", "hdr/nal_reader.dart",
        "output/system_input.dart", "output/system_player.dart",
    ]
    modules.extend(p.relative_to(source) for p in (source / "output/dash").glob("*.dart"))

    def copy_dart(original: Path, target: Path) -> None:
        target.parent.mkdir(exist_ok=True, parents=True)
        dart = original.read_text(encoding="utf-8")
        target.write_text(dart.replace("package:PiliPlus/plugin/pl_player/", "package:player_smoke/"),
                          encoding="utf-8")

    if host.resolve() == root:
        raise ValueError("Use a separate simulator target directory")
    copy_dart(root / "tool/ios_player_smoke.dart", host / "lib/main.dart")
    for name in modules:
        copy_dart(source / name, host / "lib" / name)
    (host / "ios").mkdir(exist_ok=True)
    shutil.copyfile(root / "ios/Podfile", host / "ios/Podfile")
    shutil.copyfile(root / "pubspec.lock", host / "pubspec.lock")
    shutil.copytree(root / "assets/images/paycoins", host / "assets/images/paycoins", dirs_exist_ok=True)
    shutil.copyfile(root / "assets/images/loading.webp", host / "assets/images/loading.webp")
    deps = {"flutter": {"sdk": "flutter"}}
    for name in ("media_kit", "media_kit_video", "media_kit_native_event_loop", "media_kit_libs_ios_video"):
        uri = urljoin(config.as_uri(), packages[name]["rootUri"])
        deps[name] = {"path": url2pathname(urlparse(uri).path)}
    spec = {
        "name": "player_smoke", "publish_to": "none",
        "environment": {"sdk": f"^{language}.0"},
        "flutter": {"uses-material-design": True, "assets": ["assets/images/paycoins/", "assets/images/loading.webp"]},
        "dependencies": deps,
        "dependency_overrides": {"media_kit": deps["media_kit"]},
    }
    (host / "pubspec.yaml").write_text(json.dumps(spec, indent=2), encoding="utf-8")


if __name__ == "__main__":
    prepare(Path(sys.argv[1]))
