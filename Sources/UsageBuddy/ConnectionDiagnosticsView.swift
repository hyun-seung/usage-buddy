import SwiftUI

struct ConnectionDiagnosticsView: View {
    @ObservedObject var store: UsageStore
    let manageAccounts: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("연결 상태 진단").font(.title3.bold())
                Spacer()
                Button("계정 관리", action: manageAccounts).controlSize(.small)
            }
            Text(store.isDemo ? "샘플 진단 화면 · 실제 계정과 연결되지 않았습니다." : "계정별 조회 상태와 다음 재시도 시점을 확인하세요.")
                .font(.callout).foregroundStyle(.secondary)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.connectionDiagnostics(now: context.date)) { item in
                            card(item, now: context.date)
                        }
                    }.padding(1)
                }
            }
            Text("다시 확인은 조회 제한 대기 시간을 지킵니다. 계정 추가·연결 해제는 위의 계정 관리에서 진행하세요.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(22).frame(width: 520, height: 600)
    }
    private func card(_ item: ConnectionDiagnostic, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name).font(.headline).textSelection(.enabled).lineLimit(2)
                    if let email = item.email, email != item.name {
                        Text(email).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
                Spacer(minLength: 8)
                Label(item.phase.title, systemImage: item.phase.symbol)
                    .font(.caption).foregroundStyle(color(item.phase))
            }
            if let reason = item.reason {
                Text(reason).font(.callout).foregroundStyle(.secondary)
            }
            Text(item.guidance).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            if item.id == ClaudeBridge.accountID {
                detail("최근 상태줄 수신", value: timestamp(item.lastAttemptAt))
                detail("다음 갱신", value: "Claude Code 응답 시")
            } else {
                detail("최근 조회 시도", value: timestamp(item.lastAttemptAt))
                detail("이 연결의 마지막 정상 조회", value: timestamp(item.lastSuccessAt))
                detail("다음 자동 조회", value: nextAttempt(item, now: now))
                HStack {
                    if item.failureCount > 0 {
                        Text("연속 실패 \(item.failureCount)회\(item.failureCount >= 6 ? " 이상" : "")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if item.retainsSnapshot {
                        Text("마지막 정상값 유지 중").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button(item.phase == .refreshing ? "조회 중…" : "다시 확인") { store.retryConnection(item.id) }
                        .controlSize(.small).disabled(!item.canRetry)
                        .help("이 연결만 다시 조회합니다. 대기 중이거나 조회 제한을 받은 동안에는 기다려주세요.")
                }
            }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }
    private func detail(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 10)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }.font(.caption)
    }
    private func timestamp(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .standard) ?? "기록 없음"
    }
    private func nextAttempt(_ item: ConnectionDiagnostic, now: Date) -> String {
        if item.phase == .paused { return "갱신 재개 후" }
        if item.phase == .refreshing { return "조회 중" }
        if item.phase == .queued { return "순서 대기 중" }
        guard let date = item.nextAttemptAt else { return "예약 없음" }
        let seconds = max(0, Int(ceil(date.timeIntervalSince(now))))
        return seconds == 0 ? "곧 재시도" : "\(seconds)초 후"
    }
    private func color(_ phase: ConnectionPhase) -> Color {
        switch phase {
        case .healthy: .green
        case .failed, .duplicate, .stale: .orange
        default: .secondary
        }
    }
}
