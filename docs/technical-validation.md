# 기술 검증 기록

기준일: 2026-12-03. 현재 결과는 요구사항 분석과 읽기 전용 조사입니다.
**Phase 0 미완료이며 앱 빌드·실행·실계정 한도 조회를 아직 수행하지 않았습니다.**

## 확인한 사항

| 항목 | 관측 | 의미와 한계 |
| --- | --- | --- |
| Swift 개발 도구 | Command Line Tools와 Swift 컴파일러 확인 | 앱 빌드 성공·최소 지원 OS 검증을 의미하지 않음 |
| Xcode | 활성 개발 경로는 Command Line Tools, 기본 Xcode.app 경로 없음 | 전체 설치 탐색을 하지 않았으므로 Mac 전체에 없다고 단정하지 않음 |
| Codex CLI | 설치 및 app-server 명령 확인 | 계정의 실제 한도 조회는 미검증 |
| Paseo / Account Switcher | 앱·CLI·설치 패키지 및 Codex 수집 소스 확인 | 연동·실제 복수 계정 조회 검증은 아님 |
| Apple SDK | 비활성 패널 및 Spaces/full-screen collection behavior 선언 확인 | 화면 표시를 보장하는 실행 증거는 아님 |
| CodexBar | 수집 방식·Swift package 및 MIT 확인 | 사용자는 의존성 없는 직접 구현 선택; 코드 미복사 |
| 저장소 | 공개 저장소와 별도 로컬 클론·Orca 프로젝트 등록 | 앱 구현은 없음 |

개인 경로·계정 목록·이메일·인증 정보·원시 응답은 이 공개 기록에 포함하지 않습니다.

## 미검증 gate

| ID | 확인할 내용 | 상태 | 필요한 증거 |
| --- | --- | --- | --- |
| V-01 | 데스크톱 표시·비활성·클릭 통과 | 미실행 | 실행 빌드, 활성 앱 전후 비교, 아래 UI 클릭 |
| V-02 | Chrome·IntelliJ 전체 화면 | 미실행 | 앱별 fullscreen 진입·전환·복귀에서 관측 |
| V-03 | Spaces·모니터·화면 변경 | 미실행 | 전환 및 화면 구성별 관측 |
| V-04 | Codex 단일 계정 한도 | 미실행 | 실제 응답과 UI 변환 비교; 공개 자료는 비식별 요약 |
| V-05 | 복수 프로필 격리·중복 방지 | 미실행 | 둘 이상 계정의 전후 identity와 지연 응답 검증 |
| V-06 | native 토큰 갱신 충돌 | 미실행 | 기존 도구 동시 사용과 만료·갱신 시나리오 |
| V-07 | 오류·중복·취소·절전 | 미실행 | synthetic protocol/clock fixtures와 실제 smoke test |
| V-08 | CPU·메모리·종료 정리 | 미실행 | 유휴·다수 계정·장시간 실행 실측 및 프로세스 종료 확인 |

## 조사에 따른 권장 방향

공식 Codex CLI의 stdio 프로토콜을 Swift에서 직접 구현하는 방식을 우선 검증합니다.
비공개 HTTP 엔드포인트, 브라우저 쿠키, 터미널 화면 파싱은 초기 수집 방식에 추가하지 않습니다.
계정별 환경과 native 인증 소유권을 확인하기 전에는 복수 계정 기능을 확정하지 않습니다.

한도 조회는 로컬 작업으로 시작하지만 실제 사용량 취득에는 서비스 네트워크 접근이 필요합니다.
local-first를 완전 오프라인 데이터 취득으로 표현하지 않습니다.
전체 화면 지원은 일반 NSWindow 우선순위 변경이나 SDK 상수 존재만으로 인증하지 않습니다.

## 근거

- [Apple window collection behavior](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct)
- [공식 Codex app-server](https://learn.chatgpt.com/docs/app-server)
- [CodexBar 조사 기준](https://github.com/steipete/CodexBar/tree/a26ca57b518667a659d69524c473af2735069612)
- [Account Switcher 조사 기준](https://github.com/dutchakdev/paseo-plugin-account-switcher/tree/291e2f95d5f4c8b2d6387b098b40a998001ad10e)

확인한 사실·구현 제안·미검증 항목을 구분했습니다. 문서는 같은 AI가 자체 확인했으며 별도 독립 검토·사용자 실행 시험은 수행하지 않았습니다.
