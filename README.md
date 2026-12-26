# SlayTheSpire-iOS

Native iOS `arm64` port of **Slay the Spire (1)** with **ModTheSpire**, **AutoCompat** runtime compatibility fixer, **Steam Workshop (AppID `646570`)**, **Steam Cloud Save sync**, and **Android-style Tap-to-Lift touch controls** — running natively **without jailbreak and without JIT** via static OpenJDK Mobile Zero + Apple `CAEAGLLayer` (`OpenGLES 3.0`) + `OpenAL-Soft`.

> **Repository Policy**: This repository contains ONLY open-source host, runtime, compatibility, Steam protocol, and UI code. Do NOT commit copyrighted Slay the Spire game assets (`desktop-1.0.jar`, images, audio, localization). Package the IPA locally with your own copy of the game (see [Local IPA Packaging](#local-ipa-packaging)).

## Architecture Overview
- **JVM Runtime (`jvm/build_openjdk_ios.sh`)**: OpenJDK Mobile (`c13417aa36f8f44755d0984b58aa735d0b41f233`) built with `--openjdk-target=aarch64-macos-ios --with-jvm-variants=zero` (`-Xint` pure C++ interpreter, zero `PROT_EXEC` / JIT pages required), statically linked via `libOpenJDK.a` alongside `PollingWatchService` in `RuntimePatch.jar`.
- **Native Media & Display (`scripts/build_deps_ios.sh`, `native/`)**:
  - Apple `CAEAGLLayer` / `EAGLContext` (`OpenGLES 3.0`) + `GCController` gamepad + multi-touch & hover input (`native/sts1_host.m`)
  - `OpenAL-Soft 1.24.2` (CoreAudio backend) + C `stb_vorbis` & `dr_mp3` decoders (no pure-Java audio decoding overhead)
  - `FreeType 2.13.3` + upstream LibGDX 1.9.5 JNI natives (`Gdx2DPixmap`, `ETC1`, `Matrix4`, `BufferUtils`, `FreeType`)
  - `libarchive 3.7.7` + `liblzma 5.6.4` for `.jar`/`.zip`/`.rar`/`.7z`/`.tar` mod archive extraction
  - Desktop GLSL -> OpenGL ES 100/300 shader sanitizer (`native/gdx_jni_bridge.c` + `FragmentShaderCompat`)
  - `UIApplicationSceneManifest` (`StS1SceneDelegate`): native fullscreen on iPad (game kept at screen size and scaled to fit if iPadOS puts it in a window) & unfolded iPhone Duo, landscape lock on iPad and compact iPhones, `CADisplayLink` 30/60/120 Hz + thermal throttling
- **SwiftUI Hub (`native/ui/`, `native/workshop/`)**:
  - Draggable floating `⚙` gear orb (3s auto-hide with optional always-visible toggle, interactive layout editor, reset defaults)
  - Live touch quick settings: Tap-to-Lift card play, Re-tap action (put down / play / nothing), Lift height (`0..100%`), Two-finger Right-click inspect, Hide enemy intent tooltip while targeting, FPS tier (`30/60/120`), Thermal guard, Optional `F1/Tab/Esc/RMB/Keyboard` mod shortcut bar
  - App language: English or Simplified Chinese, or follow the system (`native/l10n/`; add a language with a new `<code>.lproj/Localizable.strings`, checked by `scripts/check_l10n.py`)
  - **Mods**: Mod list (`ModTheSpire.json`), cover art, Workshop ID filtering, AutoCompat diagnostic reports, Crash Sentinel quarantine inspection & release, archive import (`Inbox` + Files picker)
  - **Steam Workshop (AppID `646570`)**: Ownership verification, Popular/Subscribed/Recent/Search, direct URL/ID install, recursive dependency resolution (`ModTheSpire`, `BaseMod`, `StSLib`, etc.), live paginated comments with author badges, high-downvote/banned safety banners, atomic deploy
  - **Steam Cloud saves (AppID `646570`)**: Smart bidirectional merge / pull / push for `preferences/`, `saves/`, and `runs/` with SHA-1 diffing and local backup snapshots
- **Java Compatibility & Modding Stack (`java/`)**:
  - `gdx-ios-sdl2`: iOS LibGDX 1.9.5 + LWJGL2 + Steamworks4j + DiscordRPC + `javafx.util.Pair` shims
  - `modthespire`: Extended ModTheSpire 3.30.3 (`--skip-launcher`, tolerant `@SpirePatch` fallback, fast annotation & patched-JAR cache)
  - `sts1-boot-autocompact`: `StS1SystemClassLoader`, ASM `ModCompatRewriter` (pre-load bytecode normalization + cache), `ModCrashSentinel`, `StS1BootMain`
  - `sts1-runtime-compat`: Bundled runtime compat mod (Android-style Tap-to-Lift cards, 2-finger right-click, responsive aspect fullscreen fix, `FileHandle` path normalization, `SaveRescueAndMemoryPatches`, `JavaSoundClipShim`, `FreeTypeGlyphFallback`)

## Local IPA Packaging

The packager (`scripts/package_local_ipa.py`) reads `desktop-1.0.jar` from your own copy of the game, removes its desktop-only native code, and merges it into the shell IPA built by GitHub Actions. Nothing from the game is uploaded or committed.

| | macOS / Linux | Windows |
|---|---|---|
| Needs | Python 3 (Pillow optional on macOS) | Python 3 + `pip install pillow` (for the app icon) |
| Run | `scripts/package_local_ipa.sh` | `powershell -ExecutionPolicy Bypass -File .\scripts\package_local_ipa.ps1` |
| Get the shell IPA from CI too (needs `gh`) | add `--from-ci <branch>` | add `-FromCi <branch>` |
| Game not found automatically | add `--game-dir <folder or SlayTheSpire.app>` | add `-GameDir <folder>` |

The game is found automatically in every Steam library (`steamapps/common/SlayTheSpire`). Without `--from-ci`, download the `StS1-iOS-Shell-unsigned` artifact from GitHub Actions and put its `.ipa` in `dist/`.

GitHub Actions builds `main` and pull requests automatically. For any other branch: `gh workflow run "Build SlayTheSpire-iOS Shell IPA" --ref <branch>`.

Install `dist/SlayTheSpire-iOS-v1-unsigned.ipa` with Sideloadly (macOS and Windows), AltStore, ESign or TrollStore. To update, install over the existing app with the same Apple ID: deleting the app first also deletes your saves.
