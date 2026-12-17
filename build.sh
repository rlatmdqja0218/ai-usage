#!/bin/zsh
set -e
cd "$(dirname "$0")"
rm -rf build && mkdir -p build/AppIcon.iconset "build/AI 한도.app/Contents/MacOS" "build/AI 한도.app/Contents/Resources"
# Apple 실리콘·Intel 둘 다 돌아가는 유니버설 앱
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $arch-apple-macos14.0 main.swift ui.swift logos.swift -o build/AILimit-$arch
done
lipo -create build/AILimit-arm64 build/AILimit-x86_64 -output "build/AI 한도.app/Contents/MacOS/AILimit"
strip -x "build/AI 한도.app/Contents/MacOS/AILimit"
cp Info.plist "build/AI 한도.app/Contents/"
swift icon.swift build/icon.png
for z in 16 32 128 256 512; do sips -z $z $z build/icon.png --out build/AppIcon.iconset/icon_${z}x${z}.png >/dev/null; sips -z $((z*2)) $((z*2)) build/icon.png --out build/AppIcon.iconset/icon_${z}x${z}@2x.png >/dev/null; done
iconutil -c icns build/AppIcon.iconset -o "build/AI 한도.app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "build/AI 한도.app"
echo built
