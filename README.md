# 사용량

Claude와 ChatGPT(Codex) 구독의 남은 사용 한도를 링으로 보여 주는 작은 앱이에요. **Mac**과 **Windows**판이 따로 있어요.

| | 설치 | 릴리스 |
|---|---|---|
| Mac | [아래 설치](#설치) (`install.sh`) | `v1.x` |
| Windows | [Windows](#windows) (`install.ps1`) | `windows-v1.x` |

Mac판은 메뉴 막대에 링으로 떠요. 와이파이·배터리 왼쪽에 다른 메뉴 막대 아이콘처럼 떠요. Dock에는 뜨지 않아요.

<p align="center">
  <img src="docs/card-light.png" width="340" alt="메뉴를 열었을 때의 카드(밝은 모드): 서비스마다 링, 큰 숫자, 5시간·주간 한도와 초기화 시각">
  <img src="docs/card-dark.png" width="340" alt="같은 카드(어두운 모드)">
</p>

<sub>메뉴를 열었을 때 맨 위에 나오는 카드예요. 그림은 예시 값이에요.</sub>

## 보는 법

- **메뉴 막대의 링**: 서비스마다 하나씩 떠요. 원(호)은 5시간 한도가 얼마나 남았는지예요. 아래 틈의 점 4개는 주간 한도예요 (점 하나가 25%).
- **숫자**는 메뉴 막대에 띄우지 않아요. 아이콘에 마우스를 올리면 말풍선으로, 누르면 메뉴의 카드에서 볼 수 있어요.
- **카드**: 서비스마다 큰 숫자(5시간 남은 %)와 초기화 시각, 주간 남은 %가 나와요. 10% 이하로 남으면 "곧 소진"이라고 적혀요. 메뉴 색(밝음·어두움)을 따라가요.
- **메뉴**: 지금 새로고침, 표시할 서비스, 남은 %와 사용한 % 바꾸기, 새로고침 간격, 로그인 시 자동 실행.
- **표시할 서비스**: Claude나 ChatGPT 하나만 쓴다면 메뉴에서 다른 하나를 끄면 돼요. 끈 서비스는 아이콘과 카드에서 빠지고 한도도 확인하지 않아요. 하나는 켜 두어야 해요.
- **시동 모션**: 값을 처음 불러올 때와 메뉴를 열 때, 호가 0%에서 지금 값까지 차오르고 이어서 점이 하나씩 켜져요. 시스템 설정의 "동작 줄이기"를 켜 두면 바로 최종 값으로 보여요.
- 아이콘 자리를 옮기려면 ⌘를 누른 채 끌면 돼요.

## 필요한 것

- macOS 14 이상 (Apple 실리콘·Intel 모두)
- [CodexBar](https://github.com/steipete/CodexBar): 한도 값을 이 앱이 CodexBar의 명령줄 도구로 읽어 와요. 아래 한 줄 설치를 쓰면 함께 설치돼요.
- 쓰는 서비스(Claude, Codex)에 로그인되어 있어야 해요. 하나만 쓴다면 그것만 로그인하고 나머지는 메뉴에서 끄면 돼요. Gemini는 CodexBar에서 Gemini CLI로 로그인되어 있으면 자동으로 함께 보여요.

## 설치

터미널에 한 줄만 붙여 넣으면 돼요. CodexBar가 없으면 함께 설치하고, 앱을 실행까지 해요.

```bash
curl -fsSL https://raw.githubusercontent.com/rlatmdqja0218/ai-usage/main/install.sh | bash
```

- 관리자 암호는 묻지 않아요.
- CodexBar는 공식 GitHub 릴리스에서 받고, 체크섬과 개발자 서명을 확인한 뒤에만 설치해요.
- 이미 설치되어 있으면 최신 버전으로 바꿔 넣어요. 업데이트할 때도 같은 줄을 쓰면 돼요.
- 스크립트가 하는 일은 [install.sh](install.sh)에서 볼 수 있어요.

### AI 비서에게 설치를 맡길 때

이 저장소 링크를 주고 "설치해 줘"라고 하면, 위 한 줄을 실행하면 돼요. 설치가 끝나면 메뉴 막대 오른쪽, 와이파이 왼쪽에 링이 떠요. 값은 30초쯤 뒤에 들어와요.

### 직접 받아서 설치하기

1. [Releases](../../releases/latest)에서 `AI-Limit-Notch.zip`을 받아 압축을 풀고, `사용량.app`을 `응용 프로그램` 폴더로 옮겨요.
2. [CodexBar](https://github.com/steipete/CodexBar/releases/latest)도 받아 `응용 프로그램` 폴더에 넣어요. 없으면 링을 눌렀을 때 메뉴에 **CodexBar 설치하기…**가 떠요.
3. 처음 열 때 "확인되지 않은 개발자" 경고가 뜨면 **완료**를 누르고, **시스템 설정 → 개인정보 보호 및 보안**에서 **그래도 열기**를 눌러요. 이 앱은 Apple 공증을 받지 않아서 그래요.

## Windows

Windows 10(1607 이상)·11에서도 돌아가요. 작업 표시줄 오른쪽 알림 영역에 서비스마다 링 아이콘이 하나씩 떠요.

PowerShell에 한 줄만 붙여 넣으면 돼요. 관리자 권한은 필요 없어요.

```powershell
irm https://raw.githubusercontent.com/rlatmdqja0218/ai-usage/main/install.ps1 | iex
```

- **CodexBar가 필요 없어요.** Claude Code(`claude`)나 Codex(`codex`)에 로그인해 두면, 그 로그인 정보로 사용량을 직접 읽어요. 토큰 파일에는 쓰지 않아요.
- **왼쪽 클릭**: 사용량 카드, **오른쪽 클릭**: 설정 메뉴(표시할 서비스, 남은 %/사용한 %, 새로고침 간격, 로그인 시 자동 실행, 종료).
- 링은 작업 표시줄에 늘 보이게 스스로 고정돼요. 숨기고 싶으면 작업 표시줄 설정에서 끄면 그대로 둬요.
- Claude가 로그인돼 있지 않으면 카드의 Claude 줄을 누르세요. 로그인 창이 뜨고 브라우저에서 허용하면 끝나요. 토큰이 만료되면 앱이 `claude -p /usage`(모델을 부르지 않는 명령)를 몰래 실행해 새로 고쳐요.
- Codex에서 "한 번 열면 다시 보여요"가 뜨면 `codex`를 한 번 실행하면 돼요.
- 설치 위치: `%LOCALAPPDATA%\Programs\ai-usage\ai-usage.exe`. 지우려면 메뉴에서 종료한 뒤 그 폴더를 지우면 돼요.
- 서명되지 않은 앱이라 백신이 처음에 확인을 요청할 수 있어요.
- 직접 받으려면 [Releases](../../releases)에서 `windows-v`로 시작하는 버전의 `ai-usage-windows-x64.exe`(ARM PC는 `-arm64.exe`)를 받아 실행하면 돼요.

## 가볍게 만든 부분

- AppKit과 CoreGraphics만 써요. SwiftUI, 웹뷰, 외부 라이브러리는 없어요.
- 가만히 있을 때 메모리는 약 12MB, CPU는 0%예요. 메뉴 막대 그림은 값이 바뀔 때 한 번만 그려요.
- 한도는 정해 둔 간격(기본 2분)마다 한 번씩만 확인하고, Mac이 잠자는 동안은 멈춰요.

## 직접 빌드하기

Xcode 명령줄 도구가 있으면 돼요.

```bash
./build.sh
```

`build/사용량.app`이 만들어져요.

Windows판은 Go만 있으면 어느 OS에서나 빌드돼요: `windows/build.sh` → `build/ai-usage-windows-x64.exe`, `-arm64.exe`.

## 참고

- 로고는 [Simple Icons](https://simpleicons.org)(CC0)에서 가져왔어요. 각 로고의 상표권은 해당 회사에 있어요.
- 이 앱은 Anthropic, OpenAI, Google과 관련이 없는 개인 프로젝트예요.

## 라이선스

MIT
