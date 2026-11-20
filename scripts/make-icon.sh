#!/bin/bash
# NSImage reads SVG natively, so no extra renderer has to be installed.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cat > "$work/render.swift" <<'SWIFT'
import AppKit
let svg = URL(fileURLWithPath: CommandLine.arguments[1])
let folder = URL(fileURLWithPath: CommandLine.arguments[2])
guard let image = NSImage(contentsOf: svg) else { fatalError("cannot read \(svg.path)") }
for (name, size) in CommandLine.arguments.dropFirst(3).map({ ($0, Int($0.split(separator: ":")[1])!) }) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(String(name.split(separator: ":")[0])))
}
SWIFT

iconset="$work/Burrow.iconset"
mkdir -p "$iconset"
sizes=()
for size in 16 32 128 256 512; do
  sizes+=("icon_${size}x${size}.png:$size" "icon_${size}x${size}@2x.png:$((size * 2))")
done
swift "$work/render.swift" "$root/Resources/Burrow.svg" "$iconset" "${sizes[@]}"
iconutil -c icns "$iconset" -o "$root/Resources/Burrow.icns"
mkdir -p "$root/docs"
cp "$iconset/icon_512x512.png" "$root/docs/icon.png"
echo "$root/Resources/Burrow.icns"
