# 단일 Codex 계정 연결

2026-12-03. 기본 Codex CLI의 기존 ChatGPT 구독 로그인을 사용해 실제 한도를 연결했습니다.
이 문서는 최초 단일 계정 연결 기록입니다. 이후 [복수 계정 연결](multi-account.md)에서 실제 2계정을 확인했습니다. 자연 토큰 갱신 충돌 검증은 미완료입니다.

## 최초 단일 계정 구현 당시 동작

- 일반 실행은 샘플 두 계정을 숨기고 기존 CLI의 실제 계정 하나를 표시합니다. 최초 연결 전에는 `—`를 표시합니다.
- 앱 실행 시 조회하고 정상 완료 뒤 60초 간격으로 갱신합니다. 메뉴의 새로고침도 같은 중복·backoff 보호를 거칩니다.
- CLI 탐색은 `/opt/homebrew/bin/codex`, `/usr/local/bin/codex` 순서입니다. `CODEX_HOME`이 있으면 사용하고 없으면 기본 `.codex`를 사용합니다.
- 현재 연결 경로는 기본 file 인증입니다. Keychain 전용 인증 저장소와 별도 프로필 선택 UI는 아직 지원 검증하지 않았습니다.
- 계정명은 `Codex 계정`으로 시작합니다. 별칭·아이콘·표시 기준은 앱 안에서 변경·저장할 수 있습니다.
  이전 샘플 계정의 별칭을 확인 없이 실제 계정에 배정하지 않습니다. 샘플 설정은 삭제하지 않습니다.
- 실제 응답의 bucket·primary/secondary 구간만 표시합니다. 5시간/7일을 강제하지 않으며 미제공은 0%가 아닙니다.
- 초기화 시각 경과는 사용률 변경 근거가 아닙니다. 마지막 정상 조회 시각과 오류·이전 값 상태를 구분합니다.

## 조회와 인증 경계

Swift의 Foundation Process로 공식 `codex app-server --stdio`를 실행하고 JSONL RPC를 직접 처리합니다.
요청 순서는 initialize → initialized → account/read(refreshToken:false) → account/rateLimits/read → account/read입니다.
로그인·로그아웃·모델 요청·대화 생성·reset credit 소비는 보내지 않습니다.

인증 파일의 workspace ID와 ID token의 subject를 메모리에서 읽어 안정적인 로컬 binding을 만들고,
account/read의 인증 모드·이메일과 rate-limit 응답의 accountId(제공된 경우)를 대조합니다.
JWT 파싱 자체를 인증 검증으로 취급하지 않으며 native CLI의 실제 인증 조회 결과와 함께 확인합니다.
계정 ID는 workspace+subject의 SHA-256으로 만든 불투명 로컬 키입니다. 이메일·원본 ID·토큰을 앱 설정에 넣지 않습니다.
조회 전후 binding이 다르거나 불명확하면 결과를 버리고 이전 계정 snapshot을 분리합니다.

환경은 필요한 HOME·임시 경로·프록시/인증서 설정과 명시한 CODEX_HOME/PATH만 전달합니다.
런타임 인자 `cli_auth_credentials_store="file"`로 binding을 읽은 인증 파일과 native CLI의 인증 소스를 일치시킵니다.
설정 파일을 수정하거나 Keychain 인증을 복사하지 않습니다.
API key·base URL override 등 전체 환경을 상속하지 않습니다. 실행 cwd는 임시 디렉터리입니다.
stdout은 메모리에서만 파싱하고 stderr는 버립니다. 원시 응답·오류·인증 데이터는 앱 로그나 Git에 남기지 않습니다.
문제 진단에는 고정된 RPC 단계명과 숫자 코드만 OS 로그에 남기며 원시 오류 메시지는 남기지 않습니다.
자체 토큰 갱신·파일 수정·인증 복사·Keychain 변경은 구현하지 않았습니다.

강제 refresh=false는 native CLI의 모든 자동 갱신을 금지하는 옵션이 아닙니다.
이번 실제 조회에서는 인증 파일 해시가 바뀌지 않았지만, 향후 만료·다른 도구 동시 갱신까지 증명한 것은 아닙니다.

## 실패와 정리

- 한 번에 한 조회, 전체 RPC 25초 timeout, stdout 총 2 MiB 상한, 요청 ID 대응과 알림 분리.
- 실패 시 동일 identity의 마지막 정상값을 유지합니다. 계정 변경·불명확 identity·다른 인증 모드는 캐시를 분리합니다.
- 30초부터 최대 15분의 지수 backoff와 jitter. 전달된 유효 retry hint는 최소 대기시간으로 반영합니다.
  native 오류 메시지의 429/인증 오류를 보수적으로 분류하며 직접 HTTP의 Retry-After 헤더가 있다고 가정하지 않습니다.
- 절전 진입 시 현재 조회·예약 갱신 취소, 복귀 시 backoff를 지켜 조회합니다. 종료도 같은 취소 경로를 사용합니다.
- 완료/실패/취소 시 stdin을 닫고 child 종료를 확인합니다. 필요한 경우 TERM 후 KILL로 회수한 뒤 다음 조회를 허용합니다.

## 확인한 근거

- codex-cli 0.167.0의 설치 schema와 [공식 app-server 문서](https://learn.chatgpt.com/docs/app-server)를 대조했습니다.
- 비식별 최초 probe 성공: ChatGPT 인증, 전후 identity와 backend binding 일치, 1 bucket·1 window,
  사용률 필드 유효, 인증 파일 불변. 원시 응답은 저장하지 않았습니다.
- 앱에 포함된 Swift 수집기의 실제 조회도 성공: 1 window, 변환 가능한 사용률, 인증 파일 불변.
- 일반 앱 실행에서도 메뉴바에 실제 퍼센트가 표시되고 샘플 표시가 없는 것을 확인했습니다.
  최초 일반 실행의 정제된 조회 오류 원인은 확정하지 않았으며, 명시적 file 인증 경로를 사용한 재실행에서 실제 값 표시를 확인했습니다.
- 30개 기존 모델·설정 검사 통과. 합성 RPC 프로세스로 분할 JSONL·알림·복수 bucket·실제 구간 변환,
  timeout·잘못된 JSON·rate limit hint·identity 변경·취소를 확인했습니다.
- 합성 수집기를 연결한 Store에서 실패 시 이전 값·취득 시각 보존과 수동 요청의 backoff 준수를 확인했습니다.
- 샘플 설정으로 기존 메뉴바 열기·재열기·별칭·아이콘·표시 기준·종료 GUI smoke를 확인했습니다.
- 실제 429 유발, 토큰 강제 만료, 로그아웃, 복수 계정 갱신 충돌, 실제 절전 왕복·장시간 성능은 미실행입니다.
- 같은 AI의 구현·자체 검사이며 독립 검토는 수행하지 않았습니다.

## 실행과 재검사

```sh
sh scripts/build-app.sh
sh scripts/test.sh
```

생성된 `.build/UsageBuddy.app`을 실행합니다. 이미 CLI에 로그인한 현재 기본 계정을 사용합니다.
로그인 부재·CLI 미설치·다른 인증 모드라면 앱에서 상태를 표시하고 기존 환경은 변경하지 않습니다.
`--preview`와 `--smoke`는 계속 격리된 샘플 데이터만 사용합니다.
`Tests/LiveCheck.swift`는 별도 실계정 검사로, 일반 `scripts/test.sh`에는 포함하지 않습니다.
