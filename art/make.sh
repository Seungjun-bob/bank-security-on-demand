#!/bin/bash
# icon.svg를 고친 뒤에 한 번 돌린다
set -e; cd "$(dirname "$0")"; T=$(mktemp -d)/AppIcon.iconset; mkdir -p "$T"
for s in 16 32 128 256 512; do rsvg-convert -w $s -h $s icon.svg -o "$T/icon_${s}x$s.png"; rsvg-convert -w $((s*2)) -h $((s*2)) icon.svg -o "$T/icon_${s}x$s@2x.png"; done
iconutil -c icns "$T" -o AppIcon.icns; ls -la AppIcon.icns | awk '{print $5,$9}'
