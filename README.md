# SlayTheSpire-iOS

Play **Slay the Spire (1)** natively on iPhone and iPad, with mods. No jailbreak and no JIT needed.

This is a fork of [123huaiyy/SlayTheSpire-iOS](https://github.com/123huaiyy/SlayTheSpire-iOS), which did the hard part. This fork adds an English interface, iPad support, touch and display fixes, and packaging on macOS.

> **You need your own copy of the game.** This repository contains no Slay the Spire files. You build the app on your computer from the copy you own. Never commit game files here (`desktop-1.0.jar`, images, audio, localisation).

## The original project

[123huaiyy/SlayTheSpire-iOS](https://github.com/123huaiyy/SlayTheSpire-iOS) runs the desktop Java game inside an iOS app. It provides:

- a Java runtime that works without JIT, plus the graphics, sound and input layers the game needs
- ModTheSpire, with automatic compatibility fixes for mods
- a Steam Workshop browser and Steam Cloud save sync
- tap-to-lift card controls and an in-game quick settings panel

## What this fork changes

**Controls**
- The floating cog and the shortcut bar respond to taps (they were dead on iOS 18 and later).
- Leaving the game takes a second swipe, so a stray swipe doesn't close it.
- The iOS keyboard opens by itself for profile names and seeds.
- The lift height and "Tapping a lifted card" settings work, and apply without a restart.

**Display**
- iPad support: runs as a native iPad app in the game's own 4:3 layout, with larger overlay buttons.
- The game stays clear of the Dynamic Island and rounded corners, in both landscape directions, with sliders to adjust it.
- Battle and title screen backgrounds fill the whole width of the screen.
- Bigger Text is turned on once for each save slot. You can turn it off in the game's settings.

**App**
- The app's own menus are in English or Simplified Chinese, or follow the system. The original is in Chinese only.
- Tidier quick settings, and icons that were invisible on blue buttons now show.
- A sharper app icon, made from your own copy of the game.
- Listed as a game, so iOS can use Game Mode.

**Steam and saves**
- Cloud sync no longer picks whichever save is newer. It copies what changed since the last sync, and asks if both sides changed.
- Uploads are checked against Steam's list afterwards.
- The Steam sign-in is kept only in the device's Keychain. The original also saved it in a file that mods could read.

**Fixes**
- Neow and other events always show their options in Fast Mode.

**Installing and building**
- Packaging works on macOS as well as Windows, and finds the game in your Steam library.
- One option downloads the latest build from GitHub for you.

Tested on an iPhone and an iPad mini (6th generation).

## Steam Cloud saves

You can move your saves between your computer and your device. Signing in, downloading and uploading have been tested with one Steam account, so **back up the saves on your computer before your first sync**.

- **Syncing is manual.** Open Cloud saves from quick settings before and after you play. Go back to the game's main menu first, so the game has saved.
- **Downloaded saves apply the next time you open the app.** Close it and open it again.
- **If both sides have new progress, Smart two-way sync changes nothing** and asks you to choose. "Pull from cloud" and "Upload to cloud" replace the other side's saves.
- **If an upload fails, upload again before you play on another device.** Some of the saves may already be in the cloud.
- **Backups are automatic.** Before saves are replaced, the app keeps a copy on your device: up to 8 of its own saves and 8 from Steam Cloud.
- **Game settings never sync**, so graphics, sound and controls stay as they are on each device.
- **Run history never syncs.** Steam Cloud doesn't store it for this game, so each device lists only the runs finished on it.

## Install

You need:

- a Mac, Windows or Linux computer with Slay the Spire installed through Steam
- Python 3 (on Windows and Linux, also run `pip install pillow`, which makes the app icon)
- the [GitHub CLI](https://cli.github.com), signed in with `gh auth login`
- [Sideloadly](https://sideloadly.io) (macOS or Windows) and an Apple ID
- an iPhone or iPad on iOS or iPadOS 16 or later

**1. Get the code**

```sh
git clone https://github.com/Nathan-CSE/SlayTheSpire-iOS.git
cd SlayTheSpire-iOS
```

**2. Build the app file**

This downloads the latest build, adds the game from your Steam library and writes `dist/SlayTheSpire-iOS-v1-unsigned.ipa`. Nothing from the game is uploaded.

macOS or Linux:

```sh
scripts/package_local_ipa.sh --from-ci main
```

Windows:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\package_local_ipa.ps1 -FromCi main
```

If the game isn't found, add `--game-dir <folder or SlayTheSpire.app>` (Windows: `-GameDir <folder>`).

**3. Install it**

Open `dist/SlayTheSpire-iOS-v1-unsigned.ipa` in Sideloadly and install it on your device. With a free Apple ID the app stops opening after 7 days, until you install it again.

**Updating:** run `git pull`, repeat steps 2 and 3, and install over the existing app with the same Apple ID. **Don't delete the app first: that deletes your saves.**

### Without the GitHub CLI

Sign in to GitHub in a browser, open the latest successful run on the [Actions page](https://github.com/Nathan-CSE/SlayTheSpire-iOS/actions) and download `StS1-iOS-Shell-unsigned`. Unzip it, put the `.ipa` in `dist/`, then run the command from step 2 without `--from-ci main` (Windows: without `-FromCi main`).

## How it works

Most of this is the original project's design.

- **JVM Runtime (`jvm/build_openjdk_ios.sh`)**: OpenJDK Mobile (`c13417aa36f8f44755d0984b58aa735d0b41f233`) built with `--openjdk-target=aarch64-macos-ios --with-jvm-variants=zero` (`-Xint` pure C++ interpreter, zero `PROT_EXEC` / JIT pages required), statically linked via `libOpenJDK.a` alongside `PollingWatchService` in `RuntimePatch.jar`.
- **Native Media & Display (`scripts/build_deps_ios.sh`, `native/`)**:
  - Apple `CAEAGLLayer` / `EAGLContext` (`OpenGLES 3.0`) + `GCController` gamepad + multi-touch & hover input (`native/sts1_host.m`)
  - `OpenAL-Soft 1.24.2` (CoreAudio backend) + C `stb_vorbis` & `dr_mp3` decoders (no pure-Java audio decoding overhead)
  - `FreeType 2.13.3` + upstream LibGDX 1.9.5 JNI natives (`Gdx2DPixmap`, `ETC1`, `Matrix4`, `BufferUtils`, `FreeType`)
  - `libarchive 3.7.7` + `liblzma 5.6.4` for `.jar`/`.zip`/`.rar`/`.7z`/`.tar` mod archive extraction
  - Desktop GLSL -> OpenGL ES 100/300 shader sanitizer (`native/gdx_jni_bridge.c` + `FragmentShaderCompat`)
  - `UIApplicationSceneManifest` (`StS1SceneDelegate`): native fullscreen on iPad (game kept at screen size and scaled to fit if iPadOS puts it in a window) & unfolded iPhone Duo, landscape lock on iPad and compact iPhones, `CADisplayLink` 30/60/120 Hz + thermal throttling
- **SwiftUI Hub (`native/ui/`, `native/workshop/`)**:
  - Draggable floating `⚙` gear orb (shown after every tap, after a three-finger tap, or always; interactive layout editor, reset defaults)
  - Live touch quick settings: Tap-to-Lift card play, Re-tap action (put down / play / nothing), Lift height (`0..100%`), Two-finger Right-click inspect, Hide enemy intent tooltip while targeting, FPS tier (`30/60/120`), Thermal guard, Optional `F1/Tab/Esc/RMB/Keyboard` mod shortcut bar
  - App language: English or Simplified Chinese, or follow the system (`native/l10n/`; add a language with a new `<code>.lproj/Localizable.strings`, checked by `scripts/check_l10n.py`)
  - **Mods**: Mod list (`ModTheSpire.json`), cover art, Workshop ID filtering, AutoCompat diagnostic reports, Crash Sentinel quarantine inspection & release, archive import (`Inbox` + Files picker)
  - **Steam Workshop (AppID `646570`)**: Ownership verification, Popular/Subscribed/Recent/Search, direct URL/ID install, recursive dependency resolution (`ModTheSpire`, `BaseMod`, `StSLib`, etc.), live paginated comments with author badges, high-downvote/banned safety banners, atomic deploy
  - **Steam Cloud saves (AppID `646570`)**: Two-way sync (three-way comparison with the last synced state) / pull / push for `preferences/` (except game settings) and `saves/`, with SHA-1 diffing, post-upload checks, and local and cloud backup snapshots
- **Java Compatibility & Modding Stack (`java/`)**:
  - `gdx-ios-sdl2`: iOS LibGDX 1.9.5 + LWJGL2 + Steamworks4j + DiscordRPC + `javafx.util.Pair` shims
  - `modthespire`: Extended ModTheSpire 3.30.3 (`--skip-launcher`, tolerant `@SpirePatch` fallback, fast annotation & patched-JAR cache)
  - `sts1-boot-autocompact`: `StS1SystemClassLoader`, ASM `ModCompatRewriter` (pre-load bytecode normalization + cache), `ModCrashSentinel`, `StS1BootMain`
  - `sts1-runtime-compat`: Bundled runtime compat mod (Android-style Tap-to-Lift cards, 2-finger right-click, responsive aspect fullscreen fix, `FileHandle` path normalization, `SaveRescueAndMemoryPatches`, `JavaSoundClipShim`, `FreeTypeGlyphFallback`)

## Development

GitHub Actions builds `main` and pull requests automatically. To build another branch:

```sh
gh workflow run "Build SlayTheSpire-iOS Shell IPA" --ref <branch>
```

To add a language, create `native/l10n/<code>.lproj/Localizable.strings`, then run `python3 scripts/check_l10n.py`.

## Credits

- [123huaiyy](https://github.com/123huaiyy/SlayTheSpire-iOS): the original iOS port.
- The Steam client code in `native/workshop/SwiftSteam/` comes from the Madeira project. Most files there carry their own copyright and GPL-3.0-or-later notices.
- Slay the Spire is made by Mega Crit. This project isn't affiliated with Mega Crit or Valve.
