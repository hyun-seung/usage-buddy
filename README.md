<img src="docs/assets/app-icon.png" width="86" align="right" alt="UsageBuddy 앱 아이콘">

# UsageBuddy

**Mac 메뉴바에서 여러 Codex 계정의 잔여 한도와 초기화 시각을 한눈에 확인하세요.**

현재 버전은 **0.8.0 (빌드 13)**입니다. [다운로드 · 사전 릴리스](https://github.com/hyun-seung/usage-buddy/releases/tag/v0.8.0) · [변경 내역](CHANGELOG.md)

작은 화면에서는 계정별 숫자나 원형 게이지, 오리·토끼·곰 캐릭터로 공간을 아끼고, 메뉴바가 가려지면 **⌥ U**로 요약을 열 수 있습니다.
계정마다 알림을 받을 한도 구간을 고를 수 있습니다. [Claude Code 상태줄 연결](#claude-code-연결)은 실험 기능입니다.

<p align="center">
  <img src="docs/assets/menu-preview.png" width="420" alt="샘플 두 계정의 잔여 한도와 초기화 시간을 보여주는 간단한 UsageBuddy 클릭 메뉴">
</p>

<p align="center"><sub>샘플 화면입니다. 계정 이름·숫자·구간은 예시이며 실제로 제공되는 한도 구간을 표시합니다.</sub></p>

**English** · Track Codex limits and reset times across accounts in the macOS menu bar. Claude Code status line support is experimental. [Build and contribute](CONTRIBUTING.md#english) · [Report a bug or suggest a feature](https://github.com/hyun-seung/usage-buddy/issues/new/choose) · [Private security reports](SECURITY.md) · [MIT License](LICENSE)

## 다운로드와 설치

**[UsageBuddy 0.8.0 다운로드](https://github.com/hyun-seung/usage-buddy/releases/tag/v0.8.0)**

macOS 14 이상을 대상으로 만든 Apple Silicon·Intel 범용 앱입니다. **현재 사전 릴리스는 로컬 서명(ad hoc)을 사용하며 Developer ID 서명과 Apple 공증을 받지 않았습니다.** 내려받은 앱은 macOS에서 실행이 차단될 수 있습니다. 실제 macOS 14 기기와 다른 Mac에서의 첫 설치는 아직 검증하지 않았습니다.

### DMG로 설치하기

1. 릴리스에서 [DMG](https://github.com/hyun-seung/usage-buddy/releases/download/v0.8.0/UsageBuddy-0.8.0-13-universal-local.dmg)와 [체크섬](https://github.com/hyun-seung/usage-buddy/releases/download/v0.8.0/UsageBuddy-0.8.0-13-universal-local.dmg.sha256)을 같은 폴더에 받습니다. 터미널에서 해당 폴더로 이동해 검사합니다.

   ```sh
   shasum -a 256 -c UsageBuddy-0.8.0-13-universal-local.dmg.sha256
   ```

2. 결과가 `OK`이면 기존 UsageBuddy를 종료하고 DMG를 엽니다. 앱을 **Applications**로 드래그해 설치하거나 교체합니다.
3. DMG를 추출하고 **응용 프로그램 → UsageBuddy**를 실행합니다. 메뉴바에서 **더 보기 → UsageBuddy 정보**를 열어 버전을 확인합니다. Dock에는 상주하지 않습니다.
4. 아래 [사용하기](#사용하기)에 따라 공식 CLI와 계정을 연결합니다. **설정 → 일반**에서 자동 실행과 필요한 알림을 켭니다.

개발자를 확인할 수 없다는 경고가 나타나면 [Apple의 앱 실행 안내](https://support.apple.com/ko-kr/102445)를 참고하거나 아래 방법으로 직접 빌드하세요. 체크섬은 파일이 게시된 기준과 일치하는지 확인하는 값이며 Apple 공증을 대신하지 않습니다.

### 소스에서 직접 빌드하기

Apple Developer Program 가입 없이 Swift 6을 제공하는 macOS 개발 도구로 빌드할 수 있습니다.

릴리스에서 [소스 ZIP](https://github.com/hyun-seung/usage-buddy/releases/download/v0.8.0/UsageBuddy-0.8.0-13-source.zip)과 [체크섬](https://github.com/hyun-seung/usage-buddy/releases/download/v0.8.0/UsageBuddy-0.8.0-13-source.zip.sha256)을 같은 폴더에 받습니다. 터미널에서 해당 폴더로 이동해 아래 명령을 실행합니다.

```sh
shasum -a 256 -c UsageBuddy-0.8.0-13-source.zip.sha256
```

결과가 `OK`이면 Finder에서 ZIP을 풀고, 같은 터미널에서 실행합니다.

```sh
cd UsageBuddy-0.8.0-13-source &&
sh scripts/build-app.sh &&
sh scripts/verify-app.sh .build/UsageBuddy.app &&
open -R .build/UsageBuddy.app
```

Finder에 표시된 앱을 응용 프로그램 폴더에 복사한 뒤 실행합니다. Codex·Claude Code CLI는 별도로 설치해야 합니다. 기존 Claude Code 연결이 있다면 앱 설치 경로를 유지하세요. [설치와 수동 업데이트 상세 안내](docs/distribution.md)

## 주요 기능

| 기능 | 제공 내용 |
| --- | --- |
| 여러 Codex 계정 | 브라우저로 새 계정 로그인, 기존 로그인 발견·추가, 표시/숨김·연결 해제 |
| 메뉴바 맞춤 표시 | 계정별 아이콘·색상·순서·표시 여부, 이름 숨김, 표시할 한도 구간 선택 |
| 메뉴바 자동 축약 | 너비에 맞춰 이름부터 생략하고 나머지 계정은 `+N`으로 표시 |
| 간단한 클릭 메뉴 | 계정별 선택 구간의 퍼센트·게이지·초기화 시간, 진행·완료를 표시하는 새로고침 |
| 사용량 / 잔여량 | 표시 기준 전환, Codex 구독 플랜과 실제 제공된 한도 구간 확인 |
| 한도 알림 | 잔여 10·20·30% 이하·초기화 알림, 계정별 알림 구간 선택, 반복 방지 |
| 연결 상태 진단 | 실패 이유·마지막 정상 조회·다음 재시도 시점, 연결별 다시 확인 |
| 자동 실행·갱신 | 로그인 시 실행 옵션, Codex 기본 60초 갱신, 절전 중 중지·복귀 처리 |
| Claude Code · 실험 기능 | 최근 세션의 상태줄에서 받은 5시간·7일 구간과 수신 상태 |

Codex 조회에 실패해도 같은 계정임을 확인할 수 있으면 마지막 정상값과 경고를 표시합니다. 계정이 바뀌거나 확인되지 않으면 이전 값을 숨깁니다.
초기화 예정 시각이 지났다는 이유만으로 사용률을 0% 또는 100%로 바꾸지 않습니다.

## 사용하기

### Codex 연결

1. [공식 Codex CLI 설치 안내](https://learn.chatgpt.com/docs/codex/cli)를 따라 CLI를 설치한 뒤 UsageBuddy를 실행합니다.
2. **계정 추가·관리 → Codex 로그인**을 누르고 브라우저에서 추가할 ChatGPT 구독 계정으로 로그인합니다. 완료되면 자동 연결됩니다.
3. 이미 로그인된 계정은 **이 기기에서 발견한 Codex 계정**의 **추가** 버튼으로 연결합니다. 연결 목록에서 **메뉴바에 표시**를 조절하거나 **연결 해제**할 수 있습니다.
4. **설정 → 계정**에서 별명·아이콘·색상·순서·메뉴바 표시 구간을 정하고, **설정 → 일반**에서 자동 실행과 필요한 알림을 켭니다. 알림은 기본적으로 꺼져 있으며 최초 켜기에서 macOS 권한을 요청합니다.

### Claude Code 연결

> **실험 기능** · [Claude Free에는 Claude Code가 포함되지 않습니다.](https://code.claude.com/docs/en/setup) 구독 한도를 제공하는 Claude Code 계정이 필요합니다. 샘플 입력과 연결 대기 화면까지 확인했으며 실제 구독 한도 수신은 아직 검증하지 않았습니다.

1. [Claude Code](https://code.claude.com/docs/en/setup)를 설치하고 터미널에서 `claude auth login`으로 구독 계정에 로그인합니다.
2. UsageBuddy를 계속 사용할 위치에서 실행하고 **계정 추가·관리 → Claude Code 연결**을 선택합니다. 이미 **첫 응답 대기**가 보이면 이 단계는 건너뜁니다.
3. 터미널에서 `claude`를 새로 실행하고 질문합니다. 첫 응답 이후 [상태줄](https://code.claude.com/docs/en/statusline)에 전달되는 구간이 수 초 안에 주황색 별 아이콘으로 표시됩니다.

Claude Code가 제공한 5시간·7일 구간만 표시합니다. 이메일 정보가 없어 여러 세션 중 최근 상태줄 하나를 표시하며 별명·색상·구간을 바꿀 수 있습니다. 새로고침 버튼으로 Claude에 요청을 보내지 않습니다. 사용하지 않는 동안에는 마지막 수신 시각을 확인하세요.

연결하면 `~/.claude/settings.json`의 `statusLine`에 앱 내부 명령을 등록합니다. 기존 상태줄은 덮어쓰지 않습니다. 다른 설정이 우선 적용되면 값이 오지 않을 수 있습니다. 앱 이동·삭제 전 **계정 추가·관리 → 연결 해제**로 명령을 제거하세요. Claude 로그인은 유지됩니다.

### 메뉴바 표시

<p align="center">
  <img src="docs/assets/display-preview.png" width="460" alt="오리·토끼·곰의 잔여 한도가 100%에서 0%로 줄면서 노란 수면이 내려가는 예시">
</p>

**설정 → 메뉴바 표시**에서 미리보기를 보며 표시 방식을 고르세요. 기본값인 **자동**은 Mac 내장 화면과 가로 폭 1440pt 이하인 화면에서 컴팩트로, 더 넓은 외부 화면에서 일반으로 표시합니다.

- **일반**은 아이콘과 퍼센트를 표시하고 계정 이름 표시 설정을 따릅니다.
- **컴팩트**는 아이콘과 숫자만 표시합니다. 예를 들어 잔여 기준에서 `68`은 68%가 남았다는 뜻입니다.
- **캐릭터**를 선택하면 같은 화면에서 계정별로 오리·토끼·곰을 고를 수 있습니다. 잔여 기준에서는 한도가 줄수록 노란 부분이 내려갑니다. 사용량 기준에서는 쓴 만큼 차오릅니다. 계정 색상과 기존 아이콘은 유지됩니다.
- **원형 게이지**는 계정 색상별로 선택한 기준의 비율을 그립니다. 가운데 선은 수치 미제공을 의미합니다.

메뉴바가 가려져도 **⌥ U**로 포인터가 있는 화면 오른쪽 위에서 요약을 열고 닫을 수 있습니다. 키보드 입력이나 다른 앱과 겹치면 같은 설정 화면에서 **⌃ ⌥ U**로 바꾸거나 끄세요.

- **모든 구간 보기** — 메뉴바에 마우스를 올리면 표시 대상 계정의 구간별 잔여율과 초기화 예정 시각이 나옵니다. `▸`는 현재 메뉴바에 표시하는 구간입니다.
- **구간 빠른 전환** — 메뉴바를 클릭한 뒤 계정 아래의 구간 이름을 누르세요. 기본값은 자동이며, 잔여가 가장 적은 구간을 따라가거나 원하는 구간을 고정할 수 있습니다. 알림 구간은 그대로 유지됩니다.
- **초기화 예정 시각** — 남은 시간 위에 마우스를 올리면 Mac의 현지 날짜와 시각을 확인할 수 있습니다.
- **한 계정만 보기** — 설정 → 메뉴바 표시에서 ‘선택한 계정만’을 고르고 계정 탭에서 표시할 계정을 선택하세요. 재시작 후 선택한 계정의 조회가 늦거나 실패해도 다른 계정으로 바뀌지 않습니다.
- **여러 계정 보기** — 공간이 좁으면 이름부터 생략합니다. `+2`는 두 계정이 더 있다는 뜻입니다. 옆에 경고가 표시되면 메뉴바를 클릭해 확인하세요. 노치 옆에서 숫자까지 들어갈 공간이 없으면 아이콘 하나로 줄어듭니다. 자주 보는 계정은 계정 탭에서 위로 옮길 수 있습니다.
- **이름 숨기기** — 설정 → 메뉴바 표시에서 ‘계정 이름 표시’를 끄면 툴팁과 음성 안내에서도 이름과 이메일을 숨깁니다. 자동 축약만으로는 숨겨지지 않습니다. 클릭 메뉴와 설정에는 계정 정보가 계속 표시됩니다.

Codex 기본 이름은 이메일입니다. 별명을 정하면 메뉴바 안내에는 별명만 표시하며 설정의 계정 탭에서 이메일을 확인할 수 있습니다. 정보·종료·계정 관리 바로가기는 클릭 메뉴의 **더 보기(···)**에 있습니다.

추가 프로필의 로그인 계정이 바뀌었다면 **계정 추가·관리 → 이 기기에서 발견한 Codex 계정 → 연결 변경**을 선택하세요. 확인 후 해당 폴더의 연결만 교체하고 로그인 파일은 유지합니다.

### 알림

**설정 → 계정 → 계정 알림**에서 계정별로 알림을 끄고 켭니다. 끄면 일시적으로 사라졌다가 돌아온 구간도 알리지 않습니다.
다시 켜면 기존 `모든 구간` 또는 `직접 선택` 설정을 유지합니다. 일반 설정에서 켠 알림 종류만 받을 수 있습니다.
이 선택은 부족·초기화 알림에 공통 적용하며 메뉴바 표시 구간과 독립적입니다.
같은 계정에서 한 번에 여러 구간이 알림 조건을 충족하면 알림 한 건으로 묶습니다. 잔여율이 낮은 두 구간을 먼저 보여주고 나머지는 개수로 표시합니다.
초기화 알림은 이전/현재 정상 조회를 비교합니다. 첫 조회, 초기화 시각 미제공, 회복을 확인할 수 없는 경우에는 보내지 않습니다.
앱이 종료되어 있으면 한도를 감시하지 않습니다. 자세한 기준은 [알림 안내](docs/notifications.md)를 참고하세요.

## 빌드와 실행

빌드에는 Swift 6을 제공하는 macOS 개발 도구가 필요합니다. 실제 연결에는 해당 서비스의 공식 CLI가 필요합니다. 외부 Swift 패키지·CodexBar·백엔드·DB·Docker 의존성은 없습니다.
Xcode 프로젝트 대신 Command Line Tools로 앱 번들을 빌드합니다.

```sh
git clone https://github.com/hyun-seung/usage-buddy.git
cd usage-buddy
sh scripts/build-app.sh
```

생성된 `.build/UsageBuddy.app`을 Finder에서 실행합니다. 계속 사용할 앱은 응용 프로그램 폴더에 복사한 뒤 그 위치에서 실행하고 자동 실행 옵션을 설정하세요.
빌드 스크립트는 설치본을 자동으로 덮어쓰거나 자동 실행을 등록하지 않습니다.
개발 빌드는 로컬 서명을 사용합니다. 공개용 Developer ID 서명과 Apple 공증은 아직 완료하지 않았습니다.
앱 버전은 `VERSION`, 빌드 번호는 `BUILD_NUMBER`에서 관리합니다. 정보 화면과 Codex 클라이언트 식별 버전은 빌드된 번들의 값을 사용합니다.
기능 묶음을 배포할 때 버전/빌드 번호를 명시적으로 올리고 [변경 내역](CHANGELOG.md)을 함께 갱신합니다.

일반 실행은 기존 CLI 프로필의 실제 계정을 조회합니다. 인증 없는 샘플 화면은 다음과 같이 실행합니다.

```sh
.build/UsageBuddy.app/Contents/MacOS/UsageBuddy --preview
.build/UsageBuddy.app/Contents/MacOS/UsageBuddy --preview --settings-tab display
.build/UsageBuddy.app/Contents/MacOS/UsageBuddy --preview --preview-diagnostics
```

### 설치 파일 만들기

```sh
sh scripts/package-dmg.sh --local
```

Apple Silicon과 Intel 실행 파일을 함께 담은 **로컬 검증용 DMG**와 SHA-256 체크섬을 `.build/dist/`에 생성합니다. 앱과 보조 실행 파일은 macOS 14 이상을 대상으로 빌드합니다. 사용하려는 서비스의 공식 CLI는 별도로 설치해야 합니다.

`-local.dmg`는 공증을 받지 않아 다른 Mac에서 실행이 차단될 수 있습니다. [설치·수동 업데이트·공증 절차](docs/distribution.md)를 참고하세요.

## 테스트와 현재 검증 범위

```sh
sh scripts/test.sh
# GUI 세션이 필요한 샘플 메뉴바 검사
.build/UsageBuddy.app/Contents/MacOS/UsageBuddy --smoke
```

합성 CLI를 사용하는 기본 테스트는 실계정이나 네트워크에 접근하지 않으며, 임시 설정과 fake 알림/로그인 항목 서비스를 사용합니다.
모델·저장, RPC 오류·취소·동시성, [인증 만료와 계정 교체](docs/technical-validation.md#인증-만료와-계정-교체), 알림·초기화, 연결 진단과 자동 실행 제어를 검사합니다.
기본 검사에는 화면 꺼짐과 시스템 절전의 구분, 복귀 시 갱신, 종료 중 복귀 알림 무시를 확인하는 모의 알림 검사도 포함됩니다.
실계정 검사용 `Tests/LiveCheck.swift`와 `Tests/MultiLiveCheck.swift`는 기본 테스트에 포함하지 않습니다.

시간이 걸리는 [절전 복귀·연속 갱신 검사](docs/technical-validation.md#절전-복귀와-연속-갱신)는 별도로 실행합니다. 가상 계정 3개를 사용하며 Mac을 잠자기 상태로 전환하지 않습니다.

```sh
sh scripts/test-refresh-stability.sh --cycles 200
sh scripts/test-refresh-stability.sh --recovery
sh scripts/test-refresh-stability.sh --minutes 60
```

- 확인: macOS 27.2.1 arm64 / Swift 6.4.2·CLT에서 빌드, 실제 서로 다른 Codex 2계정 조회, 샘플 UI·GUI smoke.
- 안정성 검사에서 가상 계정 3개의 중단·복귀 200회, 응답 시간 초과 후 자동 복구와 1시간 예약 갱신을 확인했습니다. 설치본의 CPU·메모리도 1시간 관찰했습니다.
- 실제 Mac 절전 후 설치본이 조회를 재개했습니다. 복귀 직후의 알림 수신과 계정별 정상 응답은 추가 검증이 필요합니다.
- 가상 계정의 부족·초기화 테스트 알림 한 건을 실제 macOS에 전송해 알림 센터 도착과 중복 억제를 확인했습니다.
- Claude Code는 가상 상태줄 입력과 설치본의 첫 응답 대기 표시를 확인했습니다. 실제 구독 한도 수신은 미검증입니다.
- 미완료: 새 브라우저 로그인 실환경 왕복, 장시간 native 인증 갱신 충돌, 노치/모니터별 UI, 실제 초기화 후 OS 배너 전달, CLI 포함 여러 날의 자원 사용량 관측.
- 실제 macOS 14 및 Intel Mac에서의 동작은 추가 검증이 필요합니다. 메뉴바 자동 숨김·전체 화면 표시는 macOS 설정을 따릅니다.
- 독립 HUD·추가 서비스·사용량 히스토리는 후속 범위입니다.

세부 결과와 제한은 [기술 검증 기록](docs/technical-validation.md)에 구분합니다.

## 데이터와 인증

새 로그인은 공식 CLI가 UsageBuddy 전용 프로필에서 처리합니다. 기존 프로필의 계정을 전환하거나 인증 파일을 복사하지 않습니다.
연결 해제는 UsageBuddy 목록에서만 제거하며 로그인 정보는 유지됩니다. 폴더 직접 선택은 **고급: 기존 프로필 폴더로 연결**에 있습니다.

설정·계정별 상태를 로컬에서 관리합니다. 사용량 조회에는 Codex CLI의 서비스 네트워크 접근이 필요하며 별도 UsageBuddy 서버는 없습니다.
토큰·원시 응답을 앱 로그에 남기거나 앱 설정으로 복사하지 않습니다. 새 Codex 로그인 정보는 공식 CLI가 앱 전용의 비공개 프로필 폴더에 file 인증으로 저장하며, native CLI 자체의 로그 생성은 별도입니다. Codex 이메일은 계정 식별 UI에 표시하며 시스템 알림에는 넣지 않습니다.
Claude Code는 사용률·초기화 시각·수신 시각·세션 식별자의 해시만 최근 한도 파일에 저장합니다.
앱이 저장하는 별명·계정별 표시 설정, 프로필 참조, 알림 중복 기록의 범위는 [구조](docs/architecture.md)와 [인증 경계](docs/providers.md)를 참고하세요.
native CLI의 자동 토큰 갱신까지 금지하는 것은 아니며 다른 도구와의 장시간 갱신 충돌은 미검증입니다.

## 문서

| 사용자 안내 | 설계·검증 |
| --- | --- |
| [설치와 업데이트](docs/distribution.md) | [배포 전 검사](docs/distribution.md#정식-서명-배포-전-확인) |
| [메뉴바와 설정](docs/menubar-ui.md) | [요구사항](docs/requirements.md) |
| [복수 계정·이메일·별명](docs/multi-account.md) | [아키텍처](docs/architecture.md) |
| [부족·초기화 알림](docs/notifications.md) | [Codex·Claude 연결과 인증](docs/providers.md) |
| [연결 상태 진단](docs/connection-diagnostics.md) | [기술 검증 기록](docs/technical-validation.md) |
| [로그인 시 자동 실행](docs/launch-at-login.md) | [로드맵](docs/roadmap.md) |
| [다음 개선 후보](docs/improvement-review.md) | [초기 Phase 0 계획](docs/phase0-validation-plan.md) |

초기 조사·실험은 [단일 계정 연결 기록](docs/live-codex.md), [오버레이 실험](experiments/overlay-probe/README.md)에 보존합니다.

## 기여 및 보안 제보

[버그 신고 및 기능 제안](https://github.com/hyun-seung/usage-buddy/issues/new/choose) · [기여 안내](CONTRIBUTING.md) · [비공개 보안 제보](SECURITY.md)

공개 자료에는 미리보기 모드의 예시 계정을 사용하세요. 실제 이메일, 사용량, 인증 파일과 CLI 원문은 올리지 마세요.

## 라이선스

UsageBuddy는 [MIT 라이선스](LICENSE)로 공개합니다. CodexBar의 라이브러리·CLI·소스를 가져오지 않고 직접 구현합니다.
