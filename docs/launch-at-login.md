# 로그인 시 자동 실행

설정의 **로그인 시 자동 실행** 스위치로 macOS 로그인 항목을 등록·해제합니다.
앱 시작이나 설정 창 열기만으로 자동 등록하지 않습니다. 처음에는 macOS의 실제 등록 상태를 읽어 표시합니다.
부팅 직후 로그인 전 실행이 아니라 **사용자 로그인 후 실행**입니다.

## 구현

- `SMAppService.mainApp`을 사용합니다. LaunchAgent 파일·셸 시작 파일·다른 앱의 로그인 항목은 수정하지 않습니다.
- enabled, notRegistered, requiresApproval, notFound를 구분합니다. 등록 상태를 UserDefaults의 자체 true/false로 대신하지 않습니다.
- 등록/해제 후에는 OS 상태를 다시 읽으며, 실패하면 스위치도 실제 상태로 돌아갑니다. 원시 OS 오류·경로는 로그에 남기지 않습니다.
- 허용 대기 상태에는 안내와 **시스템 로그인 항목 열기** 버튼을 제공합니다. 시스템 설정은 사용자 버튼 동작에서만 엽니다.
- 설정 창 표시·앱 활성화 시 외부에서 바꾼 OS 상태를 다시 읽습니다.
- macOS 13 미만과 개발용 preview/smoke에서는 변경할 수 없습니다. 이 기능 추가로 앱 전체 최소 지원 OS를 검증한 것은 아닙니다.
- 앱 번들 위치·서명이 유효해야 등록할 수 있습니다. 현재 개발용 `.build/UsageBuddy.app`을 이동/삭제하거나 서명이 바뀌면 등록을 다시 확인해야 합니다.
  앱 설치·서명 인증서·공증 설정은 이번 작업에서 변경하지 않았습니다.

## 검증과 한계

- 테스트용 서비스로 17개 검사: 켜기/끄기, 반복 요청, 허용 대기, 취소, 등록/해제 실패, 재시도, 외부 상태 변경, 서비스 없음, preview 보호.
- 기존 92개 모델 검사와 합성 수집·갱신 검사도 실행합니다.
- 앱 GUI smoke는 로그인 항목 상태만 읽고, preview/smoke에서 시스템 등록을 변경할 수 없는지 확인합니다.
- 실제 OS 등록·해제와 재로그인/재부팅 자동 실행은 아직 실행하지 않았습니다. 자동 실행은 임의로 켜지 않았습니다.
- 같은 AI의 구현·자체 검사이며 독립 검토는 수행하지 않았습니다.

## 실제 등록 확인 — 2026-12-03

사용자의 명시 요청으로 실제 자동 실행을 켰습니다. 현재 빌드된 앱 번들의
`SMAppService.mainApp.register()` 호출 후 `enabled`를 확인했고, 별도 새 프로세스의
읽기 전용 조회에서도 `enabled`가 유지됐습니다. 추가 시스템 허용 대기 상태는 아니었습니다.
앱을 다시 일반 배경 실행했습니다. 로그아웃·재부팅은 하지 않았으므로 실제 다음 로그인에서의 실행까지 확인한 것은 아닙니다.

같은 앱 번들의 `--enable-login-launch`는 명시적 1회 등록용이며 `--login-launch-status`는 읽기 전용입니다.
둘 다 계정 조회와 UI를 시작하지 않고 정제된 상태를 출력한 후 종료합니다.
이 인자가 없는 일반 실행은 계속 자동 등록하지 않습니다. smoke/preview와의 조합도 거부합니다.
현재 등록은 개발용 `.build/UsageBuddy.app` 위치를 사용합니다. 앱을 이동·삭제할 때 등록 상태를 다시 확인해야 합니다.

## 응용 프로그램 폴더 설치·재등록 — 2026-12-04

사용자 요청으로 `/Applications/UsageBuddy.app`에 설치했습니다. 기존 대상 앱이 없는 것을 확인한 뒤 복사했으며,
설치본의 전체 파일 해시 일치와 `codesign --verify --deep --strict`를 확인했습니다.

개발 경로의 등록은 `--disable-login-launch`로 해제해 `not-registered`를 확인했습니다.
그 뒤 설치본의 `--enable-login-launch`로 등록했고, 설치본을 실행한 별도 프로세스에서도 `enabled`를 재확인했습니다.
macOS background task 등록 자료에서도 UsageBuddy의 URL이 `/Applications/UsageBuddy.app`, disposition이 `enabled, allowed, notified`임을 확인했습니다.
일반 실행 프로세스의 실제 실행 파일도 `/Applications/UsageBuddy.app/Contents/MacOS/UsageBuddy`임을 확인했습니다.
앱 설정·프로필·인증은 보존하며, 로그아웃·재부팅은 하지 않았습니다.

이제 자동 실행 대상으로 사용하는 앱은 `/Applications` 설치본입니다. 개발 빌드는 `.build`에 별도로 남습니다.
향후 `scripts/build-app.sh`만 실행하면 개발본만 바뀌므로 설치본 업데이트와 자동 실행 등록 상태 확인은 별도로 수행해야 합니다.
`--disable-login-launch`도 명시적으로 호출한 경우에만 등록을 해제하며, 일반 실행은 기존 선택을 유지합니다.

근거: [Apple SMAppService.mainApp](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp),
[register](https://developer.apple.com/documentation/servicemanagement/smappservice/register()).
