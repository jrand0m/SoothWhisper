#!/usr/bin/env bash
# Regenerates Support/AppIcon.icns from make-icon.swift
set -euo pipefail
cd "$(dirname "$0")"
T=$(mktemp -d); mkdir "$T/AppIcon.iconset"
swift make-icon.swift "$T/base.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$T/base.png" --out "$T/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$T/base.png" --out "$T/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$T/AppIcon.iconset" -o ../AppIcon.icns
cp "$T/base.png" icon-1024.png
