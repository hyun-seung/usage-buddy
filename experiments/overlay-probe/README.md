# 인증 없는 오버레이 실험

제품 앱과 분리된 Phase 0 AppKit probe입니다. 계정·CLI·네트워크·설정 저장이 없습니다.

```sh
sh experiments/overlay-probe/build.sh
.build/UsageBuddyOverlayProbe.app/Contents/MacOS/UsageBuddyOverlayProbe --smoke
```

일반 실행은 생성된 `.build/UsageBuddyOverlayProbe.app`을 엽니다. 메뉴바 `UB0`에서 표시/숨김,
위치 잠금, 클릭 통과 해제, collection behavior 후보, window level, 종료를 선택합니다.
제목을 드래그해 이동하며, 15분 후 자동 종료합니다. `Hide for 3 seconds`는 자동 재표시됩니다.
가상 패널이며 실제 사용량을 표시하지 않습니다.

기본 후보는 nonactivating NSPanel + floating + canJoinAllSpaces/fullScreenAuxiliary/ignoresCycle입니다.
다른 후보는 fullScreenAuxiliary 대신 canJoinAllApplications를 사용합니다.
후보별 전체 화면 비교는 아직 끝나지 않았고, 최소 지원 macOS도 확정하지 않았습니다.

`--smoke`는 실제 AppKit 표시/숨김·key/main 상태·플래그·활성 앱 유지 여부를 확인하고 종료합니다.
출력의 `smoke-result=PASS`와 종료를 함께 확인해야 합니다. 실제 마우스·키 입력·전체 화면 시험을 대체하지 않습니다.
GUI 세션 접근이 필요하며 제한된 샌드박스에서는 실행 전 종료될 수 있습니다.
빌드 생성물은 `.build/`에만 남습니다. 측정 결과는 [실행 기록](../../docs/overlay-probe-results.md)을 참고합니다.
