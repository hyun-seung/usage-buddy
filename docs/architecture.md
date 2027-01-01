# 아키텍처

상태: 메뉴바·복수 Codex 프로필 조회·설정·알림·연결 진단을 구현했습니다.
기존 file 인증 범위에서 실제 2계정 조회를 확인했으며 독립 신규 로그인·장시간 인증 갱신 충돌은 미검증입니다.

## 기술 방향

1차 제품은 메뉴바 상주형입니다. Swift + SwiftUI와 AppKit으로 메뉴바 요약·상세 메뉴를 구현합니다.
초기 UI는 NSStatusItem + NSPopover + SwiftUI NSHostingController로 구현했습니다.
비활성 NSPanel HUD는 후속 선택 기능으로 보류합니다.
Swift Concurrency와 Foundation Process로 공식 Codex CLI의 stdio 프로토콜을 직접 다룹니다.
CodexBar, Paseo, Node.js, 외부 Swift 패키지를 필수 의존성으로 추가하지 않습니다.

현재 CLT 환경에서 직접 빌드하는 앱 번들 스크립트와 모델 검사 실행기를 제공합니다. Xcode 타깃은 아직 없으며 제품 규모를 넘는 패키지 분리는 하지 않습니다.
역사 데이터 저장은 필요가 생길 때 SQLite/SwiftData를 비교합니다. MVP에는 넣지 않습니다.

## 책임 경계

| 파일 | 책임 |
| --- | --- |
| `Sources/UsageBuddy/main.swift` | 앱 조립·NSStatusItem·팝오버·설정/진단 창·절전/복귀·종료 |
| `Model.swift` | 상태·설정 저장·계정별 대기열·갱신/backoff·표시 모델·연결 진단 |
| `Profiles.swift` | 기존/앱 소유 프로필 탐색·참조와 연결별 runtime |
| `AccountLogin.swift` | 사용자가 시작하는 독립 CLI 브라우저 로그인·취소·새 프로필 관리 |
| `CodexClient.swift` | 제한된 CLI 프로세스·JSONL RPC·응답 변환·identity binding |
| `MenuView.swift` / `AccountManagerView.swift` | 간단 요약·설정 탭·계정 관리 |
| `ConnectionDiagnosticsView.swift` | 연결별 상태·실패 안내·다시 확인 |
| `UsageNotifications.swift` | 권한·부족/초기화 판정·중복 기록·OS 로컬 알림 |
| `LoginLaunch.swift` | SMAppService와 로그인 시 자동 실행 상태 |
| `AccountAppearance.swift` | 계정별 아이콘·색상 렌더링 |
| `MenuBarTitle.swift` | 화면별 너비 계산, 제목 실측, 원형 게이지, 계정 축약과 경고 표시 |
| `BuddyIcon.swift` | 앱 아이콘과 오리·토끼·곰의 비율별 수면 그리기 |
| `SummaryShortcut.swift` | 선택한 요약 단축키의 등록·변경·해제와 등록 실패 안내 |
| `ClaudeBridge.swift` / `Sources/ClaudeStatus/main.swift` | Claude Code 상태줄 등록과 해제, 입력 검증, 최근 한도 파일 기록·읽기 |
| `Tests/` | 모델·합성 RPC·fake OS 서비스 검사, 별도 실계정 검사 진입점 |

Codex는 앱이 CLI를 실행해 계정별로 조회합니다. [Claude Code](providers.md#claude-code-상태줄-연동)는 상태줄이 호출한 별도 실행 파일이 최근 한도를 기록합니다. 앱은 약 5초마다 로컬 파일을 확인합니다. 두 경로는 표시 모델과 알림 정책을 공유하며 Claude는 Codex 조회 대기열에 들어가지 않습니다.

## Codex 데이터 계약

- Account: 로컬 ID, Provider ID, 별칭, credential/profile reference, 표시 여부·순서·색상.
- UsageLimit: bucket ID + window ID, 사용률, 구간 길이, 초기화 시각. 원본 값과 UI용 유효 범위를 구분.
- UsageSnapshot: account ID, 검증된 identity binding, 취득 시각, limit 목록, 선택적 플랜.
- AccountUsageState: 마지막 정상 snapshot, 현재 조회 상태, 마지막 시도 시각, 다음 조회 가능 시각.

현재 요청의 account ID·profile generation·identity를 결과에 묶습니다. 제거·재로그인·프로필 변경 후 도착한 예전 결과는 버립니다.
email/별칭/경로 문자열 하나만으로 계정 동일성을 단정하지 않습니다. 현재 file 인증의 workspace+subject를 해시한 불투명 ID를 사용하고 요청 전후 binding과 CLI 응답을 대조합니다.

## Codex 갱신 및 프로세스

계정당 1개, 전체 최대 2개 동시 조회를 허용합니다. 60초 cadence와 독립 backoff를 사용합니다.
수동 조회도 중복 요청과 rate limit 보호를 거칩니다. 수집기는 프로세스 종료를 확인한 뒤 슬롯을 반환합니다.
stdout 메시지는 ID로 요청과 대응시키고 알림·불완전 줄·프로토콜 오류·출력 한도를 처리합니다.
추가 모델 요청·대화 생성·프롬프트 전송·reset credit 사용은 조회 경로에서 하지 않습니다.

실패한 계정은 마지막 정상값과 실패 상태를 함께 표시합니다.
인증 identity가 불분명해지면 캐시를 격리합니다. 초기화 시각 도달은 재조회 신호일 뿐 사용률 변경 근거가 아닙니다.

## 메뉴바 우선 경계

메뉴가 닫혀 있어도 조회 상태는 Application 계층이 소유합니다. 메뉴를 여는 동작이 중복 조회를 만들지 않습니다.
전체 구간·이메일·편집 조작은 설정의 계정 탭에 모읍니다. 클릭 메뉴는 선택 구간만 요약합니다. bucket/slot과 기간을 묶어 계정별 요약 구간을 저장하며 소실 시 —를 표시합니다.
NSStatusItem 하나를 재사용합니다. [표시 방식과 가용 폭](menubar-ui.md#자동-축약)에 따라 이름, 숫자, 게이지 또는 요약 아이콘을 표시합니다.
전역 단축키로 열 때는 포인터가 있는 화면에 임시 기준점을 두어 메뉴바 버튼이 가려져도 같은 요약을 엽니다.
계정 추가·제거와 전체/선택 모드 변경은 그 항목의 내용을 갱신하고, 클릭하면 공통 상세 팝오버를 엽니다.
시스템의 메뉴바 자동 숨김을 임의로 바꾸지 않으며, 전체 화면의 무조건 상시 표시를 약속하지 않습니다.

## 오버레이 — 후속 선택 기능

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
| 메뉴바 상주형 우선, 독립 HUD 후순위 | 사용자 확정 | 상단 메뉴 막대를 1차 제품으로 요청 |
| Codex 전용으로 시작 | 사용자 확정 | 실제 사용 범위에 집중 |
| CodexBar 없이 직접 구현 | 사용자 확정 | 외부 구현 의존성 최소화 |
| 서버·Docker 없음 | 요구사항 확정 | 로컬 HUD에 불필요 |
| 공식 Codex app-server stdio | 기존 프로필 조회에 채택 | 단일·서로 다른 2계정 실조회 확인 |
| 독립 프로필 + native 인증 관리 | 검증 후보 | 계정 격리와 갱신 소유권 |
| OS·배포 | macOS 14 대상, 범용 DMG | [배포 절차](distribution.md), 실제 macOS 14·Intel 실행과 공증 검증 필요 |

## 알림과 로컬 저장

UserDefaults에 표시 설정·별명·불투명 계정 ID·프로필 경로 참조와 알림 옵션을 저장합니다. 토큰·원시 응답을 저장하지 않습니다.
알림은 검증된 정상 snapshot 이벤트만 입력으로 받습니다. 부족/초기화 판정은 표시 기준과 독립하며 초기화 예정 시각만으로 사용률을 수정하지 않습니다.
초기화 비교 기준과 전송 실패 후보는 메모리에 두고, 계정/구간 해시 키와 주기·전송 시각을 중복 방지 기록으로 보관합니다. 부족 알림은 전송 당시 임계치도 보관합니다.
계정별 알림 대상 구간은 UsageStore의 Preferences가 소유하며 정상 snapshot 전달 시 알림 수신기에 전달합니다.
모든 구간/명시한 선택 목록/빈 목록을 구분하고 window ID와 실제 기간을 함께 비교합니다.
선택 변경 시 해당 계정의 초기화 비교 기준만 재설정하며, 이전 초기화 후보가 뒤늦게 통지되거나 다른 계정 기준이 지워지지 않게 합니다.
새 주기·잔여량 회복을 확인하지 못한 경우 알림을 생략합니다. 실제 OS 배너 표시 여부는 수락된 알림 요청과 구분합니다.

연결 진단은 현재 runtime을 읽으며 창을 여는 것으로 별도 조회를 시작하지 않습니다. Codex 진단 시각과 오류 분류는 메모리에만 유지합니다. Claude의 최근 수신 시각은 해당 연결의 로컬 파일에서 복원합니다.

## 계정 연결과 표시

기본 CLI 연결의 해제 상태는 Preferences에 저장하며 이전 설정은 기존 기본 연결을 유지합니다.
연결된 계정의 metadata와 메뉴바 표시 여부를 조회 snapshot의 존재와 분리해, 최초 조회 전이나 실패 상태에서도 관리할 수 있습니다.
기존 file 프로필의 연결 해제는 목록 참조만 제거합니다. 새 로그인은 매번 새 UUID 디렉터리를 사용하며 성공한 프로필은 자동 재발견합니다.
계정 관리 창을 여는 동작은 프로필 탐색만 수행하고 새 로그인/디렉터리 생성은 버튼을 누를 때만 시작합니다.
