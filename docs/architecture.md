# 아키텍처 초안

상태: **설계 제안**. Phase 0 실제 검증 후 확정합니다. 현재 앱 코드와 최종 모듈 구조는 없습니다.

## 기술 방향

Swift + SwiftUI로 화면을, AppKit으로 비활성 패널과 메뉴바를 구현합니다.
Swift Concurrency와 Foundation Process로 공식 Codex CLI의 stdio 프로토콜을 직접 다룹니다.
CodexBar, Paseo, Node.js, 외부 Swift 패키지를 필수 의존성으로 추가하지 않습니다.

초기에는 Xcode 앱 타깃과 테스트 타깃을 중심으로 구성하고, 제품 규모를 넘는 패키지 분리는 하지 않습니다.
역사 데이터 저장은 필요가 생길 때 SQLite/SwiftData를 비교합니다. MVP에는 넣지 않습니다.

## 책임 경계

```text
UsageBuddy/
  App/                  앱 생명주기, 메뉴바, 조립
  Domain/               Account, UsageSnapshot, UsageLimit, UsageStatus
  Application/          UsageStore, RefreshCoordinator, AccountManager
  Infrastructure/
    Codex/              CLI 탐색, stdio RPC, 응답 변환
    Persistence/        UserDefaults, credential reference
  Presentation/
    Overlay/            NSPanel 관리, Ring/Bar, 레이아웃
    Settings/           Accounts, Appearance, Overlay, General
Tests/
  Domain/
  Codex/
  Refresh/
```

위 경로는 예정 구조이며 아직 생성하거나 구현하지 않았습니다.
Provider 경계는 유지하되 Codex 하나를 위해 플러그인 로더·서비스 레지스트리·별도 서버를 만들지 않습니다.

## 데이터 계약

- Account: 로컬 ID, Provider ID, 별칭, credential/profile reference, 표시 여부·순서·색상.
- UsageLimit: bucket ID + window ID, 사용률, 구간 길이, 초기화 시각. 원본 값과 UI용 유효 범위를 구분.
- UsageSnapshot: account ID, 검증된 identity binding, 취득 시각, limit 목록, 선택적 플랜.
- AccountUsageState: 마지막 정상 snapshot, 현재 조회 상태, 마지막 시도 시각, 다음 조회 가능 시각.

현재 요청의 account ID·profile generation·identity를 결과에 묶습니다. 제거·재로그인·프로필 변경 후 도착한 예전 결과는 버립니다.
email/별칭/경로 문자열 하나만으로 계정 동일성을 단정하지 않습니다. 안정적인 identity를 얻는 방법은 검증 과제입니다.

## 갱신 및 프로세스

계정당 1개, 전체 최대 2개 동시 조회를 초기 제안으로 둡니다. 60초 cadence와 독립 backoff를 사용합니다.
수동 조회도 중복 요청과 rate limit 보호를 거칩니다. 수집기는 프로세스 종료를 확인한 뒤 슬롯을 반환합니다.
stdout 메시지는 ID로 요청과 대응시키고 알림·불완전 줄·프로토콜 오류·출력 한도를 처리합니다.
추가 모델 요청·대화 생성·프롬프트 전송·reset credit 사용은 조회 경로에서 하지 않습니다.

실패한 계정은 마지막 정상값과 실패 상태를 함께 표시합니다.
인증 identity가 불분명해지면 캐시를 격리합니다. 초기화 시각 도달은 재조회 신호일 뿐 사용률 변경 근거가 아닙니다.

## 오버레이

비활성 NSPanel, floating level, Spaces/full-screen collection behavior, hidesOnDeactivate=false를 검증 후보로 둡니다.
macOS의 canJoinAllApplications도 비교하며 서로 배타적인 collection behavior를 동시에 지정하지 않습니다.
show는 앱 활성화와 분리합니다. 클릭 통과에서 복귀할 수 있는 메뉴바 경로를 먼저 만듭니다.

좌표는 화면 식별자·상대 위치로 저장하고 복원 시 visibleFrame으로 보정하는 방안을 검증합니다.
모니터 분리와 해상도 변경을 제품화하기 전에는 외부 모니터 지원 완료로 표시하지 않습니다.
[Apple collection behavior 문서](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct)

## 인증 소유권

UsageBuddy 소유 계정은 독립된 Codex 프로필에서 공식 CLI가 로그인·토큰 갱신을 소유하도록 검토합니다.
새 비밀을 앱이 저장할 필요가 있으면 Keychain을 사용합니다. 기존 도구의 평문 파일을 새로운 앱 설정으로 복제하지 않습니다.

외부 프로필 등록은 계정 전환 기능과 분리합니다. 읽기 요청이라도 native CLI가 자격 증명을 갱신할 수 있으므로
다른 앱과의 refresh 충돌·Keychain 분리·동일 identity 검증을 선행합니다. 앱 자체 refresh-token 로직은 만들지 않습니다.

## 초기 결정 기록

| 결정 | 상태 | 이유 |
| --- | --- | --- |
| Codex 전용으로 시작 | 사용자 확정 | 실제 사용 범위에 집중 |
| CodexBar 없이 직접 구현 | 사용자 확정 | 외부 구현 의존성 최소화 |
| 서버·Docker 없음 | 요구사항 확정 | 로컬 HUD에 불필요 |
| 공식 Codex app-server stdio | 우선 검증 후보 | 구조화된 한도 조회 인터페이스 존재 |
| 독립 프로필 + native 인증 관리 | 검증 후보 | 계정 격리와 갱신 소유권 |
| 최소 OS·배포·성능 목표 | 미결 | 실행 검증과 실측 필요 |
