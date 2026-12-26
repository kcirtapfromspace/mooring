#!/bin/bash
# The Mac App Store version of Mooring: the same source built with
# MOORING_STORE, run in the App Sandbox. See docs/APP-STORE.md.
#
#   scripts/appstore.sh build            dist/app-store/Mooring.app, sandboxed
#                                        and signed ad hoc, to try on this Mac
#   scripts/appstore.sh package PROFILE  dist/app-store/Mooring.pkg from that
#                                        app, signed for App Store Connect
#   scripts/appstore.sh pictures REMOTE  build/app-store/listing/pictures, the
#                                        page's pictures; REMOTE is an image to
#                                        show as the other Mac's screen
#
# PROFILE is a Mac App Store provisioning profile for the bundle ID. Packaging
# needs the "Apple Distribution" and "3rd Party Mac Developer Installer"
# certificates in the keychain, and only this script, build/app-store and
# dist/app-store, so another Mac can do it. VERSION, BUILD and BUNDLE_ID
# override the defaults below. Nothing is uploaded.
set -euo pipefail
project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$project_root"
out="$project_root/dist/app-store"
app="$out/Mooring.app"
plist="$app/Contents/Info.plist"

build() {
    local developer_dir swift_target macos_floor rust_target sdk_path work source icon
    local swift_sources=()
    developer_dir="$(python3 scripts/native-targets.py setting developerDir)"
    export DEVELOPER_DIR="$developer_dir"
    python3 scripts/native-targets.py check
    python3 scripts/native-targets.py toolchain
    swift_target="$(python3 scripts/native-targets.py setting swiftTarget)"
    macos_floor="$(python3 scripts/native-targets.py setting macOS)"
    rust_target="$(python3 scripts/native-targets.py setting rustTarget)"
    sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
    rm -rf "$out"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    work="$(mktemp -d "$project_root/dist/.app-store.XXXXXX")"
    # shellcheck disable=SC2064
    trap "rm -rf '$work'" EXIT

    # The icon and the Rust library don't depend on each other.
    ( swiftc -O -swift-version 5 -parse-as-library -sdk "$sdk_path" -target "$swift_target" -framework AppKit \
          app/MooringBrand.swift scripts/render-brand.swift -o "$work/render-brand"
      "$work/render-brand" "$work/Mooring.iconset"
      iconutil -c icns "$work/Mooring.iconset" -o "$app/Contents/Resources/Mooring.icns" ) &
    icon=$!

    # No internet feature, command-line tool or Sparkle in this version. Its
    # own target folder, so the features of the other builds never mix in.
    MACOSX_DEPLOYMENT_TARGET="$macos_floor" cargo build --locked --release --package mooring-session \
        --target "$rust_target" --target-dir "$project_root/target/app-store"
    wait "$icon"
    while IFS= read -r source; do swift_sources+=("$source"); done < <(python3 scripts/native-targets.py sources app-store)
    swiftc -O -swift-version 5 -warnings-as-errors -parse-as-library -D MOORING_STORE \
        -sdk "$sdk_path" -target "$swift_target" \
        -framework AppKit -framework Foundation -framework Network -framework ServiceManagement \
        -framework Security -framework SystemConfiguration -framework ScreenCaptureKit -framework VideoToolbox \
        -framework CoreMedia -framework CoreVideo -framework Metal -framework MetalKit -framework CoreImage \
        -framework AVFoundation -framework AudioToolbox \
        -import-objc-header crates/mooring-session/include/mooring_session.h \
        -L "$project_root/target/app-store/$rust_target/release" -lmooring_session \
        -Xlinker -dead_strip "${swift_sources[@]}" -o "$app/Contents/MacOS/Mooring"
    strip -x "$app/Contents/MacOS/Mooring"
    [[ "$(lipo -archs "$app/Contents/MacOS/Mooring")" = arm64 ]] || { echo 'Expected an Apple silicon executable' >&2; exit 1; }

    python3 scripts/collect-licenses.py --check
    cp docs/THIRD-PARTY-NOTICES.txt LICENSE "$app/Contents/Resources/"
    cp build/app-store/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
    cp app/Info.plist "$plist"
    write_plist
    check_contents
    chmod -R a+rX "$app"
    codesign --force --sign - --options runtime --entitlements build/app-store/Mooring.entitlements "$app"
    codesign --verify --strict "$app"
    printf 'Built %s (sandboxed, ad hoc, for this Mac only)\n' "$app"
}

set_key() { plutil -replace "$1" "$2" "$3" "$plist"; }
write_plist() {
    local key version="${VERSION:-1.0.0}" sdk_version sdk_build
    for key in $(plutil -convert json -o - "$plist" | python3 -c 'import json,sys; print(*[k for k in json.load(sys.stdin) if k.startswith("SU")])'); do
        plutil -remove "$key" "$plist"
    done
    sdk_version="$(xcrun --sdk macosx --show-sdk-version)"; sdk_build="$(xcrun --sdk macosx --show-sdk-build-version)"
    set_key CFBundleIdentifier -string "${BUNDLE_ID:-dev.mooring.Mooring}"
    set_key CFBundleShortVersionString -string "$version"
    set_key MooringReleaseVersion -string "$version"
    [[ -z "${BUILD:-}" ]] || set_key CFBundleVersion -string "$BUILD"
    set_key LSApplicationCategoryType -string public.app-category.utilities
    set_key NSHumanReadableCopyright -string "Copyright © 2026 Nereus Data. Open source under the MIT License."
    set_key CFBundleSupportedPlatforms -json '["MacOSX"]'
    set_key DTPlatformName -string macosx
    set_key DTPlatformVersion -string "$sdk_version"
    set_key DTPlatformBuild -string "$sdk_build"
    set_key DTSDKName -string "macosx$sdk_version"
    set_key DTSDKBuild -string "$sdk_build"
    set_key DTXcode -string "$(xcodebuild -version | awk 'NR==1 {split($2, v, "."); printf "%02d%d%d", v[1], v[2], v[3]}')"
    set_key DTXcodeBuild -string "$(xcodebuild -version | sed -n 's/^Build version //p')"
    set_key BuildMachineOSBuild -string "$(sw_vers -buildVersion)"
    plutil -lint -s "$plist" build/app-store/Mooring.entitlements build/app-store/PrivacyInfo.xcprivacy
}

# What Apple refuses, or what this version says it leaves out, must be absent
# from the finished program, not only from its source list.
check_contents() {
    local binary="$app/Contents/MacOS/Mooring" word found=0
    strings - "$binary" > "$out/.strings"
    for word in CGVirtualDisplay Sparkle /usr/bin/ssh wayvnc x11vnc 'Linux desktop' 'Linux Desktop' 'SSH target' 'through SSH' SUFeedURL iroh; do
        if grep -Fq "$word" "$out/.strings"; then printf 'The App Store build still contains "%s"\n' "$word" >&2; found=1; fi
    done
    rm -f "$out/.strings"
    if otool -L "$binary" | grep -E '@rpath|PrivateFrameworks'; then echo 'Unexpected library' >&2; found=1; fi
    if [[ -n "$(find "$app/Contents" -type f -perm -u+x ! -path "$binary")" ]]; then echo 'Unexpected second program' >&2; found=1; fi
    return "$found"
}

package() {
    local profile="$1" team id want cert app_id pkg_id entitlements="$out/Mooring.entitlements"
    [[ -d "$app" ]] || { echo "Build it first: scripts/appstore.sh build" >&2; exit 1; }
    cp build/app-store/Mooring.entitlements "$entitlements"
    security cms -D -i "$profile" > "$out/profile.plist"
    team="$(plutil -extract TeamIdentifier.0 raw "$out/profile.plist")"
    id="$(plutil -extract CFBundleIdentifier raw "$plist")"
    want="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$out/profile.plist")"
    [[ "$want" == "$team.$id" ]] || { echo "The profile is for $want, not $team.$id" >&2; exit 1; }
    /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $team.$id" \
        -c "Add :com.apple.developer.team-identifier string $team" "$entitlements"
    cp "$profile" "$app/Contents/embedded.provisionprofile"
    xattr -cr "$app"
    # The profile names the certificate it accepts; use that one.
    cert="$(plutil -extract DeveloperCertificates.0 raw "$out/profile.plist" | base64 -D | shasum | cut -c1-40 | tr a-f A-F)"
    app_id="$(security find-identity -v -p codesigning | grep -o "$cert" | head -1)"
    pkg_id="$(security find-identity -v | sed -n "s/.*\"\(3rd Party Mac Developer Installer: .*($team)\)\".*/\1/p" | head -1)"
    [[ -n "$app_id" ]] || { echo "The profile's Apple Distribution certificate is not in the keychain" >&2; exit 1; }
    [[ -n "$pkg_id" ]] || { echo "No Mac installer certificate for $team" >&2; exit 1; }
    # Apple refuses files only their owner can read; a downloaded profile is one.
    chmod -R a+rX "$app"
    codesign --force --timestamp --options runtime --sign "$app_id" --entitlements "$entitlements" "$app"
    codesign --verify --strict --verbose=1 "$app"
    productbuild --component "$app" /Applications --sign "$pkg_id" "$out/Mooring.pkg"
    pkgutil --check-signature "$out/Mooring.pkg" | head -4
    printf 'Built %s\n' "$out/Mooring.pkg"
}

# Run after build: the same sources and library, with the picture tool in
# place of the app's own start.
pictures() {
    local remote="$1" work swift_target sources=() source
    [[ -f "$remote" ]] || { echo "No picture at $remote" >&2; exit 1; }
    export DEVELOPER_DIR="$(python3 scripts/native-targets.py setting developerDir)"
    swift_target="$(python3 scripts/native-targets.py setting swiftTarget)"
    work="$(mktemp -d)"
    # shellcheck disable=SC2064
    trap "rm -rf '$work'" EXIT
    { sed 's/^@main$//' app/Mooring.swift; cat scripts/listing-pictures.swift; } > "$work/Mooring.swift"
    while IFS= read -r source; do
        [[ "$source" == app/Mooring.swift ]] || sources+=("$source")
    done < <(python3 scripts/native-targets.py sources app-store)
    swiftc -Onone -swift-version 5 -parse-as-library -D MOORING_STORE -sdk "$(xcrun --sdk macosx --show-sdk-path)" -target "$swift_target" \
        -import-objc-header crates/mooring-session/include/mooring_session.h \
        -L "target/app-store/$(python3 scripts/native-targets.py setting rustTarget)/release" -lmooring_session \
        "${sources[@]}" "$work/Mooring.swift" -o "$work/listing-pictures"
    MOORING_HOME="$work/home" MOORING_DEFAULTS_SUITE="dev.mooring.listing-pictures" \
        "$work/listing-pictures" "$remote" build/app-store/listing/pictures
}

case "${1:-}" in
    build) build ;;
    pictures) pictures "${2:?usage: scripts/appstore.sh pictures REMOTE.png}" ;;
    package) package "${2:?usage: scripts/appstore.sh package PROFILE}" ;;
    *) echo 'usage: scripts/appstore.sh build | package PROFILE | pictures REMOTE.png' >&2; exit 2 ;;
esac
