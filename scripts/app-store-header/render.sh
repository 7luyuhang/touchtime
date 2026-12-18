#!/bin/bash
#
# Renders the App Store product page header video: 3840 x 1646, a seamless
# loop of the Slide to Adjust control on Liquid Glass, sliding a day through
# the sky behind it.
#
# Builds the render app out of the app's own sky, star and cloud sources,
# steps it through the loop in a simulator made for the purpose, with a
# screenshot of every frame, and encodes the screenshots.
#
# Usage: scripts/app-store-header/render.sh [output.mp4]

set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
tool="$root/scripts/app-store-header"
out="$root/build/app-store-header"
output="${1:-$out/touchtime-header.mp4}"

# App Store Connect takes 30 or 60 frames per second, and 5 to 30 seconds
frames_per_second=30
loop_seconds=20
frame_count=$((frames_per_second * loop_seconds))

app="$out/HeaderRender.app"
bundle_id=com.time.touchtime.header-render
frames="$out/frames"
# CaptureLayout's canvas is laid out for this screen
device_type="iPhone 17 Pro Max"
device_name="TT Header Render"

# The app target's language settings (see touchtime.xcodeproj)
swift_flags=(
    -swift-version 5
    -default-isolation MainActor
    -enable-upcoming-feature MemberImportVisibility
    -enable-upcoming-feature NonisolatedNonsendingByDefault
    -enable-upcoming-feature InferIsolatedConformances
    -enable-upcoming-feature InferSendableFromCaptures
    -enable-upcoming-feature GlobalActorIsolatedTypesUsability
    -enable-upcoming-feature DisableOutwardActorInference
)

# The app's sources the header is drawn with
app_sources=(
    "$root/Shared/SkyColorGradient.swift"
    "$root/Shared/SolarCalculator.swift"
    "$root/Shared/MoonAstronomy.swift"
    "$root/Shared/MoonPhase.swift"
    "$root/Shared/TimeZoneCoordinates.swift"
    "$root/Shared/WorldCities.swift"
    "$root/Shared/WeatherConditionHelper.swift"
    "$root/Shared/StarsView.swift"
    "$root/Shared/StarParticle.swift"
    "$root/touchtime/Shader/CloudDrift.swift"
    "$root/touchtime/Shader/WeatherTimeline.swift"
)

build() {
    echo "Building..."
    rm -rf "$app"
    mkdir -p "$app"
    cp "$tool/RenderApp/Info.plist" "$app/Info.plist"

    xcrun -sdk iphonesimulator swiftc -O -parse-as-library \
        -target arm64-apple-ios26.0-simulator "${swift_flags[@]}" \
        -module-name HeaderRender \
        "${app_sources[@]}" "$tool"/RenderApp/*.swift "$tool/CaptureLayout.swift" \
        -o "$app/HeaderRender"

    # SwiftUI looks its shaders up in the bundle's default library
    local toolchain
    toolchain="$(xcodebuild -showComponent MetalToolchain | sed -n 's/^Toolchain Identifier: //p')"
    xcrun -toolchain "$toolchain" -sdk iphonesimulator metal -c -ffast-math \
        -target air64-apple-ios26.0-simulator \
        "$root/touchtime/Shader/CloudDrift.metal" -o "$out/CloudDrift.air"
    xcrun -toolchain "$toolchain" -sdk iphonesimulator metallib "$out/CloudDrift.air" -o "$app/default.metallib"
    rm "$out/CloudDrift.air"

    xcrun swiftc -O "$tool/Encoder/main.swift" "$tool/CaptureLayout.swift" -o "$out/encode"
}

capture() {
    echo "Starting a simulator..."
    local device documents frame waited
    device="$(xcrun simctl create "$device_name" "$device_type")"
    trap "xcrun simctl delete $device" EXIT
    xcrun simctl boot "$device"
    xcrun simctl bootstatus "$device" > /dev/null
    xcrun simctl install "$device" "$app"
    xcrun simctl launch "$device" "$bundle_id" -frames "$frame_count" -fps "$frames_per_second" > /dev/null
    documents="$(xcrun simctl get_app_container "$device" "$bundle_id" data)/Documents"
    # Until the launch animation is over
    sleep 5

    rm -rf "$frames"
    mkdir -p "$frames"
    for ((frame = 0; frame < frame_count; frame++)); do
        # See FrameStepper in the render app
        printf '%d' "$frame" > "$documents/request.txt"
        waited=0
        until [[ "$(cat "$documents/ready.txt" 2> /dev/null)" == "$frame" ]]; do
            sleep 0.01
            if ((++waited > 3000)); then
                printf '\nThe render app stopped answering at frame %d\n' "$frame" >&2
                exit 1
            fi
        done
        # Unmasked, for the canvas's corners under the screen's rounded ones
        xcrun simctl io "$device" screenshot --type=png --mask=ignored \
            "$(printf '%s/%04d.png' "$frames" "$frame")" > /dev/null 2>&1
        printf '\rFrame %d of %d' "$((frame + 1))" "$frame_count"
    done
    printf '\n'

    xcrun simctl delete "$device"
    trap - EXIT
}

build
capture
echo "Encoding..."
"$out/encode" "$frames" "$frames_per_second" "$output"
