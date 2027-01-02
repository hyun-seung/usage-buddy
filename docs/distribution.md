# UsageBuddy 설치 파일과 업데이트

0.8.0(빌드 13)부터 Apple Silicon과 Intel용 실행 파일을 한 DMG에 담습니다. 빌드 대상은 macOS 14 이상입니다. macOS 14 기기와 실제 Intel Mac에서의 호환성은 아직 확인하지 않았습니다.

**[0.8.0 사전 릴리스](https://github.com/hyun-seung/usage-buddy/releases/tag/v0.8.0)는 로컬 서명 빌드입니다.** `-local.dmg`는 임시 서명(ad hoc)을 사용하며 다른 Mac에서 실행이 차단될 수 있습니다. 함께 제공하는 소스 ZIP으로 직접 빌드할 수 있습니다. 이번 릴리스에는 Developer ID 서명과 Apple 공증을 적용하지 않았습니다. [다운로드와 설치](../README.md#다운로드와-설치)를 참고하세요.

태그 `v0.8.0`, DMG와 소스 ZIP은 검증된 앱 소스 커밋 `5c016ec2fea705132097a9dcda1ee2f10ebe66e8` 기준입니다. 이후 `main`의 설치 안내 변경은 해당 파일에 소급 포함되지 않습니다.

## 설치와 수동 업데이트

1. 업데이트할 때는 메뉴바의 **더 보기 → UsageBuddy 종료**로 기존 앱을 종료합니다.
2. DMG를 열고 UsageBuddy를 같은 창의 **Applications**로 드래그합니다. 기존 앱이 있으면 같은 위치에서 교체합니다.
3. 디스크 이미지를 추출한 뒤 **응용 프로그램 → UsageBuddy**를 실행합니다. 메뉴바 앱이므로 Dock에 창이 열리지 않아도 정상입니다.
4. **더 보기 → UsageBuddy 정보**에서 버전을 확인합니다. **설정 → 일반**에서 자동 실행과 알림 상태를 확인하고, 각 계정의 한도가 정상적으로 갱신되는지 확인합니다.

앱은 업데이트를 자동으로 내려받지 않습니다. 패키지에는 Codex와 Claude Code CLI가 들어 있지 않습니다. 서비스별 [연결 안내](../README.md#사용하기)를 참고하세요. Claude Code 상태줄은 앱 경로를 사용하므로 다른 위치로 옮기거나 삭제하기 전에 연결을 해제합니다.

문제가 생기면 앱을 종료하고 이전에 검증한 앱을 원래 위치로 되돌립니다. 설정 형식이 바뀌는 버전은 [변경 내역](../CHANGELOG.md)에서 호환성을 확인하세요. 인증 파일이나 기존 CLI 설정을 직접 삭제할 필요는 없습니다.

## macOS 28 호환성 알림

[Apple의 Rosetta 지원 변경 안내](https://developer.apple.com/news/?id=w5ngl9k2)에 따르면 Apple Silicon에서 Intel용 코드를 Rosetta로 실행하면 업데이트 알림이 표시될 수 있습니다. UsageBuddy 0.8.0의 범용 DMG는 앱과 상태줄 보조 프로그램에 각각 arm64와 x86_64 코드를 포함합니다.

Apple Silicon에서는 응용 프로그램 폴더에서 일반 실행하세요. **활성 상태 보기 → CPU → 종류**에서 UsageBuddy가 Apple로 표시되는지 확인할 수 있습니다. 호환성 검사에서 Intel 실행을 강제하면 평소에 Apple Silicon 코드로 실행되는 앱에도 알림이 나타날 수 있습니다. 기본 검증은 각 아키텍처의 바이너리와 서명을 정적으로 확인하고 현재 Mac의 기본 실행 방식으로 화면을 검사합니다. macOS 28에서의 실제 실행은 아직 확인하지 않았습니다.

## 로컬 패키지 만들기

저장소 루트에서 Swift 6 및 macOS 개발 도구로 실행합니다.

```sh
sh scripts/test.sh
sh scripts/package-dmg.sh --local
```

패키징은 임시 폴더에서 앱과 상태줄 보조 프로그램을 각각 arm64와 x86_64로 최적화 빌드합니다. 두 아키텍처를 합친 뒤 보조 프로그램과 앱 순서로 서명합니다. 기존 응용 프로그램과 개발용 `.build/UsageBuddy.app`은 그대로 둡니다.

결과는 `.build/dist/UsageBuddy-0.8.0-13-universal-local.dmg`와 같은 이름에 `.sha256`을 붙인 파일입니다. 버전과 빌드 번호는 `VERSION`, `BUILD_NUMBER`를 따릅니다. 같은 버전을 다시 만들면 해당 로컬 산출물을 교체합니다. 두 파일을 같은 폴더에 놓고 아래처럼 검사할 수 있습니다.

```sh
cd .build/dist
shasum -a 256 -c UsageBuddy-0.8.0-13-universal-local.dmg.sha256
```

체크섬은 파일의 변경 여부를 확인합니다. 배포자 신원은 Developer ID 서명으로 확인합니다.

### 패키지 검사

- `sh scripts/verify-app.sh .build/UsageBuddy.app`은 일반 개발 빌드의 앱 ID, 버전, 빌드 번호, 아이콘, 라이선스, 두 실행 파일의 서명·Hardened Runtime·최소 OS를 확인합니다.
- 패키지 생성 시에는 `--universal`로 두 아키텍처를 모두 확인합니다. DMG 무결성을 검사한 뒤 읽기 전용으로 마운트해 앱 원본과 파일을 대조하고 `Applications`가 `/Applications`로 연결되는지 확인합니다.
- 기본 빌드와 CI는 인증서나 Apple 계정을 사용하지 않습니다. GitHub Release를 만들거나 업로드하지 않습니다.

### 아이콘 다시 만들기

앱 아이콘과 잔량 캐릭터는 [같은 그리기 코드](../Sources/UsageBuddy/BuddyIcon.swift)를 사용합니다. [변환 도구](../scripts/render-icon.swift)가 크기별 PNG를 만듭니다. 일반 빌드는 저장소에 포함된 `Resources/AppIcon.icns`를 사용합니다. 아이콘을 변경할 때만 아래 명령으로 다시 생성합니다.

```sh
mkdir -p .build/UsageBuddy.iconset .build/module-cache
xcrun swiftc -swift-version 6 -module-cache-path .build/module-cache Sources/UsageBuddy/BuddyIcon.swift scripts/render-icon.swift -o .build/render-icon
.build/render-icon .build/UsageBuddy.iconset
iconutil -c icns .build/UsageBuddy.iconset -o Resources/AppIcon.icns
cp .build/UsageBuddy.iconset/icon_128x128.png docs/assets/app-icon.png
```

## 공개용 서명과 공증

이 경로는 [Apple의 공증 요건](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)과 [사용자 지정 공증 절차](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)를 따릅니다. 로컬 검사 경로와 달리 **Apple 서버에 DMG를 제출**합니다. 이번 준비 단계에서는 실행하지 않았습니다.

- 유효한 **Developer ID Application** 인증서와 해당 개인 키가 빌드 Mac의 키체인에 있어야 합니다.
- `xcrun notarytool store-credentials`로 준비한 키체인 프로필 이름을 사용합니다. 비밀번호·개인 키·API 키를 저장소나 명령 인자에 넣지 않습니다.
- 서명 식별자 전체를 `DEVELOPER_ID_APPLICATION`, 키체인 프로필 이름을 `NOTARY_PROFILE` 환경 변수로 제공한 뒤 제출 시점에만 `sh scripts/package-dmg.sh --notarize`를 실행합니다.
- 스크립트는 타임스탬프를 포함해 보조 프로그램, 앱, DMG를 서명합니다. Apple이 수락하면 DMG에 티켓을 첨부하고 검증합니다. Gatekeeper 평가와 패키지 검사를 마친 뒤 최종 파일의 체크섬을 생성합니다. 인증서가 없거나 검증이 실패하면 로컬 서명으로 대체하지 않습니다.

## 정식 서명 배포 전 확인

- [ ] 배포할 커밋의 테스트와 CI가 모두 통과하고 앱 버전·변경 내역이 일치한다.
- [ ] Developer ID 서명과 공증을 마친 파일에서 `xcrun stapler validate`와 Gatekeeper 평가가 통과한다.
- [ ] 다른 Mac에서 브라우저를 통해 내려받은 DMG로 최초 설치와 기존 버전 교체를 확인한다. macOS 14와 실제 Intel 환경에서의 결과를 기록한다.
- [ ] 계정별 표시 설정, 한도 조회, 로그인 시 자동 실행, 알림 상태와 CLI 경로를 확인한다. 이전 버전으로 복원할 수 있는지 점검한다.
- [ ] 공개할 DMG와 체크섬이 같은 빌드에서 나왔으며 파일명에 `-local`이 없다. Claude Code 실계정 검증 등 남은 제약을 릴리스 노트에 명시한다.

## 0.8.0 로컬 검사 결과

2027-01-02에 macOS 27.3.1 Apple Silicon과 Swift 6.4.4에서 검사했습니다. macOS 13 대상 Intel 링크에서 호환 라이브러리의 아키텍처 경고가 발생해 빌드 대상을 14로 조정하고 링커 경고도 오류로 처리했습니다.

- 기본 테스트, 개발용 앱 및 범용 앱 검사를 통과했습니다. 단일 아키텍처 앱을 범용으로 검사하면 실패합니다. 서명 설정 없이 공증 경로를 선택하면 제출 전에 중단됩니다.
- 초기 검사에서 로컬 DMG에 앱과 응용 프로그램 폴더 링크만 들어 있는지 확인했습니다. 임시 폴더로 복사한 앱에서 Apple Silicon과 Rosetta의 x86_64 모드로 각각 `--smoke`를 통과했습니다. 보조 실행 파일도 양쪽에서 빈 입력으로 정상 종료했습니다.
- 실제 Intel 하드웨어, macOS 14, 다운로드한 앱의 첫 실행, 정식 서명·공증, 자동 업데이트는 이번 검증 범위에 포함하지 않았습니다.
- 최종 로컬 DMG의 체크섬을 대조하고 앱을 복사해 기본 실행 방식으로 화면 검사를 통과했습니다. 기존 0.7.1을 백업한 뒤 응용 프로그램 폴더에 0.8.0을 설치했습니다. 실행 프로세스는 arm64 하나였고 두 Codex 계정의 조회 완료, 요약 단축키 등록, 로그인 시 자동 실행 활성 상태를 확인했습니다. 기존 계정·표시·알림 설정은 업데이트 전후 동일했습니다. 실제 재부팅은 하지 않았습니다.
