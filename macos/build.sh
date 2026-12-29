#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/Codex Usage Widget.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist/fixture
cp macos/Info.plist "$app/Contents/"
plutil -lint "$app/Contents/Info.plist"
for arch in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -target "$arch-apple-macosx13.0" -O macos/main.swift -o "dist/widget-$arch"
done
bin="$app/Contents/MacOS/UsageWidget"
lipo -create dist/widget-arm64 dist/widget-x86_64 -output "$bin"
lipo "$bin" -verify_arch arm64 x86_64
lipo -info "$bin"
codesign --force --sign - "$bin"
"$bin" --check
cat > dist/fixture/codex <<'EOF'
#!/bin/bash
set -eu
[[ "$1" == "app-server" ]]
plan=pro
while IFS= read -r req; do
  case "$req" in
    *'"initialize"'*) echo '{"id":1,"result":{}}' ;;
    *'"initialized"'*) ;;
    *rateLimits*)
      echo '{"id":2,"result":{"rateLimits":{"planType":"'"$plan"'","primary":{"usedPercent":17,"windowDurationMins":300},"secondary":{"usedPercent":32,"windowDurationMins":10080}}}}'
      plan=plus ;;
    *) exit 1 ;;
  esac
done
EOF
chmod +x dist/fixture/codex
PATH="$PWD/dist/fixture:$PATH" "$bin" --client-check
mkdir -p dist/Widget.iconset
sips --padToHeightWidth 520 520 --padColor 10251E dist/en-Codex.png --out dist/icon.png >/dev/null
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" dist/icon.png --out "dist/Widget.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size*2))" "$((size*2))" dist/icon.png --out "dist/Widget.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns dist/Widget.iconset -o "$app/Contents/Resources/Widget.icns"
codesign --force --sign - --identifier io.github.zpl379852428-spec.codexusage "$app"
codesign --verify --deep --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" dist/CodexUsageWidget-v1.9.0-macOS.zip
unzip -t dist/CodexUsageWidget-v1.9.0-macOS.zip
