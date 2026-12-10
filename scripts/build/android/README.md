# Local Android LAN prototype

The Android ARM64 SDL3/DXVK runtime needs Android NDK r30. The current DXVK
test build is based on revision `f66da559fd48cd55ddfebca38ed0f708c0f76a24` of
the GeneralsX-compatible DXVK fork. Apply `dxvk-android-arm64.patch` to that
revision before building the native D3D8/D3D9 libraries. Android SDL3 uses an
unversioned SONAME and an activity surface; unpatched Linux libraries will not work.
The packager rejects a DXVK build that tries to open `libSDL3.so.0`.
After changing DXVK, smoke-test a cold launch to the main menu on a real
Vulkan-capable Android phone, not only the Java launcher.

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

## Experimental mobile interface branch

The mobile drawer uses existing game commands. Select a unit, factory or
builder to show the enlarged grid above the command bar. Use the chevron
to lower or restore the HUD; the launcher groups manual imports and voice
settings into expandable sections. Mods with nonstandard command layouts
retain their original widgets.

Before shipping, run a cold start and a skirmish on real Android Vulkan
hardware. Check at least 16:9, a cutout-equipped wide phone in both
landscape directions, and a 4:3 tablet. Check selection, pinch, minimap,
a full production queue, drag away from a button, collapse/reopen,
pause/back, background/resume and a second match after exiting. Verify
English and Russian launcher access at large font size. Compare frame
times on the same late-game replay with the bar open, folded, and with
the previous build at identical resolution/settings and simulation speed.
Report p95/p99, the share above 22.2 ms, and the number above 100 ms;
the desktop simulation and network protocol are not changed here.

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
