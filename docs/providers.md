# Codex와 Claude Code 사용량 및 인증

Codex 상태: **기존 프로필을 통한 실제 2계정 조회·identity 분리 확인. 자연 만료·native 토큰 갱신 충돌은 미검증**.
현재 복수 계정 범위는 [복수 계정 기록](multi-account.md)을 따릅니다.
현재 file 인증 범위와 실제 결과는 [단일 계정 연결 기록](live-codex.md)을 따릅니다.

## 구현 원칙

CodexBar의 라이브러리·CLI·소스는 사용하지 않습니다.
UsageBuddy의 RPC 연결, DTO 변환, 상태 관리, 갱신 정책을 Swift로 직접 구현합니다.
외부 서버 대신 사용자가 설치한 공식 Codex CLI를 실행하는 방식을 우선 검증합니다.
따라서 CodexBar 의존성은 없지만 **Codex CLI 실행 의존성은 남습니다**.

## 우선 검증할 인터페이스

공식 문서에 stdio JSONL, initialize/initialized, account/read, account/rateLimits/read가 명시되어 있습니다.
조회 경로는 로그인·로그아웃·대화·프롬프트·한도 초기화 동작과 분리합니다.

- account/read의 refreshToken=false로 인증 모드를 확인합니다.
- ChatGPT 구독 계정에서 한도 조회를 검증합니다. API key 인증은 구독 한도로 바꾸어 표시하지 않습니다.
- rateLimitsByLimitId가 있으면 bucket별 구간을 보존하고, 기존 단일 rateLimits는 호환 경로로 처리합니다.
- usedPercent, windowDurationMins, resetsAt을 변환합니다. 실제 응답이 없는 구간은 만들지 않습니다.
- account/read의 강제 refresh를 끄는 것이 모든 작업의 토큰 갱신 금지를 의미하지는 않습니다.

근거: [공식 Codex app-server 문서](https://learn.chatgpt.com/docs/app-server).
인터페이스가 문서에 있다는 사실과 현재 계정에서 실제 조회가 성공한다는 사실을 구분합니다.

## 계정별 격리 검증

1. 각 프로필에 명시적인 CODEX_HOME과 CLI 경로를 연결합니다.
2. 환경변수를 전체 상속하지 않고 인증에 영향을 주는 override를 점검합니다.
3. 안정적인 계정·workspace identity를 확인하고 요청 전후 binding을 비교합니다.
4. 같은 identity는 중복 등록을 막고 다른 identity의 snapshot은 섞지 않습니다.
5. 자격 증명 교체 중 identity가 불명확한 결과는 저장·게시하지 않습니다.
6. 동시 갱신·오프라인·인증 만료·CLI 종료·timeout에서 다른 계정이 정상 동작하는지 확인합니다.

CODEX_HOME만 다르면 모든 인증 저장소와 Keychain 항목이 자동으로 격리된다고 가정하지 않습니다.
로컬 이메일·계정 ID·토큰·프로필 목록은 공개 검증 자료에 넣지 않습니다.

## 수집 정책 초안

60초 기본 주기, 계정당 단일 요청, 전체 동시성 2, 유한 timeout과 출력 한도.
429/Retry-After가 native 오류에서 실제 어떻게 전달되는지 먼저 확인하고, 직접 HTTP 요청과 동일하다고 가정하지 않습니다.
전달되지 않는 retry hint를 임의로 만들지 않고 계정별 제한된 exponential backoff/jitter를 적용합니다.
정상/미제공/깨진 응답과 인증·network·rate limit·CLI 미설치를 구분합니다.

카운트다운은 네트워크 없이 계산합니다. 오류와 reset 예정 시각 도달은 마지막 정상 사용률을 덮어쓰지 않습니다.

## Paseo 및 기존 오픈소스 조사

로컬 Account Switcher 패키지의 Codex 수집기가 공식 app-server와 계정별 환경을 사용하는 것을 확인했습니다.
프로필 identity 검증과 native 토큰 갱신 소유권은 참고할 문제이며 해당 코드를 가져오지 않습니다.
현재 설치 여부만으로 UsageBuddy와의 연동이 검증된 것은 아닙니다.

- [Account Switcher 저장소](https://github.com/dutchakdev/paseo-plugin-account-switcher)
- [CodexBar 조사 기준 커밋](https://github.com/steipete/CodexBar/tree/a26ca57b518667a659d69524c473af2735069612)

두 저장소의 MIT 라이선스를 확인했지만 재사용하지 않기로 결정했습니다.
UsageBuddy 코드는 [MIT 라이선스](../LICENSE)를 따릅니다. 서비스 인증에는 해당 서비스의 정책이 적용됩니다.

## 확장

다른 AI 서비스·API 토큰 비용·히스토리·자동 계정 전환은 현재 구현 범위에 포함하지 않습니다.
기존 Provider 경계로 향후 확장할 수 있게 하되 초기 Codex 기능을 다중 서비스 프레임워크로 확대하지 않습니다.

## 사용자가 시작하는 새 계정 로그인

조회 RPC와 별도로 계정 관리의 새 로그인 버튼이 공식 `codex login`을 실행합니다. 사용자가 브라우저에서 직접 완료합니다.
기존 프로필을 로그아웃하거나 토큰을 복사하지 않고 새 0700 UUID 폴더를 CODEX_HOME으로 지정합니다.
`cli_auth_credentials_store="file"`을 실행 인자로 지정하며 성공 후 file binding이 확인된 경우에만 조회 목록에 등록합니다.
앱은 비밀번호·일회용 코드·토큰을 입력받지 않습니다. 앱 로그에 로그인 stdout/stderr나 인증 URL을 저장하지 않습니다.
native CLI 자체의 로그인 로그 생성 가능성은 앱 로그와 구분합니다. 로컬 자격 증명은 비밀 파일로 취급합니다.
실제 브라우저 왕복·관리자 강제 인증 정책·만료/갱신의 실환경 검증은 미완료입니다.

## Claude Code 상태줄 연동

[공식 상태줄 문서](https://code.claude.com/docs/en/statusline)의 표준 입력 JSON에서 `session_id`와 `rate_limits.five_hour`, `rate_limits.seven_day`만 사용합니다. 각 구간의 `used_percentage`는 0~100, `resets_at`은 선택적인 Unix 초입니다. 누락된 구간을 생성하지 않으며 API 비용과 컨텍스트 창 정보는 무시합니다.

- **등록**  계정 관리에서 확인 후 기본 사용자 설정 `~/.claude/settings.json`에 앱 번들의 `UsageBuddyClaude` 명령과 등록 UUID를 추가합니다. 기존 상태줄은 교체하지 않습니다. 다른 키는 유지하되 JSON 서식이 바뀔 수 있습니다. 설치용 `--connect-if-new`는 파일이 없을 때만 새로 등록합니다. 앱을 옮기기 전 연결을 해제하세요.
- **인증**  사용자가 공식 CLI에서 직접 로그인합니다. UsageBuddy는 Claude 자격 증명을 읽거나 갱신하지 않고 한도를 알아내기 위한 모델 요청을 보내지 않습니다. 기본 경로 이외의 설정이나 프로젝트별 상태줄은 지원하지 않습니다.
- **저장**  별도 Swift 실행 파일이 최대 1 MiB 입력을 처리하고 최근 구간, 수신 시각과 세션 ID의 SHA-256 해시만 `~/Library/Application Support/UsageBuddy/Claude/<UUID>.json`에 원자적으로 기록합니다. 새 폴더와 파일 권한은 각각 0700과 0600입니다. 원시 입력·대화 경로·이메일은 저장하거나 출력하지 않습니다. 터미널에는 사용률을 표시합니다.
- **갱신**  앱은 약 5초 간격으로 로컬 등록과 최근 값을 확인합니다. Claude가 상태줄을 갱신해야 새 값이 들어옵니다. 3분을 넘긴 수신값이나 예정 시각을 넘긴 값에는 경고를 표시합니다. 수신 시각은 서버 조회 시각과 다를 수 있습니다.
- **계정 경계**  이메일이나 구독 계정 ID가 없어 가장 최근에 수신한 세션 하나를 표시합니다. 세션별 값을 합산하지 않습니다. 부족 알림의 중복 방지와 개인 설정은 Claude 항목 하나에 적용합니다. 앱 시작 시 캐시로 알림을 보내지 않으며 세션이 바뀌면 초기화 비교 기준을 지웁니다.
- **해제**  현재 등록 명령이 일치할 때만 해당 상태줄과 한도 파일을 제거합니다. 이미 열린 터미널은 Claude Code를 재시작해야 변경이 반영될 수 있습니다.

`Tests/ClaudeBridgeMain.swift`는 임시 폴더에서 입력 검증, 저장 범위, 구간 누락, 표시 설정 복원, 설정 충돌과 연결 해제를 확인합니다. 실제 구독 한도 수신은 로그인 후 별도 확인이 필요합니다.
