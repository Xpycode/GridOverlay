#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
output="../04_Exports/Checks"
mkdir -p "$output"
flags=(-swift-version 6 -strict-concurrency=complete -warnings-as-errors
       -target "$(uname -m)-apple-macos15.0" -module-cache-path "$output/modules" -parse-as-library)

check() {
    local name="$1"
    shift
    xcrun swiftc "${flags[@]}" "$@" "Checks/$name.swift" -o "$output/$name"
    "$output/$name"
}

check GridCheck GridOverlay/Grid/*.swift
check OverlayCheck GridOverlay/Grid/*.swift GridOverlay/App/GuideStrip.swift GridOverlay/App/GuidePickerExclusion.swift
check ShortcutCheck GridOverlay/Shortcut/*.swift
check CaptureCheck GridOverlay/Capture/*.swift
