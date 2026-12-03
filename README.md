# UsageBuddy

**AI 사용량을 한눈에, 화면 한켠의 작은 친구.**

Codex 계정별 사용량·잔여 한도·초기화 시간을 상시 표시하는 local-first macOS 네이티브 HUD 프로젝트입니다.

## 현재 상태

**요구사항 분석 및 Phase 0 검증 계획 단계입니다. 실행 가능한 앱은 아직 없습니다.**

- 초기 지원은 **ChatGPT 구독으로 사용하는 Codex**입니다.
- **CodexBar를 의존성으로 사용하거나 코드를 가져오지 않고 직접 구현**합니다.
- SwiftUI + AppKit으로 화면을 만들고, 공식 Codex CLI의 계정 한도 조회 인터페이스를 검증합니다.
- 외부 백엔드·데이터베이스·Docker·Paseo 필수 의존성을 두지 않습니다.
- Claude 및 다른 서비스는 추후 검토합니다.

## 목표하는 MVP

- 다른 앱의 전체 화면과 Spaces에서도 확인 가능한 비활성 플로팅 HUD
- 복수 Codex 계정의 사용 한도와 초기화 시각 표시
- Ring / Bar, Horizontal / Vertical, Used / Remaining 전환
- 자유 배치, 위치 저장·잠금, 클릭 통과와 메뉴바를 통한 복구
- 자동·수동 갱신, 실패 시 마지막 정상 데이터 보존
- 기본 설정 화면과 로컬 설정 저장

위 목록은 계획이며 구현 완료 목록이 아닙니다. 전체 화면 표시를 보장하기 전에 Chrome·IntelliJ에서 실제 검증합니다.

## 개발 시작 순서

1. [요구사항](docs/requirements.md)과 [로드맵](docs/roadmap.md)을 확인합니다.
2. [기술 검증 계획](docs/technical-validation.md)에 따라 오버레이와 Codex 조회를 각각 검증합니다.
3. 결과로 [구조 초안](docs/architecture.md)과 [Provider 계약](docs/providers.md)을 확정합니다.
4. 가상 데이터 UI → 실제 단일 계정 → 복수 계정 순서로 구현합니다.

현재 빌드·실행 명령은 없습니다. 구현과 실제 실행 검증 이후 추가합니다.

## 문서

- [기능·비기능 요구사항](docs/requirements.md)
- [아키텍처 및 설계 결정 초안](docs/architecture.md)
- [Codex 사용량·인증 수집 계획](docs/providers.md)
- [개발 단계 및 완료 조건](docs/roadmap.md)
- [기술 검증 결과와 미검증 항목](docs/technical-validation.md)

공개 저장소와 오픈소스 라이선스 부여는 별개입니다. UsageBuddy의 배포 라이선스는 아직 결정하지 않았습니다.
