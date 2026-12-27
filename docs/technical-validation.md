# 기술 검증 기록

현재 구현은 메뉴바·복수 계정·설정·알림·연결 진단과 자동 실행을 포함합니다.
실제 서로 다른 2계정의 조회와 identity 분리를 확인했으나 native 갱신 충돌·장시간 안정화는 미완료입니다.
기능별 상세 기록은 [복수 계정](multi-account.md), [알림](notifications.md), [연결 진단](connection-diagnostics.md),
[로그인 시 실행](launch-at-login.md), [메뉴바 UI](menubar-ui.md)를 참고합니다.

## 현재 자체 검사

- warnings-as-errors 앱 빌드: Command Line Tools의 Swift 6 컴파일러로 ad-hoc 서명 앱 번들 생성.
- 0.2.0 (빌드 2): 저장소의 `VERSION`/`BUILD_NUMBER`와 생성한 Info.plist 값 일치 확인. 초기 고정 0.1.0 (1) 값을 갱신했습니다.
- `sh scripts/test.sh`: 모델/저장 92개, 로그인 항목 fake 17개, 부족 알림 25개, 초기화 알림 40개, 연결 진단 39개, 계정별 알림 구간 24개, 계정 온보딩 합성 검사 25개, 새로고침 반응 검사 29개.
- 별도 합성 RPC 통합 검사: timeout·깨진 응답·rate limit·identity 변경·취소·프로세스 정리, 3프로필/전체 동시성 2·격리·진행 중 제거.
- GUI smoke: 샘플 메뉴바·팝오버 열기/닫기/재열기, 표시 기준·별명·색상·순서·숨김·설정 복원과 종료 정리.
- 같은 AI의 시각 확인: 초기 간단 클릭 메뉴 340×250pt, 진행 표시 추가 후 약 340×251pt, 설정 세 탭과 알림 영역, 진단 진입 및 정상/실패 상태.
- 같은 MenuView의 샘플 검사 창에서 새로고침 클릭→진행→완료/버튼 재활성화, 상태→진단→계정 관리 이동 확인. 실제 팝오버 접근성의 한계는 [메뉴바 기록](menubar-ui.md)에 구분.
- 현재 사용자 설치 환경에서 `/Applications/UsageBuddy.app` 서명·빌드 일치와 로그인 시 자동 실행의 enabled 상태 확인.

합성 검사와 GUI smoke는 실제 계정의 인증 만료·실제 서버 429·신규 브라우저 로그인·OS 배너 전달·로그인/재부팅 시험을 대신하지 않습니다.
같은 AI의 자체 검사이며 별도 독립 검토로 표현하지 않습니다.

## 초기 조사와 실환경 관측

| 항목 | 관측 | 의미와 한계 |
| --- | --- | --- |
| Swift 개발 도구 | macOS 27.2.1 arm64 / Swift 6.4.2·CLT에서 앱 빌드 | 최소 지원 OS·전체 macOS 호환 검증은 아님 |
| Xcode | 활성 개발 경로는 Command Line Tools, 기본 Xcode.app 경로 없음 | 전체 설치 탐색을 하지 않았으므로 Mac 전체에 없다고 단정하지 않음 |
| Codex CLI | 설치·app-server 확인과 실제 2계정 조회 | 자연 만료/갱신 충돌은 미검증 |
| Paseo / Account Switcher | 앱·CLI·설치 패키지 및 Codex 수집 소스 확인 | 연동·실제 복수 계정 조회 검증은 아님 |
| Apple SDK | 비활성 패널 및 Spaces/full-screen collection behavior 선언 확인 | 화면 표시를 보장하는 실행 증거는 아님 |
| CodexBar | 수집 방식·Swift package 및 MIT 확인 | 사용자는 의존성 없는 직접 구현 선택; 코드 미복사 |
| 저장소 | 독립 구현한 코드를 [MIT 라이선스](../LICENSE)로 공개 | 정식 서명·공증·설치 패키지 배포는 미완료 |

개인 경로·계정 목록·이메일·인증 정보·원시 응답은 이 공개 기록에 포함하지 않습니다.

## 미검증 gate

메뉴바 우선 결정에 따라 V-01~V-03의 오버레이 검증은 후속 기능으로 보류합니다. 기존 관측은 보존합니다.

| ID | 확인할 내용 | 상태 | 필요한 증거 |
| --- | --- | --- | --- |
| V-01 | 데스크톱 표시·비활성·클릭 통과 | 일부 확인 | 표시/숨김·입력 포커스·아래 UI 클릭·메뉴 복구 확인; 실제 이동/잠금·복구 후 조작 미완료 |
| V-02 | Chrome·IntelliJ 전체 화면 | 일부 확인 | Chrome 표시 1회 확인; 반복 전환·IntelliJ·Spaces 미완료 |
| V-03 | Spaces·모니터·화면 변경 | 미실행 | 전환 및 화면 구성별 관측 |
| V-04 | Codex 단일 계정 한도 | 현재 환경 확인 | 기본 file 인증의 실제 조회·구간 변환·계정 일치 확인; 비식별 결과만 기록 |
| V-05 | 복수 프로필 격리·중복 방지 | 현재 환경·합성 확인 | 실제 2계정 identity·조회, 합성 3프로필 동시성·실패 격리·중복·진행 중 제거 확인 |
| V-06 | native 토큰 갱신 충돌 | 미실행 | 기존 도구 동시 사용과 만료·갱신 시나리오 |
| V-07 | 오류·중복·취소·절전 | 일부 확인 | 합성 IPC 오류·취소·identity 변경·stale 보존·수동 backoff 확인; 실제 절전 왕복은 미실행 |
| V-09 | 메뉴바 요약·계정 상세·기본 조작 | 일부 확인 | 샘플 UI 빌드·GUI smoke·시각 확인; 버튼별 입력·자동 숨김·일반 팝오버 재열기 검증은 미완료 |
| V-08 | CPU·메모리·종료 정리 | 일부 확인 | probe/앱의 기본 종료·합성 CLI 정리 확인; CPU·메모리·장시간 실측 미실행 |

V-03의 기본 Spaces 전환은 Phase 0, 외부 모니터·해상도 변경은 Phase 2입니다.
V-07은 Phase 0에서 최소 프로토콜·실패·취소 계약을 검증하고 Phase 1에서 실제 갱신기·절전 복귀를 완성합니다.
V-08은 Phase 0에서 기초 관측과 종료를 확인하고 Phase 2에서 장시간·다수 계정 성능을 검증합니다.
부분 확인을 전체 gate 통과로 표시하지 않습니다.

## 조사에 따른 권장 방향

공식 Codex CLI의 stdio 프로토콜을 Swift에서 직접 구현하는 방식을 우선 검증합니다.
비공개 HTTP 엔드포인트, 브라우저 쿠키, 터미널 화면 파싱은 초기 수집 방식에 추가하지 않습니다.
현재 기존 file 프로필을 통한 복수 계정 조회를 제공하며, 신규 로그인·Keychain 전용 인증·native 갱신 충돌까지 지원 완료로 확대하지 않습니다.

한도 조회는 로컬 작업으로 시작하지만 실제 사용량 취득에는 서비스 네트워크 접근이 필요합니다.
local-first를 완전 오프라인 데이터 취득으로 표현하지 않습니다.
전체 화면 지원은 일반 NSWindow 우선순위 변경이나 SDK 상수 존재만으로 인증하지 않습니다.

## 근거

- [Apple window collection behavior](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct)
- [공식 Codex app-server](https://learn.chatgpt.com/docs/app-server)
- [CodexBar 조사 기준](https://github.com/steipete/CodexBar/tree/a26ca57b518667a659d69524c473af2735069612)
- [Account Switcher 조사 기준](https://github.com/dutchakdev/paseo-plugin-account-switcher/tree/291e2f95d5f4c8b2d6387b098b40a998001ad10e)

확인한 사실·구현 제안·미검증 항목을 구분했습니다. 문서는 같은 AI가 자체 확인했으며 별도 독립 검토·사용자 실행 시험은 수행하지 않았습니다.
