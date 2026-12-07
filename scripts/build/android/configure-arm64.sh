#!/usr/bin/env bash
# Configure only; no SDK license acceptance or installation on a device.
set -euo pipefail

root="$(cd "$(dirname "$0")/../../.." && pwd)"
sdk_default="$HOME/Library/Android/sdk"
[[ "$(uname -s)" == Darwin ]] || sdk_default="$HOME/Android/Sdk"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$sdk_default}}"
ndk="${ANDROID_NDK_HOME:-}"
if [[ -z "$ndk" ]]; then
    for candidate in "$sdk"/ndk/*; do
        if [[ -f "$candidate/build/cmake/android.toolchain.cmake" ]]; then ndk="$candidate"; fi
    done
fi
if [[ -z "$ndk" || ! -f "$ndk/build/cmake/android.toolchain.cmake" ]]; then
    echo "Install NDK (Side by side) in Android Studio SDK Manager, or set ANDROID_NDK_HOME to an installed NDK." >&2
    exit 2
fi
: "${VCPKG_ROOT:?Set VCPKG_ROOT to the checked-out vcpkg tool}"
: "${IMPERIUM_ANDROID_DXVK_SOURCE:?Set IMPERIUM_ANDROID_DXVK_SOURCE to the compatible DXVK source checkout}"
: "${IMPERIUM_ANDROID_DXVK_LIB_DIR:?Set IMPERIUM_ANDROID_DXVK_LIB_DIR to the ARM64 Android DXVK runtime}"
cmake_bin="${CMAKE_COMMAND:-cmake}"

exec "$cmake_bin" -S "$root" -B "${IMPERIUM_ANDROID_BUILD_DIR:-$root/build/android-arm64-lan}" -G Ninja \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCMAKE_TOOLCHAIN_FILE="$VCPKG_ROOT/scripts/buildsystems/vcpkg.cmake" \
    -DVCPKG_CHAINLOAD_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
    -DANDROID_NDK="$ndk" -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-29 -DANDROID_STL=c++_shared \
    -DVCPKG_TARGET_TRIPLET=arm64-android -DRTS_BUILD_OPTION_FFMPEG=OFF \
    -DIMPERIUM_ANDROID_DXVK_SOURCE="$IMPERIUM_ANDROID_DXVK_SOURCE" \
    -DIMPERIUM_ANDROID_DXVK_LIB_DIR="$IMPERIUM_ANDROID_DXVK_LIB_DIR" "$@"
