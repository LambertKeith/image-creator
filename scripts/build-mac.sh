#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
output_dir="$project_root/dist"
app_dir="$output_dir/PardxImage.app"
contents_dir="$app_dir/Contents"
staging_dir="$output_dir/.PardxImage-dmg"
icon_source="$output_dir/.PardxImage-icon.png"
iconset_dir="$output_dir/.PardxImage.iconset"
deployment_target="13.0"

rm -rf "$app_dir"
rm -rf "$staging_dir" "$iconset_dir" "$icon_source"
mkdir -p "$contents_dir/MacOS" "$contents_dir/Resources" "$output_dir" "$iconset_dir"
swiftc -parse-as-library -target "arm64-apple-macos${deployment_target}" "$project_root/native/PardxImage.swift" -o "$contents_dir/MacOS/PardxImage-arm64" -framework Cocoa -framework WebKit -framework Security
if swiftc -parse-as-library -target "x86_64-apple-macos${deployment_target}" "$project_root/native/PardxImage.swift" -o "$contents_dir/MacOS/PardxImage-x86_64" -framework Cocoa -framework WebKit -framework Security; then
  lipo -create "$contents_dir/MacOS/PardxImage-arm64" "$contents_dir/MacOS/PardxImage-x86_64" -output "$contents_dir/MacOS/PardxImage"
else
  cp "$contents_dir/MacOS/PardxImage-arm64" "$contents_dir/MacOS/PardxImage"
fi
rm -f "$contents_dir/MacOS/PardxImage-arm64" "$contents_dir/MacOS/PardxImage-x86_64"
swiftc "$project_root/native/MakeIcon.swift" -o "$output_dir/.PardxImage-make-icon" -framework AppKit
"$output_dir/.PardxImage-make-icon" "$icon_source"
for size in 16 32 128 256 512 1024; do sips -z "$size" "$size" "$icon_source" --out "$iconset_dir/icon_${size}x${size}.png" >/dev/null; done
cp "$iconset_dir/icon_32x32.png" "$iconset_dir/icon_16x16@2x.png"
cp "$iconset_dir/icon_256x256.png" "$iconset_dir/icon_128x128@2x.png"
cp "$iconset_dir/icon_512x512.png" "$iconset_dir/icon_256x256@2x.png"
cp "$iconset_dir/icon_1024x1024.png" "$iconset_dir/icon_512x512@2x.png"
iconutil -c icns "$iconset_dir" -o "$contents_dir/Resources/AppIcon.icns"
cp "$project_root/native/Info.plist" "$contents_dir/Info.plist"
cp "$project_root/index.html" "$project_root/styles.css" "$project_root/renderer.js" "$contents_dir/Resources/"
codesign --force --sign - "$app_dir"
rm -rf "$staging_dir"
mkdir -p "$staging_dir"
cp -R "$app_dir" "$staging_dir/PardxImage.app"
ln -s /Applications "$staging_dir/Applications"
rm -f "$output_dir/PardxImage-0.1.5-macos-universal.zip" "$output_dir/PardxImage-0.1.5-macos-universal.dmg"
ditto -c -k --keepParent "$app_dir" "$output_dir/PardxImage-0.1.5-macos-universal.zip"
hdiutil create -volname "PardxImage" -srcfolder "$staging_dir" -ov -format UDZO "$output_dir/PardxImage-0.1.5-macos-universal.dmg"
rm -rf "$staging_dir" "$iconset_dir" "$icon_source" "$output_dir/.PardxImage-make-icon"
echo "已生成：$output_dir/PardxImage-0.1.5-macos-universal.dmg"
