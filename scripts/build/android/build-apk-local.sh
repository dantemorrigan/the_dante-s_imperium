#!/usr/bin/env bash
# Package the own-data LAN test APK locally. Never installs the APK on a device.
set -euo pipefail
apk_src="$(cd "$(dirname "$0")/apk" && pwd)"
sdk_default="$HOME/Library/Android/sdk"
[[ "$(uname -s)" == Darwin ]] || sdk_default="$HOME/Android/Sdk"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$sdk_default}}"
tools="${ANDROID_BUILD_TOOLS:-$sdk/build-tools/36.0.0}"
platform="${ANDROID_PLATFORM_JAR:-$sdk/platforms/android-37.0/android.jar}"
: "${JAVA_HOME:?Set JAVA_HOME to the Android Studio JBR or compatible JDK}"
: "${IMPERIUM_SDL3_JAVA:?Set IMPERIUM_SDL3_JAVA to the Java source root from our matching SDL3 checkout}"
: "${IMPERIUM_APK_WORK:?Set IMPERIUM_APK_WORK to a local staging path}"
export JAVA_HOME
export PATH="$JAVA_HOME/bin:$PATH"
mkdir -p "$IMPERIUM_APK_WORK"
work="$(mktemp -d "$IMPERIUM_APK_WORK/pack.XXXXXX")"
mkdir -p "$work/classes" "$work/dex"
sources=()
while IFS= read -r -d '' file; do sources+=("$file"); done < <(find "$apk_src/java" "$IMPERIUM_SDL3_JAVA/org/libsdl/app" -type f -name '*.java' -print0)
javac --release 8 -classpath "$platform" -d "$work/classes" "${sources[@]}"
jar cf "$work/classes.jar" -C "$work/classes" .
"$tools/d8" --min-api 29 --lib "$platform" --output "$work/dex" "$work/classes.jar"
res="$apk_src/res"
# Override only the private staging copy, never the tracked public resources.
if [[ -n "${IMPERIUM_PRIVATE_ZH_ICON:-}" ]]; then
    cp -R "$res" "$work/res"
    res="$work/res"
    python3 "$apk_src/../../../tooling/prepare-private-zh-icon.py" android \
        "$IMPERIUM_PRIVATE_ZH_ICON" "$res"
fi
"$tools/aapt2" compile --dir "$res" -o "$work/resources.zip"
"$tools/aapt2" link -I "$platform" --manifest "$apk_src/AndroidManifest.xml" \
    --min-sdk-version 29 --target-sdk-version 36 -o "$work/base.apk" "$work/resources.zip"
if [[ "${1:-}" == "--java-smoke" ]]; then
    echo "Java/D8/manifest smoke passed. No APK assembled."
    exit 0
fi
: "${IMPERIUM_ARM64_LIBS:?Set IMPERIUM_ARM64_LIBS to the verified and complete set of ARM64 native dependencies}"
: "${IMPERIUM_OVERLAY:?Set IMPERIUM_OVERLAY to the source-built generalsx.big}"
# DXVK opens SDL dynamically, so APK/ELF dependency verification alone misses
# this failure. The Android WSI patch must match the bundled unversioned SONAME.
python3 "$apk_src/../verify-dxvk-android.py" "$IMPERIUM_ARM64_LIBS/libdxvk_d3d9.so"
mkdir -p "$work/lib/arm64-v8a" "$work/assets"
for name in libmain.so libSDL3.so libdxvk_d3d8.so libdxvk_d3d9.so libc++_shared.so; do
    test -f "$IMPERIUM_ARM64_LIBS/$name"
done
for lib in "$IMPERIUM_ARM64_LIBS"/lib*.so; do
    file -L "$lib" | grep -q 'ELF 64-bit.*ARM aarch64'
    cp -L "$lib" "$work/lib/arm64-v8a/"
done
cp "$IMPERIUM_OVERLAY" "$work/assets/generalsx.big"
repo="$(cd "$apk_src/../../../.." && pwd)"
# Package the downloader as an extracted native executable so Android can
# launch it from its read-only native library directory.
ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
if [[ -z "$ndk" ]]; then
    for candidate in "$sdk"/ndk/*; do
        [[ -d "$candidate" ]] && ndk="$candidate"
    done
fi
android_cc=""
for candidate in "$ndk"/toolchains/llvm/prebuilt/*/bin/aarch64-linux-android29-clang; do
    [[ -x "$candidate" ]] && android_cc="$candidate"
done
: "${android_cc:?Set ANDROID_NDK_HOME to an Android NDK with the arm64 API 29 compiler}"
CGO_ENABLED=1 GOOS=android GOARCH=arm64 CC="$android_cc" "${GO:-go}" build -trimpath \
    -ldflags '-extldflags=-Wl,-z,max-page-size=16384' \
    -o "$work/lib/arm64-v8a/libimperium_game_download.so" \
    "$repo/scripts/build/release/imperium-launch.go"
go_root="$("${GO:-go}" env GOROOT)"
if [[ -f "$go_root/LICENSE" ]]; then
    cp "$go_root/LICENSE" "$work/assets/LICENSE-Go.txt"
elif [[ -f "$(dirname "$go_root")/LICENSE" ]]; then
    cp "$(dirname "$go_root")/LICENSE" "$work/assets/LICENSE-Go.txt"
fi
mkdir -p "$work/assets/fonts"
cp "$repo"/assets/fonts/*.ttf "$repo"/assets/fonts/LICENSE.* "$work/assets/fonts/"
cp "$work/dex/classes.dex" "$work/"
(
    cd "$work"
    zip -q -0 -r base.apk lib assets classes.dex
)
"$tools/zipalign" -f -P 16 4 "$work/base.apk" "$work/aligned.apk"
key="$IMPERIUM_APK_WORK/imperium-local-test.jks"
if [[ ! -e "$key" ]]; then
    (umask 077; keytool -genkeypair -keystore "$key" -storepass android -keypass android \
        -alias imperium -keyalg RSA -keysize 2048 -validity 3650 -dname "CN=Imperium Local Test")
fi
apk="$IMPERIUM_APK_WORK/Imperium-Zero-Hour-Android-LAN-test.apk"
if [[ -n "${IMPERIUM_PRIVATE_ZH_ICON:-}" ]]; then
    apk="$IMPERIUM_APK_WORK/Imperium-Zero-Hour-Android-LAN-test-PRIVATE.apk"
fi
"$tools/apksigner" sign --ks "$key" --ks-pass pass:android --key-pass pass:android --out "$apk" "$work/aligned.apk"
"$tools/apksigner" verify --verbose "$apk"
"$tools/zipalign" -c -P 16 4 "$apk"
printf '%s\n' "$apk"
