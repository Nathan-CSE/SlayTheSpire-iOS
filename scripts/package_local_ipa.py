#!/usr/bin/env python3
"""Package a sideloadable IPA from the CI shell IPA and your own copy of Slay the Spire.

Works on macOS, Windows and Linux. The game files never leave your machine and are
never committed: the script reads desktop-1.0.jar from your Steam install, strips its
desktop-only native code, and merges it into the open-source shell IPA.

    scripts/package_local_ipa.sh                      # macOS / Linux
    py scripts\\package_local_ipa.py                   # Windows (or use the .ps1 wrapper)

Common options:
    --from-ci [BRANCH|RUN_ID]  download the shell IPA from GitHub Actions first (needs `gh`)
    --game-dir PATH            game folder or SlayTheSpire.app, if it isn't found automatically
"""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile
from typing import NoReturn

ROOT = pathlib.Path(__file__).resolve().parent.parent
DIST = ROOT / "dist"
DEFAULT_SHELL_IPA = DIST / "StS1-iOS-Shell-unsigned.ipa"
DEFAULT_OUTPUT_IPA = DIST / "SlayTheSpire-iOS-v1-unsigned.ipa"
WORKFLOW_NAME = "Build SlayTheSpire-iOS Shell IPA"
ARTIFACT_NAME = "StS1-iOS-Shell-unsigned"
JAR_NAME = "desktop-1.0.jar"
APP_PREFIX = "Payload/SlayTheSpire.app/"
FIXED_DATE = (2025, 1, 1, 0, 0, 0)

ICON_SIZES = {
    "AppIcon60x60@2x.png": 120,
    "AppIcon60x60@3x.png": 180,
    "AppIcon76x76@2x~ipad.png": 152,
    "AppIcon83.5x83.5@2x~ipad.png": 167,
}
# The game's own icon is only 32x32, so crop the Ironclad from the character-select art instead.
ICON_ART = "images/ui/charSelect/ironcladPortrait.jpg"
ICON_ART_CROP = (960, 0, 940)  # left, top, side in the 1920x1200 art

# Desktop-only code in desktop-1.0.jar that conflicts with the iOS runtime.
STRIP_PREFIXES = (
    "com/badlogic/gdx/backends/lwjgl/",
    "org/lwjgl/",
    "natives/",
    "linux/",
    "macosx/",
    "windows/",
)
STRIP_EXACT = {
    "com/badlogic/gdx/utils/GdxNativesLoader.class",
    "com/badlogic/gdx/utils/SharedLibraryLoader.class",
    "com/codedisaster/steamworks/SteamAPI.class",
    "com/codedisaster/steamworks/SteamException.class",
    "com/codedisaster/steamworks/SteamSharedLibraryLoader.class",
    "com/codedisaster/steamworks/SteamSharedLibraryLoader$1.class",
    "net/arikia/dev/drpc/DiscordRPC.class",
    "net/arikia/dev/drpc/DiscordRPC$DiscordReply.class",
    "net/arikia/dev/drpc/DiscordEventHandlers.class",
    "net/arikia/dev/drpc/DiscordEventHandlers$Builder.class",
    "net/arikia/dev/drpc/DiscordRichPresence.class",
    "net/arikia/dev/drpc/DiscordRichPresence$Builder.class",
}
STRIP_EXTS = (".dll", ".so", ".dylib", ".jnilib", ".exe", ".sf", ".dsa", ".rsa")
# Already-compressed media is stored uncompressed for faster streaming on the -Xint JVM.
STORED_EXTS = (".ogg", ".mp3", ".wav", ".png", ".jpg", ".jpeg")


def log(msg: str) -> None:
    print(f"[pack] {msg}", flush=True)


def fail(msg: str) -> NoReturn:
    print(f"[pack] error: {msg}", file=sys.stderr)
    sys.exit(1)


# --- Finding the game -------------------------------------------------------

def steam_roots() -> list[pathlib.Path]:
    home = pathlib.Path.home()
    system = platform.system()
    if system == "Darwin":
        return [home / "Library/Application Support/Steam"]
    if system == "Windows":
        roots = []
        for var in ("ProgramFiles(x86)", "ProgramFiles"):
            if os.environ.get(var):
                roots.append(pathlib.Path(os.environ[var]) / "Steam")
        return roots
    return [home / ".local/share/Steam", home / ".steam/steam"]


def steam_libraries() -> list[pathlib.Path]:
    """Every Steam library folder, including extra ones listed in libraryfolders.vdf."""
    libs: list[pathlib.Path] = []
    for root in steam_roots():
        libs.append(root)
        vdf = root / "steamapps" / "libraryfolders.vdf"
        if vdf.is_file():
            text = vdf.read_text(encoding="utf-8", errors="replace")
            for raw in re.findall(r'"path"\s+"([^"]+)"', text):
                libs.append(pathlib.Path(raw.replace("\\\\", "\\")))
    seen, unique = set(), []
    for lib in libs:
        key = str(lib).lower()
        if key not in seen:
            seen.add(key)
            unique.append(lib)
    return unique


def jar_in(path: pathlib.Path) -> pathlib.Path | None:
    """desktop-1.0.jar in a game folder, a SlayTheSpire.app bundle, or the jar itself."""
    candidates = [
        path,
        path / JAR_NAME,
        path / "Contents" / "Resources" / JAR_NAME,
        path / "SlayTheSpire.app" / "Contents" / "Resources" / JAR_NAME,
    ]
    for cand in candidates:
        if cand.is_file() and cand.name == JAR_NAME:
            return cand
    return None


def find_game_jar(game_dir: str | None) -> pathlib.Path:
    if game_dir:
        jar = jar_in(pathlib.Path(game_dir).expanduser())
        if not jar:
            fail(f"no {JAR_NAME} found in {game_dir}. Pass the game folder (or SlayTheSpire.app) that contains it.")
        return jar
    searched = []
    for lib in steam_libraries():
        game = lib / "steamapps" / "common" / "SlayTheSpire"
        searched.append(str(game))
        jar = jar_in(game)
        if jar:
            return jar
    fail("could not find Slay the Spire in your Steam libraries. Looked in:\n  "
         + "\n  ".join(searched) + "\nPass --game-dir with the game folder.")


# --- Downloading the shell IPA from CI --------------------------------------

def run(cmd: list[str]) -> str:
    try:
        return subprocess.run(cmd, check=True, capture_output=True, text=True).stdout.strip()
    except FileNotFoundError:
        fail(f"`{cmd[0]}` is not installed or not on PATH.")
    except subprocess.CalledProcessError as e:
        fail(f"`{' '.join(cmd)}` failed:\n{e.stderr.strip()}")


def origin_repo() -> str:
    url = run(["git", "-C", str(ROOT), "remote", "get-url", "origin"])
    m = re.search(r"github\.com[:/]([^/]+/[^/]+?)(?:\.git)?$", url)
    if not m:
        fail(f"origin is not a GitHub repo: {url}")
    return m.group(1)


def download_shell_ipa(ref: str, dest: pathlib.Path) -> None:
    repo = origin_repo()
    if not ref:
        ref = run(["git", "-C", str(ROOT), "rev-parse", "--abbrev-ref", "HEAD"])
    if ref.isdigit():
        run_id = ref
    else:
        runs = json.loads(run(["gh", "run", "list", "-R", repo, "--workflow", WORKFLOW_NAME,
                               "--branch", ref, "--status", "success", "-L", "1",
                               "--json", "databaseId,headSha,createdAt"]))
        if not runs:
            fail(f"no successful '{WORKFLOW_NAME}' run for branch '{ref}' in {repo}.\n"
                 f"Start one with: gh workflow run \"{WORKFLOW_NAME}\" -R {repo} --ref {ref}")
        run_id = str(runs[0]["databaseId"])
        log(f"using run {run_id} ({runs[0]['headSha'][:7]}, {runs[0]['createdAt']}) for branch {ref}")
    with tempfile.TemporaryDirectory() as tmp:
        run(["gh", "run", "download", run_id, "-R", repo, "-n", ARTIFACT_NAME, "-D", tmp])
        ipas = list(pathlib.Path(tmp).rglob("*.ipa"))
        if len(ipas) != 1:
            fail(f"expected one .ipa in artifact {ARTIFACT_NAME}, found {len(ipas)}.")
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ipas[0], dest)
    log(f"shell IPA saved to {dest}")


# --- Icons ------------------------------------------------------------------

def extract_icon(jar: pathlib.Path) -> tuple[bytes, tuple[int, int, int] | None] | None:
    """Return (image bytes, square crop or None for the whole image)."""
    with zipfile.ZipFile(jar) as z:
        if ICON_ART in z.namelist():
            return z.read(ICON_ART), ICON_ART_CROP
        for info in z.infolist():
            low = info.filename.lower()
            if low in ("images/ui/icon.png", "icon.png") or ("icon128" in low and low.endswith(".png")):
                return z.read(info), None
    return None


def resize_icons(src_image: bytes, crop: tuple[int, int, int] | None, work: pathlib.Path) -> dict[str, bytes]:
    src = work / "source_icon"
    src.write_bytes(src_image)
    try:
        from PIL import Image
    except ImportError:
        Image = None
    out: dict[str, bytes] = {}
    for name, size in ICON_SIZES.items():
        dest = work / name
        if Image is not None:
            with Image.open(src) as im:
                if crop:
                    left, top, side = crop
                    im = im.crop((left, top, left + side, top + side))
                im.convert("RGBA").resize((size, size), Image.LANCZOS).save(dest, "PNG")
        elif platform.system() == "Darwin":
            source = src
            if crop:
                left, top, side = crop
                source = work / "source_icon_cropped.png"
                subprocess.run(["sips", "-s", "format", "png", "-c", str(side), str(side),
                                "--cropOffset", str(top), str(left), str(src), "--out", str(source)],
                               check=True, capture_output=True)
            subprocess.run(["sips", "-s", "format", "png", "-z", str(size), str(size), str(source), "--out", str(dest)],
                           check=True, capture_output=True)
        else:
            log("warning: Pillow is not installed (pip install pillow); keeping the shell's default icons.")
            return {}
        out[name] = dest.read_bytes()
    return out


# --- Packing ----------------------------------------------------------------

def clean_jar(src: pathlib.Path, dest: pathlib.Path) -> None:
    stripped = kept = 0
    with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dest, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zout:
        for info in zin.infolist():
            name = info.filename
            low = name.lower()
            if info.is_dir():
                continue
            if (name in STRIP_EXACT or name.startswith(STRIP_PREFIXES)
                    or (low.startswith("meta-inf/") and low.endswith((".sf", ".dsa", ".rsa")))
                    or low.endswith(STRIP_EXTS)):
                stripped += 1
                continue
            new_info = zipfile.ZipInfo(name)
            new_info.compress_type = zipfile.ZIP_STORED if low.endswith(STORED_EXTS) else zipfile.ZIP_DEFLATED
            zout.writestr(new_info, zin.read(name))
            kept += 1
    log(f"cleaned {JAR_NAME}: kept {kept}, stripped {stripped} desktop entries -> {dest.stat().st_size:,} bytes")


def unix_mode(mode: int) -> int:
    return (mode & 0xFFFF) << 16


def build_ipa(shell_ipa: pathlib.Path, cleaned_jar: pathlib.Path, icons: dict[str, bytes], out_ipa: pathlib.Path) -> None:
    tmp_out = out_ipa.with_suffix(".ipa.tmp")
    with zipfile.ZipFile(shell_ipa) as zin, zipfile.ZipFile(tmp_out, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zout:
        for info in zin.infolist():
            name = info.filename
            if "_CodeSignature/" in name or name.endswith(".DS_Store") or name.startswith("__MACOSX/"):
                continue
            if name == APP_PREFIX + JAR_NAME:
                continue
            if name.startswith(APP_PREFIX) and name[len(APP_PREFIX):] in icons:
                continue
            new_info = zipfile.ZipInfo(name, date_time=FIXED_DATE)
            if name == APP_PREFIX + "SlayTheSpire":
                new_info.external_attr = unix_mode(0o100755)
            elif info.is_dir():
                new_info.external_attr = unix_mode(0o040755)
            else:
                new_info.external_attr = unix_mode(0o100644)
            zout.writestr(new_info, b"" if info.is_dir() else zin.read(name))

        for icon_name, icon_bytes in icons.items():
            zi = zipfile.ZipInfo(APP_PREFIX + icon_name, date_time=FIXED_DATE)
            zi.external_attr = unix_mode(0o100644)
            zout.writestr(zi, icon_bytes)

        # The jar is already compressed, so store it as-is.
        zout.write(cleaned_jar, APP_PREFIX + JAR_NAME, compress_type=zipfile.ZIP_STORED)

    with zipfile.ZipFile(tmp_out) as zchk:
        binary = zchk.getinfo(APP_PREFIX + "SlayTheSpire")
        mode = (binary.external_attr >> 16) & 0o777
        if mode != 0o755:
            fail(f"app binary has mode {oct(mode)}, expected 0o755")

    tmp_out.replace(out_ipa)
    log(f"IPA ready: {out_ipa} ({out_ipa.stat().st_size / (1024 * 1024):.1f} MB)")


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--game-dir", help="game folder, SlayTheSpire.app, or desktop-1.0.jar (default: search Steam libraries)")
    ap.add_argument("--shell-ipa", type=pathlib.Path, default=DEFAULT_SHELL_IPA, help=f"shell IPA from CI (default: {DEFAULT_SHELL_IPA.relative_to(ROOT)})")
    ap.add_argument("--output-ipa", type=pathlib.Path, default=DEFAULT_OUTPUT_IPA, help=f"where to write the IPA (default: {DEFAULT_OUTPUT_IPA.relative_to(ROOT)})")
    ap.add_argument("--from-ci", nargs="?", const="", metavar="BRANCH|RUN_ID",
                    help="download the shell IPA from GitHub Actions first: latest successful run of BRANCH "
                         "(default: current branch) or a specific RUN_ID")
    args = ap.parse_args()

    jar = find_game_jar(args.game_dir)
    log(f"game: {jar}")

    if args.from_ci is not None:
        download_shell_ipa(args.from_ci, args.shell_ipa)
    if not args.shell_ipa.is_file():
        fail(f"shell IPA not found: {args.shell_ipa}\nRun with --from-ci, or download the {ARTIFACT_NAME} artifact into dist/.")

    args.output_ipa.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="sts-pack-") as tmp:
        work = pathlib.Path(tmp)
        icon = extract_icon(jar)
        icons = resize_icons(icon[0], icon[1], work) if icon else {}
        if icons:
            log("app icons generated from the game's art.")
        elif not icon:
            log("warning: no icon found in the game jar; keeping the shell's default icons.")
        cleaned = work / "desktop-1.0-cleaned.jar"
        clean_jar(jar, cleaned)
        build_ipa(args.shell_ipa, cleaned, icons, args.output_ipa)


if __name__ == "__main__":
    main()
