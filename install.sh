#!/bin/bash
# 사용량 설치 스크립트
#
#   curl -fsSL https://raw.githubusercontent.com/rlatmdqja0218/ai-limit-notch/main/install.sh | bash
#
# 하는 일
# 1. CodexBar가 없으면 공식 GitHub 릴리스에서 받아 설치해요.
#    받은 파일은 SHA-256과 개발자 서명(Peter Steinberger, Y5PE65HELJ)을 확인한 뒤에만 설치해요.
# 2. 사용량 최신 릴리스를 받아 응용 프로그램 폴더에 설치해요 (이전 버전은 바꿔 넣어요).
# 3. 사용량 앱을 실행해요. 메뉴 막대 오른쪽, 와이파이 왼쪽에 링이 떠요.
#
# 관리자 암호는 묻지 않아요. /Applications에 쓸 수 없으면 ~/Applications에 설치해요.
set -euo pipefail

REPO="rlatmdqja0218/ai-limit-notch"
APP_NAME="사용량.app"
CODEXBAR_REPO="steipete/CodexBar"
CODEXBAR_TEAM="Y5PE65HELJ"

say()  { printf '\033[1m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[31m설치하지 못했어요:\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || fail "macOS에서만 쓸 수 있어요."
major="$(sw_vers -productVersion | cut -d. -f1)"
[ "$major" -ge 14 ] || fail "macOS 14 이상이 필요해요. (지금: $(sw_vers -productVersion))"

# 설치할 폴더: /Applications에 쓸 수 있으면 거기, 아니면 ~/Applications
if [ -n "${AILIMIT_DEST:-}" ]; then DEST="$AILIMIT_DEST"; mkdir -p "$DEST"   # 다른 폴더에 설치하고 싶을 때
elif [ -w /Applications ]; then DEST="/Applications"; else DEST="$HOME/Applications"; mkdir -p "$DEST"; fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# 1. CodexBar ---------------------------------------------------------------
has_codexbar() {
  for p in "/Applications/CodexBar.app/Contents/Helpers/CodexBarCLI" \
           "$HOME/Applications/CodexBar.app/Contents/Helpers/CodexBarCLI" \
           "/opt/homebrew/bin/codexbar" "/usr/local/bin/codexbar"; do
    [ -x "$p" ] && return 0
  done
  return 1
}

if has_codexbar && [ -z "${AILIMIT_REINSTALL_CODEXBAR:-}" ]; then   # 다시 설치하려면 AILIMIT_REINSTALL_CODEXBAR=1
  say "CodexBar가 이미 있어요."
else
  say "CodexBar를 공식 GitHub 릴리스에서 받는 중… (약 90MB)"
  url="$(curl -fsSL "https://api.github.com/repos/$CODEXBAR_REPO/releases/latest" \
        | grep -o '"browser_download_url": *"[^"]*CodexBar-macos-universal-[^"]*\.zip"' \
        | grep -v dSYM | head -1 | sed 's/.*"\(https[^"]*\)"/\1/')"
  [ -n "$url" ] || fail "CodexBar 다운로드 주소를 찾지 못했어요. https://github.com/$CODEXBAR_REPO/releases 에서 직접 설치해 주세요."
  curl -fsSL -o "$TMP/codexbar.zip" "$url"
  curl -fsSL -o "$TMP/codexbar.zip.sha256" "$url.sha256"
  want="$(awk '{print $1}' "$TMP/codexbar.zip.sha256")"
  got="$(shasum -a 256 "$TMP/codexbar.zip" | awk '{print $1}')"
  [ "$want" = "$got" ] || fail "CodexBar 파일의 체크섬이 맞지 않아요. 설치를 멈췄어요."
  mkdir "$TMP/codexbar" && ditto -x -k "$TMP/codexbar.zip" "$TMP/codexbar"
  cb="$(find "$TMP/codexbar" -maxdepth 2 -name 'CodexBar.app' -type d | head -1)"
  [ -n "$cb" ] || fail "받은 파일에 CodexBar.app이 없어요."
  codesign --verify --deep --strict "$cb" 2>/dev/null || fail "CodexBar 서명을 확인하지 못했어요. 설치를 멈췄어요."
  team="$(codesign -dv "$cb" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
  [ "$team" = "$CODEXBAR_TEAM" ] || fail "CodexBar 개발자 서명이 예상과 달라요 ($team). 설치를 멈췄어요."
  rm -rf "$DEST/CodexBar.app"
  ditto "$cb" "$DEST/CodexBar.app"
  say "CodexBar를 $DEST 에 설치했어요."
fi

# 2. 사용량 ----------------------------------------------------------------
say "사용량 최신 버전을 받는 중…"
curl -fsSL -o "$TMP/ai.zip" "https://github.com/$REPO/releases/latest/download/AI-Limit-Notch.zip" \
  || fail "사용량 앱을 받지 못했어요. 인터넷 연결을 확인해 주세요."
mkdir "$TMP/ai" && ditto -x -k "$TMP/ai.zip" "$TMP/ai"
[ -d "$TMP/ai/$APP_NAME" ] || fail "받은 파일에 $APP_NAME 이 없어요."
codesign --verify --deep "$TMP/ai/$APP_NAME" 2>/dev/null || fail "받은 앱이 손상되었어요."

pkill -x AILimit 2>/dev/null || true   # 이전 버전이 실행 중이면 닫고 바꿔 넣음
sleep 1
rm -rf "$DEST/$APP_NAME"
rm -rf "$DEST/AI 한도.app"   # 예전 이름(v1.5.0까지)으로 깔린 앱은 새 이름으로 바꿔 넣음
ditto "$TMP/ai/$APP_NAME" "$DEST/$APP_NAME"
# Apple 공증을 받지 않은 앱이라, 브라우저로 받았을 때 붙는 '격리' 표시가 있으면 지워서 첫 실행 경고 없이 열리게 함
xattr -dr com.apple.quarantine "$DEST/$APP_NAME" 2>/dev/null || true
say "사용량 앱을 $DEST 에 설치했어요."

# 3. 실행 -------------------------------------------------------------------
open "$DEST/$APP_NAME"
say "실행했어요. 메뉴 막대 오른쪽(와이파이 왼쪽)에 링이 떠요. 처음 값이 뜨기까지 30초쯤 걸릴 수 있어요."
cat <<'EOF'

다음 단계
- Claude Code나 Codex(ChatGPT)에 로그인되어 있어야 값이 떠요. 하나만 쓴다면 링을 눌러 '표시할 서비스'에서 다른 하나를 끄면 돼요.
- 로그인할 때 자동으로 켜려면: 링을 누르고 '로그인 시 자동 실행'을 고르세요.
EOF
