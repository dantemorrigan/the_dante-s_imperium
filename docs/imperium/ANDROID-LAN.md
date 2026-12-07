# Experimental Android LAN port

This is native build integration for the existing C++ Zero Hour engine, not a
playable APK. The LAN milestone is a real match with a macOS host and an ARM64
Android player, using the same game content and the same 30 Hz simulation.
Internet multiplayer, store submission and Android hosting are out of scope for
that first milestone.

## Renderer reference

The GPLv3 [native Android GeneralsX port](https://github.com/molotovgit/CnC-Generals-ZeroHour-Android)
reports single-player running on Mali-G57 and explicitly does not claim LAN
multiplayer yet. Its [DXVK build notes](https://github.com/molotovgit/CnC-Generals-ZeroHour-Android/blob/main/docs/BUILDING-DXVK-ANDROID.md)
are useful for Bionic/SDL3 WSI and mobile Vulkan issues. Use it as a renderer
reference, not as the network simulation or as proof of compatibility with an
Adreno phone.

## Configure

1. Install the Android NDK (Side by side) in Android Studio SDK Manager.
2. Build the matching GeneralsX DXVK fork for aarch64-linux-android29 with
   Bionic libc, SDL3 WSI, and 16 KiB-compatible shared objects. The stock Linux
   desktop libraries and macOS libraries do not work on Android. The Android
   DXVK build and graphics smoke are remaining work, not prebuilt outputs.
3. Set VCPKG_ROOT, IMPERIUM_ANDROID_DXVK_SOURCE (headers checkout), and
   IMPERIUM_ANDROID_DXVK_LIB_DIR (directory with libdxvk_d3d8.so and
   libdxvk_d3d9.so). Run scripts/build/android/configure-arm64.sh.
4. Build z_generals with cmake --build build/android-arm64-lan --target
   z_generals. Android's target emits libmain.so with SDL_main, not a
   freestanding executable. The native entry remains the existing game entry.

## Touch controls

- Tap selects a unit, works with the active mouse scheme, and clicks HUD controls.
  Long stationary press is a context (right mouse) click.
- Drag one finger to move the camera. Drag two fingers to pan; pinch to zoom.
- Hold on the map for a quarter-second, then drag to draw a live selection box.
  Release on the map to select. A second touch or focus loss cancels the box.
- A gesture starting on HUD or a black margin cannot pan the map or activate
  a map command just because the release landed in a different area.

## Gates before calling it playable

- Package the version-matched SDLActivity and the native dependencies. Import
  locally owned game data from the Android folder picker into app storage; only
  the source-built engine overlay goes in the app. Do not bundle EA data.
- Require an app launch with a Vulkan surface, touch input and clean exit.
  Preserve desktop mouse handling and the existing desktop LAN wire protocol.
- Verify identical replay checksum checkpoints on both devices, then host a
  lobby on Mac and join by explicit IPv4 on the phone on the same Wi-Fi.
  Play a short 1× match, including unit selection, movement and production;
  collect logs from both devices and check for desynchronization or disconnects.
- On newer Android targets, request the platform's local network permission
  where required. LAN is not an Internet/NAT traversal test.

## Local test APK staging

The build wrapper `scripts/build/android/build-apk-local.sh` uses Android
SDK build-tools and the matching SDL3 Java classes. It builds an arm64-only
test APK, adds no retail assets, enables local network sockets, and signs with
an isolated local test key. `--java-smoke` validates the manifest, Java and
DEX inputs without claiming a runnable APK.

Set `JAVA_HOME` to Android Studio's JBR, `IMPERIUM_APK_WORK` to a local
staging directory, and `IMPERIUM_SDL3_JAVA` to the matching SDL3 checkout's
`android-project/app/src/main/java`. For the full build, set:

- `IMPERIUM_OVERLAY`: the source-built engine's `generalsx.big`.
- `IMPERIUM_ARM64_LIBS`: a clean directory containing `libmain.so`,
  `libSDL3.so`, `libdxvk_d3d8.so`, `libdxvk_d3d9.so`, `libc++_shared.so`
  and any additional non-system dependencies found by `llvm-readelf -d`.
  Verify the NDK ELF load segment alignment and the APK's 16 KiB alignment.
  Do not put unrelated libraries in the staging directory.

The launcher imports original game archives from two user-selected folders
into app storage before boot. An APK build is **not** release readiness:
first run the APK on a separate Android guest. Host on Mac, join by IPv4 from
Android, advance a map at normal speed, issue commands on both ends and check
both logs for stalls, disconnects or checksum mismatches. Only after this
gate is passed deliver the APK privately to Nikita for a real OnePlus 15R run.
