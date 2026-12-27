# UsageBuddy 기여 안내

[English](#english) · [버그 신고와 기능 제안](https://github.com/hyun-seung/usage-buddy/issues/new/choose) · [비공개 보안 제보](SECURITY.md)

메뉴바에서 보이는 문구 수정, 재현 테스트, 기능 제안을 모두 환영합니다. 한국어나 영어로 작성해 주세요. 계정 정보를 공개할 필요가 없습니다.

이 저장소의 코드는 [MIT 라이선스](LICENSE)로 공개합니다. 기여할 권한이 있는 코드와 자료만 보내 주세요.

## 테스트와 빌드

저장소를 포크하고 내 포크를 복제한 다음 최신 `main`에서 작업 브랜치를 만드세요. **macOS와 Swift 6을 지원하는 Xcode 또는 Command Line Tools**와 모의 CLI를 위한 Python 3이 필요합니다. Apple Silicon에서 Swift 6.4.2로 빌드를 확인했습니다. CI는 Xcode 26.3를 사용합니다. 저장소 루트에서 실행하세요.

```sh
xcrun swiftc --version
sh scripts/test.sh
sh scripts/build-app.sh
```

[GitHub Actions](.github/workflows/ci.yml)는 PR에서 같은 명령을 실행합니다. 테스트가 통과하면 각 묶음에 `PASS`가 표시됩니다. 빌드가 끝나면 로컬에서 서명한 `.build/UsageBuddy.app`의 경로가 출력됩니다. 기본 테스트와 미리보기에는 Codex 로그인이나 실제 사용량 데이터가 필요 없습니다.

GUI 세션에서 예시 계정으로 화면을 확인하려면 다음 명령을 사용하세요. 일반 실행은 실제 CLI 프로필을 조회하므로 공개할 화면은 미리보기에서 캡처하세요.

```sh
.build/UsageBuddy.app/Contents/MacOS/UsageBuddy --preview
```

## PR 보내기

- `Sources/UsageBuddy/`에서 코드를 수정하고, 버그 수정에는 `Tests/`에 가상 데이터로 재현한 테스트를 추가해 주세요. 새 테스트가 기본 검사에 포함되는지 `scripts/test.sh`에서 확인하세요.
- `Tests/LiveCheck.swift`와 `Tests/MultiLiveCheck.swift`는 실제 계정용입니다. 일반 PR 검증에는 필요 없습니다.
- 변경 내역과 첨부 자료에서 이메일, 계정 ID, 인증 파일, 실제 사용량, 로컬 경로와 CLI 원문을 제외하세요.
- 포크에 푸시하고 `hyun-seung/usage-buddy:main`으로 PR을 보내세요. 사용자에게 달라지는 점, 관련 이슈, 실행한 명령과 결과, 확인하지 못한 부분을 적어 주세요. 문서만 바꿨다면 링크와 설명을 점검한 내용을 적어도 됩니다.

## English

[Report a bug or request a feature](https://github.com/hyun-seung/usage-buddy/issues/new/choose) · [Report a vulnerability privately](SECURITY.md)

Fork the repository, clone your fork and branch from the latest `main`. Use macOS with Swift 6 from Xcode or Command Line Tools and Python 3 for the fake CLI. The local build was verified with Swift 6.4.2 on Apple Silicon. CI uses Xcode 26.3. From the project root, run `sh scripts/test.sh`, then `sh scripts/build-app.sh`. Look for `PASS` in the test output and the app path after the build.

Use `.build/UsageBuddy.app/Contents/MacOS/UsageBuddy --preview` for screenshots in a graphical session. Default tests and previews use synthetic data. Normal launches and the two live checks can access real profiles. Leave credentials, account details, real usage, paths and raw CLI output out of public posts.

Edit `Sources/UsageBuddy/`, add a regression case under `Tests/` for fixes and check that `scripts/test.sh` runs it. Open a PR against `hyun-seung/usage-buddy:main` with the user-visible change, related issues, checks and any gaps. English and Korean are welcome. Please submit only material you can share under the [MIT license](LICENSE).
