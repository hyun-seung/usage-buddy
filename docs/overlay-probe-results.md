# 오버레이 실험 1차 기록

실행일: 2026-12-03. 사용자 요청에 따라 짧은 초기 확인 후 반복 검증을 중단했습니다.
**Phase 0 일부 확인이며 전체 화면·Spaces·위치 잠금 지원 완료가 아닙니다.**

## 준비와 구현

- macOS 27.2.1 arm64, Swift 6.4.2, 활성 Command Line Tools의 macOS SDK로 빌드 성공.
- Spotlight Xcode bundle 검색은 결과 없음. Mac 전체에 Xcode가 없다는 증거로 취급하지 않음.
- Chrome 158.0.8127.107, IntelliJ IDEA 2026.2.4 설치 확인.
- [독립 AppKit probe](../experiments/overlay-probe/README.md) 작성. Swift 6 warnings-as-errors 컴파일·로컬 ad-hoc 서명 성공.
- 인증·네트워크·Codex 프로세스·설정 저장 없음. 제품 UI·SwiftUI 앱 타깃은 아직 없음.
- 기본 조합: borderless nonactivating NSPanel, canBecomeKey/Main=false, floating,
  canJoinAllSpaces/fullScreenAuxiliary/ignoresCycle, hidesOnDeactivate=false.
- 실행 소스 `main.swift` SHA-256: `566638563e570e220176f00782185a2b3f70a64d3242e5f80d76dcd694a071a0`.

## 관측

| 케이스 | 실제 결과 | 판정 범위 |
| --- | --- | --- |
| 자동 AppKit smoke | hide/show, click-through on/off, lock on/off, classic/modern 프래그 전환 모두 true; 각 동작의 frontmostUnchanged=true; smoke-result=PASS, exit 0 | 상태 검사 통과. 실제 입력·화면 지원의 대체 증거 아님 |
| A1 표시·포커스 | Chrome의 로컬 시험 입력 칸을 사용. 메뉴 숨김/재표시 3회 전후 활성 앱 Chrome 유지. 실제 키 입력 후 입력 칸에 `hud-ok` 표시 확인. 패널 key=false | 해당 데스크톱 시나리오 확인 |
| A2 클릭 통과 | through=true 상태에서 실제 전면 포인터 입력 후 겹쳐진 로컬 시험 버튼의 Click count가 0→1. UB0 메뉴로 해제 후 패널 through=false 확인 | 아래 앱 클릭·메뉴 복구 확인. 복구 후 실제 패널 포인터 조작까지 전체 흐름은 미완료 |
| A3 이동·잠금 | 버튼으로 lock true/false 전환 확인. 배경 잠금 드래그에서는 위치 불변. 잠금 해제 후 전면 드래그는 자동화가 비활성 창 포커스를 요구하며 거부 | 실제 이동·잠금 전체 케이스 보류 |
| A4 Chrome 전체 화면 | 로컬 시험 창 AXFullScreen=true와 전체 화면 크기 확인. 활성 앱 Chrome, HUD key=false/Active Space=true. HUD 내부 영역의 실제 화면 합성 캡처를 직접 보고 표시 확인 | 전체 화면 표시 1회 확인. 반복 왕복·숨긴 상태 재표시·Spaces 왕복은 미완료 |
| A5 IntelliJ 전체 화면 | 시작 창 전환을 시도했고 전체 화면 크기의 창은 관측했으나 전환 중 AX 참조가 사라짐. 실제 HUD 표시와 활성 앱을 함께 확인하지 못함 | 보류. 에디터 창 시험도 미실행 |
| A6 Spaces | 별도 Spaces·Mission Control 왕복을 실행하지 않음 | 미실행 |
| A7 종료 | smoke 종료·정리 메시지와 exit 0. 일반 실행은 UB0 메뉴 종료 후 프로세스 종료 확인 | 기본 종료 확인. 장시간/반복 실행/자원 성능 검증 아님 |

자동 smoke 이후 일반 앱을 배경 실행해 패널 이미지를 직접 확인했습니다. 생성한 Chrome 시험 창은 닫고,
IntelliJ 시작 창의 전체 화면을 해제했으며 probe 종료를 확인했습니다. 사용자 계정·인증·설정은 변경하지 않았습니다.
측정된 CPU·메모리 성능 수치는 없습니다.

## 실패·도구 한계

- 최초 sandbox 실행은 검사 출력 전 exit 134. GUI 세션 접근이 가능한 실행에서는 동일 바이너리 smoke 성공.
- 메뉴바는 Orca computer capability에서 미지원이므로 사용자 전면 조작 동의 후 System Events로 probe 자신의 메뉴만 조작.
- 최초 포커스 시험은 Chrome이 활성 앱이 아닌 상태여서 중단. Chrome 활성화를 명시한 재시험 결과만 채택.
- AX `click at`만으로는 아래 버튼 변화가 없었음. 이후 실제 전면 포인터 입력에서 증가한 결과만 채택.
- 전체 화면 반복 스크립트는 전환 중 AX 참조/타입 오류로 중단. 3회 완료로 기록하지 않음.
- Chrome 전체 화면 액션 응답이 다른 창 상태를 반환했으므로 시험 창 이름으로 AXFullScreen을 재확인하고
  HUD 내부의 합성 화면을 별도로 확인. 다른 창의 내용은 증거로 사용하거나 저장하지 않음.
- canJoinAllApplications 및 status-bar level의 실제 전체 화면 비교는 미실행.

캡처는 비민감 HUD 영역만 로컬 임시 자료로 확인했고 공개 문서에 개인 경로·원시 UI 트리를 복사하지 않았습니다.
이 기록은 같은 AI의 구현·자체 확인이며 독립 검토가 아닙니다.

## 후속 우선순위 변경

사용자가 메뉴바 상주형을 1차 제품으로 결정했습니다. 아래 오버레이 후속 절차는 보류하며 메뉴바 최소 실험을 우선합니다.

## 보류된 오버레이 후속 단위

기본 조합을 유지하고 먼저 실제 드래그·잠금·클릭 통과 복구 후 조작을 확인합니다.
이후 Chrome/IntelliJ 에디터 전체 화면과 Spaces 왕복을 앱별 짧은 단위로 진행합니다.
현재 결과만으로 HUD 구조 확정이나 0B 실계정 조회를 자동 시작하지 않습니다.

기술 근거: [Apple collection behavior](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct),
[nonactivatingPanel](https://developer.apple.com/documentation/appkit/nswindow/stylemask-swift.struct/nonactivatingpanel).
