# Local Android LAN prototype

The Android ARM64 SDL3/DXVK runtime needs Android NDK r30. The current DXVK
test build is based on revision `f66da559fd48cd55ddfebca38ed0f708c0f76a24` of
the GeneralsX-compatible DXVK fork. Apply `dxvk-android-arm64.patch` to that
revision before building the native D3D8/D3D9 libraries. Android SDL3 uses an
unversioned SONAME and an activity surface; unpatched Linux libraries will not work.

Build the native runtime with `VK_USE_PLATFORM_ANDROID_KHR`,
`VK_ENABLE_BETA_EXTENSIONS`, SDK API 29+, and 16 KiB ELF segment alignment.
Use `configure-arm64.sh` and `build-apk-local.sh` for the engine and packaging.
The APK packager uses Go 1.23 or later for the asset downloader. Set `GO` to
the compiler path when it is installed outside `PATH`. Use **Download game**
or import the original archives on-device.

The Android CMake build applies the SDL3 Vulkan surface lifetime backport.
If you supply SDL 3.4.2 via `FETCHCONTENT_SOURCE_DIR_SDL3`, apply
[`sdl3-android-vulkan-resume.patch`](../../../cmake/patches/sdl3-android-vulkan-resume.patch)
to that source checkout before building its native library.

## Touch controls

- Drag the map with one finger to move the camera. Pinch to zoom.
- Hold still briefly, then drag to draw a selection box. Tap the map or
  command panel to select or issue commands.
- Use Android Back (edge gesture or navigation button) during a match to
  open the game's pause menu. Choose Exit and confirm to return to the
  main menu without closing the app. In network play this leaves the match.

## Background game download

On a test install without game files, start Download game, dismiss the
notification permission prompt, and note the download progress. Use
`scripts/qa/smoke/android-download-home.sh` (with `ADB` and
`ANDROID_SERIAL` if needed) to press Home, check that the same foreground
service keeps running, and reopen the launcher. Verify progress advanced
and both archives become ready after the download verifies and extracts.
Repeat with notifications denied; Android can hide the notification
without stopping the download. Cancelled or interrupted transfers retain
the partial archive for the next download; a system force-stop requires
starting again from the launcher. Check manual imports remain untouched.

## Regression checks before a playable handoff

- Press Home from the main menu and during Skirmish, then resume the game.
  The existing process should resume rendering and accept input.
- An update keeps both imported archives and launches the main menu.
- Skirmish displays the map, accepts a unit command, and can exit. Reopen
  a map to exercise cleanup and subsequent initialization.
- Mac and Android discover each other on Wi-Fi. Play a complete LAN match
  at normal speed to both result screens, with no crash or desync.
- Tested SwiftShader, GFXStream/MoltenVK and Lavapipe emulator modes do not
  expose `VK_EXT_robustness2` to the guest. The tested physical Adreno does.

### Launcher updates

**Settings → Updates** has a persistent background-check toggle, a stable or
stable+preview channel, and a manual check. A new APK is downloaded only on
request. The launcher checks the pinned GitHub repository, the approved ARM64
asset name, GitHub's SHA-256, its package ID, the exact version, and the same
signing certificate as the installed app. Installation goes through Android's
standard installer and needs user confirmation (and, if not already granted,
per-app permission to start installs). Original game files, mods and saves are
not part of the update.

Publisher contract: give each updater-visible revision a **new semantic release
tag** (for example `v1.1.0-firestorm-pre.3`), set the APK versionName to that tag
without `v`, increment versionCode, and sign with the same production certificate.
Use `Imperium-Zero-Hour-Android-arm64.apk` or the supported preview name
`Imperium-Zero-Hour-Android-arm64-Firestorm.apk`. Drafts, unsigned/mismatched
packages, same-tag asset replacements and downgrades are not offered.
