import SwiftUI
import AppKit

private typealias AccountViewState<Value> = SwiftUI.State<Value>

struct AccountManagerView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var login: AccountLoginController
    @AccountViewState<Bool> private var confirmClaude = false
    @AccountViewState<Bool> private var advanced = false
    @AccountViewState<ConnectedAccount?> private var removing = nil
    private struct Replacement {
        let candidate: ProfileCandidate
        let previous: CodexProfile
    }
    @AccountViewState<Replacement?> private var replacement = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("계정 관리").font(.title3.bold())
                Spacer()
                Button { login.clearMessage(); store.refreshCandidates() } label: { Image(systemName: "arrow.clockwise") }.help("로그인된 계정 다시 찾기")
            }
            Text("계정을 추가하고 메뉴바에 표시할 계정을 고르세요.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button { login.start(store: store) } label: { Label("Codex 로그인", systemImage: "person.badge.plus") }
                    .disabled(!login.canStart)
                if !store.claudeConnected {
                    Button { confirmClaude = true } label: { Label("Claude Code 연결", systemImage: "star") }
                        .disabled(store.isDemo)
                        .confirmationDialog("Claude Code 상태줄을 연결할까요?", isPresented: $confirmClaude, titleVisibility: .visible) {
                            Button("연결") { login.clearMessage(); store.connectClaude() }
                            Button("취소", role: .cancel) {}
                        } message: {
                            Text("~/.claude/settings.json에 UsageBuddy 상태줄 명령을 추가합니다. 기존 상태줄은 교체하지 않습니다. 연결 후 터미널에서 claude를 새로 실행하세요.")
                        }
                }
                if login.isWorking {
                    ProgressView().controlSize(.small)
                    Button("취소") { login.cancel() }
                }
                Spacer()
            }
            Text("Codex는 브라우저에서 로그인합니다. Claude Code는 터미널에서 로그인한 뒤 사용하세요.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let message = login.message ?? store.accountMessage {
                Text(message).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("연결된 계정").font(.headline)
                    if store.connectedAccounts.isEmpty {
                        Text("아직 연결된 계정이 없습니다. 새로 로그인하거나 아래에서 발견한 계정을 추가하세요.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(store.connectedAccounts) { item in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name).font(.system(size: 12, weight: .semibold)).lineLimit(2).textSelection(.enabled)
                                    if let email = item.email, email != item.name {
                                        Text(email).font(.caption).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
                                    }
                                    Text(item.source + " · " + item.status).font(.caption).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 8)
                                Button("연결 해제") { removing = item }.controlSize(.small).disabled(store.isDemo)
                            }
                            if item.id == ClaudeBridge.accountID {
                                Text("터미널에서 claude를 실행하고 질문하세요. 최근 세션이 보낸 구독 한도가 표시됩니다.")
                                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Toggle("메뉴바에 표시", isOn: Binding(
                                get: { item.accountID.map { store.isMenuBarVisible($0) } ?? false },
                                set: { value in if let id = item.accountID { store.setMenuBarVisible(value, for: id) } }))
                                .toggleStyle(.switch).controlSize(.small).font(.caption)
                                .disabled(item.accountID == nil)
                                .accessibilityLabel("\(item.name) 메뉴바에 표시")
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
                    }
                    Text("숨겨도 갱신은 유지됩니다. 연결을 해제해도 로그아웃되지 않습니다.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    let available = store.candidates.filter { !store.isRegistered($0) }
                    Divider().padding(.vertical, 3)
                    HStack {
                        Text("이 기기에서 발견한 Codex 계정").font(.headline)
                        Spacer()
                        Text("\(available.count)개").font(.caption).foregroundStyle(.secondary)
                    }
                    if available.isEmpty {
                        Text("추가할 로그인 계정이 없습니다. 위의 Codex 로그인을 이용하세요.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(available) { candidate in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(candidate.email ?? "이메일 미제공").font(.system(size: 12, weight: .medium)).lineLimit(2)
                                Text(candidate.source).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Button(store.conflictingProfile(for: candidate) == nil ? "추가" : "연결 변경…") {
                                connect(candidate)
                            }.controlSize(.small)
                        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
                    }
                    DisclosureGroup("고급: 기존 프로필 폴더로 연결", isExpanded: $advanced) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("별도로 관리하는 Codex 프로필이 있을 때만 사용하세요. 기본 위치는 홈 폴더의 .codex입니다.")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Button("기존 프로필 폴더 선택…") { chooseFolder() }
                        }.padding(.top, 8)
                    }.font(.caption)
                }.padding(1)
            }

        }.padding(22).frame(width: 520, height: 610)
        .confirmationDialog("이 계정의 연결을 해제할까요?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            if let item = removing {
                Button("연결 해제", role: .destructive) { login.clearMessage(); store.removeProfile(item.id); removing = nil }
            }
            Button("취소", role: .cancel) { removing = nil }
        } message: { Text(removing?.id == ClaudeBridge.accountID
            ? "UsageBuddy가 등록한 Claude 상태줄 명령과 최근 한도 파일을 제거합니다. 로그인은 유지됩니다."
            : "로그인 정보는 삭제하지 않습니다. 발견한 계정에서 다시 추가할 수 있습니다.") }
        .alert("이 폴더의 연결을 변경할까요?", isPresented: Binding(
            get: { replacement != nil }, set: { if !$0 { replacement = nil } }
        ), presenting: replacement) { item in
            Button("연결 변경") { store.addProfile(item.candidate, replacing: item.previous) }
            Button("취소", role: .cancel) {}
        } message: { item in
            Text("이 폴더의 로그인 계정이 바뀌었습니다. UsageBuddy에서 기존 연결을 해제하고 \(item.candidate.email ?? "새 계정")에 연결합니다. 로그인 정보는 변경하지 않습니다.")
        }
    }
    private func connect(_ candidate: ProfileCandidate) {
        login.clearMessage()
        if let previous = store.conflictingProfile(for: candidate) {
            replacement = Replacement(candidate: candidate, previous: previous)
        } else {
            store.addProfile(candidate)
        }
    }
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "기존 Codex 프로필 선택"
        panel.message = "auth.json이 있는 폴더를 선택하세요. 새 계정은 위의 새 계정 로그인을 이용하면 됩니다."
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.begin { result in
            MainActor.assumeIsolated {
                guard result == .OK, let url = panel.url else { return }
                login.clearMessage()
                if let candidate = store.candidateForFolder(url) { connect(candidate) }
            }
        }
    }
}
