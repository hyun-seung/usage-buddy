import SwiftUI
import AppKit

struct AccountManagerView: View {
    @ObservedObject var store: UsageStore
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Codex 계정 관리").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button { store.refreshCandidates() } label: { Image(systemName: "arrow.clockwise") }.help("로그인 프로필 다시 찾기")
            }
            Text("이미 로그인된 계정을 이메일로 확인하고 추가하세요. 기존 CLI의 로그인 계정은 전환하지 않습니다.")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("로그인된 계정").font(.system(size: 12, weight: .semibold))
                    if store.candidates.isEmpty {
                        Text("사용 가능한 로그인 프로필이 없습니다. 로그인한 Codex 프로필 폴더를 선택할 수 있습니다.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    ForEach(store.candidates) { candidate in
                        HStack(spacing: 12) {
                            Image(systemName: "person.crop.circle").font(.system(size: 23)).foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(candidate.email ?? "이메일 미제공").font(.system(size: 12, weight: .medium))
                                    .textSelection(.enabled).lineLimit(2)
                                Text(candidate.source).font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.isRegistered(candidate) {
                                Label("연결됨", systemImage: "checkmark").font(.system(size: 11)).foregroundStyle(.secondary)
                            } else {
                                Button("추가") { store.addProfile(candidate) }.controlSize(.small)
                            }
                        }.padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
                    }
                    if !store.registeredProfiles.isEmpty {
                        Divider().padding(.vertical, 4)
                        Text("추가한 계정").font(.system(size: 12, weight: .semibold))
                        ForEach(store.registeredProfiles) { profile in
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(store.email(for: profile) ?? "계정 확인 필요").font(.system(size: 12)).textSelection(.enabled)
                                    Text(store.profileStatus(profile.id)).font(.system(size: 10)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("연결 해제") { store.removeProfile(profile.id) }.controlSize(.small)
                            }.padding(.vertical, 5)
                        }
                        Text("연결 해제는 UsageBuddy 목록에서만 제거합니다. 원래 로그인·인증 파일은 유지됩니다.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
            }.frame(height: 340)
            if let message = store.accountMessage { Text(message).font(.system(size: 11)).foregroundStyle(.secondary) }
            Divider()
            Button("다른 Codex 프로필 폴더 선택") { chooseFolder() }
        }.padding(22).frame(width: 470)
    }
    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "로그인한 Codex 프로필 선택"
        panel.message = "auth.json이 있는 Codex 프로필 폴더를 선택하세요. 인증 파일은 복사하거나 삭제하지 않습니다."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.begin { result in
            MainActor.assumeIsolated {
                guard result == .OK, let url = panel.url else { return }
                store.addProfileFolder(url)
            }
        }
    }
}
