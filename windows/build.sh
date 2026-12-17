#!/bin/zsh
# 윈도우판 빌드: Go만 있으면 Mac·Linux·Windows 어디서든 됨 (외부 라이브러리 없음)
set -e
cd "$(dirname "$0")"
GO=${GO:-go}
mkdir -p ../build
go_test() { "$GO" test ./... ; }
go_test
for a in amd64 arm64; do
  n=x64; [[ $a == arm64 ]] && n=arm64
  GOOS=windows GOARCH=$a "$GO" vet .
  GOOS=windows GOARCH=$a "$GO" build -trimpath -ldflags "-H windowsgui -s -w" -o ../build/ai-usage-windows-$n.exe .
  (cd ../build && shasum -a 256 ai-usage-windows-$n.exe > ai-usage-windows-$n.exe.sha256)
done
echo built
