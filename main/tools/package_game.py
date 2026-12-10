"""One-command cross-platform packager for TURN (Linux, Windows x86_64/ARM64, macOS).

Mirrors the startup pipeline of ./start.sh (prepare -> import -> cook -> export)
so every exported package boots directly into res://ui/menu/menu.tscn and plays
the "How Much" startup video (res://assets/ui/intro/startup_intro.ogv) first.

Windows builds default to Direct3D 12 (project.godot rendering_device/driver.windows="d3d12")
so they run cleanly on both Intel/AMD GPUs and Qualcomm Adreno X1-85 (Surface Pro 11 /
Snapdragon X Windows on ARM, avoiding the Vulkan SPIR-V LLVM 'UNREACHABLE executed!' abort).
"""

from __future__ import annotations

import argparse
import io
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import zipfile

from prepare_game import MAIN, OUTPUT, build as prepare_runtime
from run_turn import find_godot

DEFAULT_OUT = MAIN / "build"
TITLE = "How Much of the World Can You Turn Your Back On"
REQUIRED_GODOT_VERSION = "4.7.2"

PLATFORMS = {
    "linux": {
        "preset": "Linux",
        "artifact": Path("linux") / f"{TITLE}.x86_64",
        "template_release": "linux_release.x86_64",
        "template_debug": "linux_debug.x86_64",
        "executable": True,
    },
    "windows": {
        "preset": "Windows",
        "artifact": Path("windows") / f"{TITLE}.exe",
        "template_release": "windows_release_x86_64.exe",
        "template_debug": "windows_debug_x86_64.exe",
        "executable": False,
    },
    "windows_arm64": {
        "preset": "Windows ARM64",
        "artifact": Path("windows_arm64") / f"{TITLE}.exe",
        "template_release": "windows_release_arm64.exe",
        "template_debug": "windows_debug_arm64.exe",
        "executable": False,
    },
    "macos": {
        "preset": "macOS",
        "artifact": Path("macos") / f"{TITLE}.zip",
        "template_release": "macos.zip",
        "template_debug": "macos.zip",
        "executable": False,
    },
}

PLATFORM_ALIASES = {
    "linux": "linux",
    "win": "windows",
    "windows": "windows",
    "win-x64": "windows",
    "win_x64": "windows",
    "windows-x64": "windows",
    "windows_x86_64": "windows",
    "win-arm64": "windows_arm64",
    "win_arm64": "windows_arm64",
    "winarm64": "windows_arm64",
    "windows-arm64": "windows_arm64",
    "windows_arm64": "windows_arm64",
    "surface": "windows_arm64",
    "mac": "macos",
    "macos": "macos",
    "darwin": "macos",
}

AUTO_WIN_ARM64_KEYS = {"win", "windows", "all"}

REQUIRED_PCK_PATHS = (
    "assets/ui/intro/startup_intro.ogv",
    "assets/ui/menu/level_highlights.ogv",
    "runtime/cooked/shaders/all_materials.res",
    "runtime/media/panopticon/archive/lab_records.json",
)
REQUIRED_PCK_ALTERNATIVES = (
    ("ui/menu/menu.tscn", "ui/menu/menu.tscn.remap"),
    ("assets/icon.png", "assets/icon.png.import"),
)
WINDOWS_ICON_SIZES = (16, 32, 48, 64, 128, 256)
REQUIRED_SCRIPT_BASES = (
    "ui/menu/menu",
    "ui/menu/intro_splash",
    "core/session",
    "core/runtime_cache",
    "core/shader_prewarmer",
)
FORBIDDEN_PCK_EXACT = {
    "ui/loading/startup_window.xaml",
    "runtime/.files.json",
    "runtime/cooked/manifest.json",
}
FORBIDDEN_PCK_PREFIXES = ("tools/", "content/", "docs/", "renders/", "build/")


def resolve_platforms(requested: list[str]) -> tuple[list[str], set[str]]:
    """Return (ordered_platforms, optional_platforms_if_template_present)."""
    if not requested:
        return ["linux", "windows", "windows_arm64", "macos"], {"windows_arm64"}
    selected: list[str] = []
    optional: set[str] = set()
    explicit_arm64 = False
    for raw in requested:
        key = raw.strip().lower()
        if key == "all":
            for plat in ("linux", "windows", "windows_arm64", "macos"):
                if plat not in selected:
                    selected.append(plat)
            if not explicit_arm64:
                optional.add("windows_arm64")
            continue
        plat = PLATFORM_ALIASES.get(key)
        if plat is None:
            valid = ", ".join(sorted([*PLATFORM_ALIASES.keys(), "all"]))
            raise ValueError(f"Unknown platform '{raw}'. Expected one of: {valid}")
        if plat == "windows_arm64":
            explicit_arm64 = True
            optional.discard("windows_arm64")
        if plat not in selected:
            selected.append(plat)
        if key in AUTO_WIN_ARM64_KEYS and "windows_arm64" not in selected:
            selected.append("windows_arm64")
            if not explicit_arm64:
                optional.add("windows_arm64")
    return selected, optional


def resolve_godot(explicit: str | None = None) -> Path:
    godot = find_godot(explicit)
    if godot is None and not explicit:
        fallback = Path("/home/ithea/.local/bin/godot")
        if fallback.is_file():
            godot = fallback.resolve()
    if godot is None:
        raise RuntimeError(
            "Godot 4.7.2 executable not found. Set GODOT_BIN / GODOT or pass --godot /path/to/godot."
        )
    proc = subprocess.run(
        [str(godot), "--version"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        encoding="utf-8",
        errors="replace",
    )
    version = proc.stdout.strip().splitlines()[0] if proc.stdout.strip() else "unknown"
    if proc.returncode != 0 or not version.startswith(f"{REQUIRED_GODOT_VERSION}."):
        raise RuntimeError(
            f"Godot version mismatch at {godot} (expected {REQUIRED_GODOT_VERSION}.x, got '{version}')."
        )
    return godot


def find_templates_dir(godot_version_prefix: str = f"{REQUIRED_GODOT_VERSION}.stable") -> Path | None:
    candidates: list[Path] = []
    xdg_data = os.environ.get("XDG_DATA_HOME")
    if xdg_data:
        candidates.append(Path(xdg_data) / "godot" / "export_templates" / godot_version_prefix)
    candidates.append(Path.home() / ".local" / "share" / "godot" / "export_templates" / godot_version_prefix)
    if sys.platform == "darwin":
        candidates.append(
            Path.home() / "Library" / "Application Support" / "Godot" / "export_templates" / godot_version_prefix
        )
    if os.name == "nt":
        appdata = os.environ.get("APPDATA")
        if appdata:
            candidates.append(Path(appdata) / "Godot" / "export_templates" / godot_version_prefix)
    fallback = Path("/home/ithea/.local/share/godot/export_templates") / godot_version_prefix
    if fallback not in candidates:
        candidates.append(fallback)

    for candidate in candidates:
        if candidate.is_dir():
            return candidate
    return None


def prepare_export_env(
    platforms: list[str], debug: bool, optional_platforms: set[str] | None = None
) -> tuple[list[str], dict[str, str], tempfile.TemporaryDirectory[str] | None]:
    templates_dir = find_templates_dir()
    if templates_dir is None:
        raise RuntimeError(
            f"Godot export templates directory ({REQUIRED_GODOT_VERSION}.stable) not found."
        )
    optional = optional_platforms or set()
    tpl_key = "template_debug" if debug else "template_release"
    active_platforms: list[str] = []
    missing: list[str] = []
    for p in platforms:
        tpl_name = str(PLATFORMS[p][tpl_key])
        if (templates_dir / tpl_name).is_file():
            active_platforms.append(p)
        elif p in optional:
            print(
                f"[package] Note: optional template '{tpl_name}' not found in {templates_dir}; skipping {p}."
            )
        else:
            missing.append(tpl_name)
    if missing:
        raise RuntimeError(
            f"Missing export template(s) in {templates_dir}: {', '.join(missing)}"
        )

    env = os.environ.copy()
    default_data_root = Path(env.get("XDG_DATA_HOME", Path.home() / ".local" / "share"))
    expected_dir = default_data_root / "godot" / "export_templates" / f"{REQUIRED_GODOT_VERSION}.stable"
    if expected_dir.resolve() == templates_dir.resolve():
        return active_platforms, env, None

    # Secondary local accounts (e.g. shared build users) may read templates installed under another home.
    tmp = tempfile.TemporaryDirectory(prefix="turn-godot-data-")
    godot_data = Path(tmp.name) / "godot"
    godot_data.mkdir(parents=True, exist_ok=True)
    os.symlink(templates_dir.parent, godot_data / "export_templates")
    env["XDG_DATA_HOME"] = tmp.name
    return active_platforms, env, tmp


def _cook_is_stale(manifest_path: Path) -> bool:
    if not manifest_path.is_file():
        return True
    manifest_mtime = manifest_path.stat().st_mtime
    for root in (OUTPUT, MAIN / "core"):
        if not root.is_dir():
            continue
        for item in root.rglob("*"):
            if not item.is_file():
                continue
            rel = item.relative_to(MAIN).as_posix()
            if rel.startswith("runtime/cooked/") or rel == "runtime/.files.json":
                continue
            if item.stat().st_mtime > manifest_mtime:
                return True
    return False


def _validate_manifest(manifest_path: Path) -> None:
    if not manifest_path.is_file():
        raise RuntimeError(f"Missing cooked manifest: {manifest_path}")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    failed: list[str] = []
    for section in ("audio", "characters", "enemies", "scenes", "rooftop"):
        for name, info in manifest.get(section, {}).items():
            if not info.get("ok", False):
                failed.append(f"{section}/{name}")
    for key in ("death_fracture", "rig_caches", "shaders"):
        if key in manifest and not manifest[key].get("ok", False):
            failed.append(key)
    if failed:
        raise RuntimeError(f"Cooked manifest reports failures: {', '.join(failed)}")


def _assert_no_content_refs() -> None:
    bad: list[str] = []
    for path in OUTPUT.rglob("*"):
        if path.suffix not in {".gd", ".tscn", ".tres", ".gdshader", ".gdshaderinc"}:
            continue
        text = path.read_text(encoding="utf-8-sig", errors="replace")
        if "res://content/" in text:
            bad.append(path.relative_to(MAIN).as_posix())
    if bad:
        raise RuntimeError(
            f"Runtime files still reference excluded res://content/: {', '.join(bad[:10])}"
        )


def ensure_windows_icon() -> None:
    """Auto-sync main/assets/icon.ico from main/assets/icon.png using premultiplied-alpha LANCZOS."""
    png_path = MAIN / "assets" / "icon.png"
    ico_path = MAIN / "assets" / "icon.ico"
    if not png_path.is_file():
        return
    if ico_path.is_file() and ico_path.stat().st_mtime >= png_path.stat().st_mtime:
        return
    try:
        from PIL import Image
    except ImportError as exc:
        if ico_path.is_file():
            print(f"[package] Note: Pillow not installed; reusing existing {ico_path.relative_to(MAIN)}.")
            return
        raise RuntimeError(
            f"Missing {ico_path} and Pillow is unavailable to generate it from {png_path}."
        ) from exc

    im = Image.open(png_path).convert("RGBA")
    pre = im.convert("RGBa")
    png_blobs: list[tuple[int, bytes]] = []
    for sz in WINDOWS_ICON_SIZES:
        resized = pre.resize((sz, sz), Image.Resampling.LANCZOS).convert("RGBA")
        buf = io.BytesIO()
        resized.save(buf, format="PNG", optimize=True)
        png_blobs.append((sz, buf.getvalue()))

    header = struct.pack("<HHH", 0, 1, len(png_blobs))
    offset = 6 + 16 * len(png_blobs)
    entries = bytearray()
    payload = bytearray()
    for sz, blob in png_blobs:
        dim = 0 if sz >= 256 else sz
        entries.extend(struct.pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(blob), offset))
        payload.extend(blob)
        offset += len(blob)

    ico_path.write_bytes(header + bytes(entries) + bytes(payload))
    print(
        f"[package] Synced {ico_path.relative_to(MAIN)} ({len(png_blobs)} sizes: "
        f"{','.join(str(s) for s in WINDOWS_ICON_SIZES)}) from {png_path.relative_to(MAIN)}."
    )


def _assert_windows_d3d12_configured() -> None:
    proj_text = (MAIN / "project.godot").read_text(encoding="utf-8", errors="replace")
    if 'rendering_device/driver.windows="d3d12"' not in proj_text:
        raise RuntimeError(
            'main/project.godot must set rendering_device/driver.windows="d3d12" so Windows builds '
            "do not hit Qualcomm Adreno X1-85 Vulkan SPIR-V crashes on Surface / Snapdragon X devices."
        )


def _run_step(cmd: list[str], env: dict[str, str], label: str, check_import_errors: bool = False) -> None:
    proc = subprocess.run(
        cmd,
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        encoding="utf-8",
        errors="replace",
    )
    if proc.returncode != 0:
        print(proc.stdout, file=sys.stderr)
        raise RuntimeError(f"{label} failed with exit code {proc.returncode}")
    if check_import_errors:
        errors = [
            line
            for line in proc.stdout.splitlines()
            if line.startswith(("SCRIPT ERROR:", "ERROR: Failed to load"))
        ]
        if errors:
            print(proc.stdout, file=sys.stderr)
            raise RuntimeError(f"{label} reported load/script errors:\n" + "\n".join(errors[:10]))


def _parse_gdpc_paths(stream: io.BufferedIOBase, file_size: int) -> tuple[int, list[str]]:
    stream.seek(0)
    if stream.read(4) == b"GDPC":
        pck_start = 0
    else:
        if file_size < 12:
            raise ValueError("File too small to contain an embedded PCK")
        stream.seek(file_size - 12)
        pck_size, trailer_magic = struct.unpack("<Q4s", stream.read(12))
        if trailer_magic != b"GDPC":
            raise ValueError("Missing trailing GDPC magic for embedded PCK")
        pck_start = file_size - 12 - pck_size
        if pck_start < 0:
            raise ValueError(f"Invalid embedded PCK size {pck_size}")
        stream.seek(pck_start)
        if stream.read(4) != b"GDPC":
            raise ValueError("Embedded PCK header missing GDPC magic")

    pack_version, _maj, _min, _pat, _flags = struct.unpack("<5I", stream.read(20))
    _files_base = struct.unpack("<Q", stream.read(8))[0]
    if pack_version >= 3:
        dir_offset = struct.unpack("<Q", stream.read(8))[0]
        stream.seek(pck_start + dir_offset)
    elif pack_version == 2:
        stream.read(16 * 4)
    else:
        raise ValueError(f"Unsupported GDPC pack format version: {pack_version}")

    file_count = struct.unpack("<I", stream.read(4))[0]
    paths: list[str] = []
    for _ in range(file_count):
        path_len = struct.unpack("<I", stream.read(4))[0]
        raw_path = stream.read(path_len).rstrip(b"\x00").decode("utf-8", errors="replace")
        # Godot PCK entry metadata after path: offset (u64), size (u64), md5 (16B), flags (u32) = 36 bytes.
        stream.read(36)
        norm = raw_path.removeprefix("res://").lstrip("/")
        paths.append(norm)
    return pack_version, paths


def verify_package(platform: str, artifact: Path) -> tuple[int, int]:
    if not artifact.is_file() or artifact.stat().st_size == 0:
        raise RuntimeError(f"Missing or empty {platform} artifact: {artifact}")

    zip_names: list[str] = []
    if platform == "macos":
        with zipfile.ZipFile(artifact, "r") as zf:
            names = zf.namelist()
            zip_names = names
            if not any("/Contents/MacOS/" in n and not n.endswith("/") for n in names):
                raise RuntimeError(f"macOS archive missing Contents/MacOS binary: {artifact}")
            if not any(n.endswith("/Contents/Info.plist") for n in names):
                raise RuntimeError(f"macOS archive missing Contents/Info.plist: {artifact}")
            icns_members = [n for n in names if n.endswith("/Contents/Resources/icon.icns")]
            if not icns_members or zf.getinfo(icns_members[0]).file_size == 0:
                raise RuntimeError(f"macOS archive missing or empty Contents/Resources/icon.icns: {artifact}")
            pck_members = [n for n in names if n.endswith(".pck") and "/Contents/Resources/" in n]
            if not pck_members:
                raise RuntimeError(f"macOS archive missing Contents/Resources/*.pck: {artifact}")
            info = zf.getinfo(pck_members[0])
            with zf.open(info, "r") as member:
                data = io.BytesIO(member.read())
            pack_ver, entries = _parse_gdpc_paths(data, len(data.getbuffer()))
    else:
        with artifact.open("rb") as fh:
            pack_ver, entries = _parse_gdpc_paths(fh, artifact.stat().st_size)

    entry_set = set(entries)
    missing = [p for p in REQUIRED_PCK_PATHS if p not in entry_set]
    for alts in REQUIRED_PCK_ALTERNATIVES:
        if not any(alt in entry_set for alt in alts):
            missing.append(" / ".join(alts))
    for base in REQUIRED_SCRIPT_BASES:
        if f"{base}.gd" not in entry_set and f"{base}.gdc" not in entry_set:
            missing.append(f"{base}.gd/.gdc")
    if not any(p in entry_set for p in ("turn_native.gdextension", "turn_native.gdextension.remap")):
        missing.append("turn_native.gdextension")
    expected_companion = {
        "windows": "turn_native.windows.x86_64.dll",
        "windows_arm64": "turn_native.windows.arm64.dll",
        "linux": "libturn_native.linux.x86_64.so",
        "macos": "libturn_native.macos.dylib",
    }.get(platform)
    if expected_companion:
        if platform == "macos":
            if not any(n.endswith(expected_companion) for n in zip_names):
                missing.append(f"companion:{expected_companion}")
        elif not (artifact.parent / expected_companion).is_file():
            missing.append(f"companion:{expected_companion}")
    if missing:
        raise RuntimeError(
            f"[{platform}] Exported PCK missing required resource(s): {', '.join(missing)}"
        )

    if platform in ("windows", "windows_arm64") and "project.binary" in entry_set:
        # project.binary is compiled from main/project.godot during --export-release/--export-debug.
        _assert_windows_d3d12_configured()

    leaked = [
        p
        for p in entries
        if p in FORBIDDEN_PCK_EXACT or p.startswith(FORBIDDEN_PCK_PREFIXES)
    ]
    if leaked:
        raise RuntimeError(
            f"[{platform}] Exported PCK unexpectedly includes excluded file(s): {', '.join(leaked[:10])}"
        )

    return pack_ver, len(entries)


def package(
    platforms: list[str],
    out_dir: Path,
    godot_path: str | None = None,
    force_cook: bool = False,
    skip_cook: bool = False,
    debug: bool = False,
    verify: bool = True,
    optional_platforms: set[str] | None = None,
) -> int:
    t0 = time.perf_counter()
    godot = resolve_godot(godot_path)
    if any(p in ("windows", "windows_arm64") for p in platforms):
        _assert_windows_d3d12_configured()
    platforms, env, tmp_dir = prepare_export_env(platforms, debug, optional_platforms)
    base = [str(godot), "--headless", "--path", str(MAIN)]

    try:
        print(f"[package] Godot: {godot} | Targets: {', '.join(platforms)}")

        print("[package] Step 1/5: Preparing unified runtime scripts & assets...")
        prepare_runtime()
        _assert_no_content_refs()
        ensure_windows_icon()

        print("[package] Step 2/5: Importing resources & refreshing class cache...")
        _run_step([*base, "--editor", "--import"], env, "Godot resource import", check_import_errors=True)

        manifest_path = OUTPUT / "cooked" / "manifest.json"
        if force_cook or (not skip_cook and _cook_is_stale(manifest_path)):
            print("[package] Step 3/5: Cooking offline 3D scenes, rigs, shaders & audio...")
            _run_step(
                [*base, "--script", "res://tools/cook_assets.gd", "--", "--no-cooked"],
                env,
                "Offline asset cook",
                check_import_errors=True,
            )
        else:
            print("[package] Step 3/5: Using up-to-date cooked assets (main/runtime/cooked/manifest.json).")
        _validate_manifest(manifest_path)

        export_flag = "--export-debug" if debug else "--export-release"
        results: list[tuple[str, Path, int, int]] = []
        print(f"[package] Step 4/5: Exporting ({'debug' if debug else 'release'}) builds...")
        for plat in platforms:
            spec = PLATFORMS[plat]
            target = (out_dir / spec["artifact"]).resolve()
            if target.parent.is_dir():
                shutil.rmtree(target.parent)
            target.parent.mkdir(parents=True, exist_ok=True)
            print(f"[package]   -> {plat}: {target}")
            _run_step([*base, export_flag, str(spec["preset"]), str(target)], env, f"Export {plat}")
            if spec["executable"] and target.is_file():
                os.chmod(target, 0o755)
            results.append((plat, target, 0, 0))

        if verify:
            print("[package] Step 5/5: Verifying exported PCK contents & exclusions...")
            verified: list[tuple[str, Path, int, int]] = []
            for plat, target, _, _ in results:
                pack_ver, count = verify_package(plat, target)
                verified.append((plat, target, pack_ver, count))
            results = verified
        else:
            print("[package] Step 5/5: Skipped PCK verification (--no-verify).")

        elapsed = time.perf_counter() - t0
        print(f"\n[package] SUCCESS in {elapsed:.1f}s:")
        for plat, target, pack_ver, count in results:
            size_mb = target.stat().st_size / (1024 * 1024)
            extra = f" (PCK v{pack_ver}, {count} entries)" if verify else ""
            companions = [
                p.relative_to(target.parent).as_posix()
                for p in sorted(target.parent.rglob("*"))
                if p.is_file() and p.resolve() != target.resolve()
            ]
            comp_note = f" [+ {', '.join(companions)}]" if companions else ""
            print(f"  - {plat:<14} {size_mb:6.1f} MiB  {target}{extra}{comp_note}")
        return 0
    finally:
        if tmp_dir is not None:
            tmp_dir.cleanup()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "platforms",
        nargs="*",
        help=(
            "Platforms to package: linux, win (x86_64 + arm64 if template installed), "
            "win-x64, win-arm64 (Surface / Snapdragon X native), macos, all (default: all)"
        ),
    )
    parser.add_argument("--godot", help="Path to the Godot 4.7.2 executable")
    parser.add_argument(
        "--out",
        type=Path,
        default=DEFAULT_OUT,
        help=f"Output root directory (default: {DEFAULT_OUT})",
    )
    parser.add_argument("--cook", action="store_true", help="Force re-cooking offline assets")
    parser.add_argument("--skip-cook", action="store_true", help="Reuse existing cooked assets without staleness check")
    parser.add_argument("--debug", action="store_true", help="Export debug builds instead of release builds")
    parser.add_argument("--no-verify", action="store_true", help="Skip post-export PCK verification")
    args = parser.parse_args()

    try:
        platforms, optional = resolve_platforms(args.platforms)
        return package(
            platforms=platforms,
            out_dir=args.out.resolve(),
            godot_path=args.godot,
            force_cook=args.cook,
            skip_cook=args.skip_cook,
            debug=args.debug,
            verify=not args.no_verify,
            optional_platforms=optional,
        )
    except Exception as exc:
        print(f"[package] ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
