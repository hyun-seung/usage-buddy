import SwiftUI

// Use the property-wrapper type explicitly: this CLT SDK also exports a State macro.
private typealias ViewState<Value> = SwiftUI.State<Value>

private struct BuddyLevel: View, Animatable {
    var character: BuddyCharacter = .duck
    var background: CGColor? = nil
    nonisolated var value: Double
    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Canvas { context, size in
            context.withCGContext { graphics in
                graphics.translateBy(x: 0, y: size.height)
                graphics.scaleBy(x: 1, y: -1)
                BuddyIcon.draw(in: graphics, size: size.width, style: .level(value < 0 ? nil : value),
                               character: character, background: background, compact: true)
            }
        }
    }
}

private struct SummaryBuddy: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var store: UsageStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            badge(at: context.date)
        }
    }

    private func badge(at date: Date) -> some View {
        let rows = store.menuBarSummaries(now: date)
        let lowest = MenuBarSummary.lowestRemaining(in: rows, mode: store.preferences.mode)
        let level: Double = lowest?.value ?? -1
        let character: BuddyCharacter = lowest?.row.character ?? .duck
        let identity: String
        let hint: String
        if let (row, value) = lowest {
            identity = "\(row.id):\(row.limitLabel)"
            hint = "표시 계정 중 최소 잔여 · \(row.name) · \(row.limitLabel) · \(QuotaPercent.text(value))"
        } else {
            identity = "unavailable"
            hint = "표시 계정의 잔여 한도를 확인할 수 없습니다"
        }
        let animation: Animation? = reduceMotion ? nil : .easeInOut(duration: 0.45)
        return BuddyLevel(character: character, value: level)
            .frame(width: 26, height: 26)
            .animation(animation, value: level)
            .id(identity)
            .help(hint)
            .accessibilityElement()
            .accessibilityLabel(hint)
    }
}

struct MenuView: View {
    @ObservedObject var store: UsageStore
    let settings: () -> Void
    let about: () -> Void
    let quit: () -> Void
    let manageAccounts: () -> Void
    let diagnoseConnections: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                SummaryBuddy(store: store)
                Text("UsageBuddy").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button {
                    store.setMode(store.preferences.mode == .remaining ? .used : .remaining)
                } label: {
                    HStack(spacing: 4) {
                        Text(store.preferences.mode.title)
                        Image(systemName: "arrow.left.arrow.right").font(.system(size: 9, weight: .medium))
                    }.font(.system(size: 11)).padding(.horizontal, 8).padding(.vertical, 5)
                        .background(.quaternary, in: Capsule())
                }.buttonStyle(.plain).help("잔여 기준과 사용량 기준 전환")
                    .accessibilityIdentifier("display-mode")
            }.padding(16)
            Divider().padding(.horizontal, 16)
            if store.accounts.isEmpty {
                VStack(spacing: 7) {
                    Text(store.isRefreshing ? "계정 확인 중…" : "계정 연결을 확인해주세요")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    if !store.isDemo { Button("계정 관리", action: manageAccounts).controlSize(.small) }
                }.frame(maxWidth: .infinity).padding(.vertical, 20)
            } else if store.accounts.count > 3 {
                ScrollView { accountRows }.frame(height: 230)
            } else { accountRows }
            Divider().padding(.horizontal, 14)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let feedback = store.refreshPresentation(now: context.date)
                HStack(spacing: 8) {
                    Button(action: openConnectionDetails) {
                        Label(feedback.title, systemImage: feedback.symbol)
                            .lineLimit(1).truncationMode(.tail)
                    }.buttonStyle(.plain).font(.system(size: 10))
                        .foregroundStyle(feedback.needsAttention ? Color.orange : .secondary)
                        .help(feedbackHelp(now: context.date))
                        .accessibilityIdentifier("refresh-feedback")
                    Spacer(minLength: 0)
                    Button { store.refreshManually() } label: {
                        HStack(spacing: 4) {
                            if store.isRefreshing {
                                ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: 12, height: 12)
                            } else { Image(systemName: "arrow.clockwise") }
                            Text(store.isRefreshing ? "갱신 중" : "새로고침")
                        }
                    }.buttonStyle(.bordered).controlSize(.small)
                        .disabled(store.isRefreshing || !store.canRefresh)
                        .help(store.refreshHelp(now: context.date))
                        .accessibilityIdentifier("refresh-usage")
                        .accessibilityLabel(store.isRefreshing ? "사용량 갱신 중" : "사용량 새로고침")
                    Button("설정", action: settings).buttonStyle(.borderless)
                    Menu {
                        if !store.isDemo {
                            Button("연결 상태 진단", action: diagnoseConnections)
                            Button("계정 추가·관리", action: manageAccounts)
                        }
                        Button("UsageBuddy 정보", action: about)
                        Divider()
                        Button("UsageBuddy 종료", action: quit)
                    } label: { Image(systemName: "ellipsis") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help("더 보기").accessibilityLabel("더 보기")
                }.font(.system(size: 12)).padding(.horizontal, 14).padding(.vertical, 10)
            }
        }
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func openConnectionDetails() {
        if store.connectedAccounts.isEmpty { manageAccounts() }
        else { diagnoseConnections() }
    }
    private func feedbackHelp(now: Date) -> String {
        var text = store.refreshHelp(now: now) + " · 클릭해 연결 상태 확인"
        if let result = store.refreshActionResult {
            text = result.message + " · " + result.finishedAt.formatted(date: .omitted, time: .standard) + "\n" + text
        }
        return text
    }

    private var accountRows: some View {
        VStack(spacing: 0) {
            ForEach(Array(store.orderedAccounts.enumerated()), id: \.element.id) { index, account in
                if index > 0 { Divider().padding(.horizontal, 16) }
                CompactAccountView(store: store, account: account)
            }
        }
    }
}

private struct LimitMenu: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount
    var compact = false
    private var choice: MenuLimitChoice { store.menuLimitChoice(for: account.id) }
    private var title: String {
        let label = store.menuBarLimit(for: account)?.label ?? "선택한 구간 미제공"
        if compact { return label }
        switch choice {
        case .automatic: return "자동"
        case .lowestRemaining: return "잔여 최소"
        case .fixed: return label
        }
    }
    var body: some View {
        Menu {
            option("자동 (5시간 우선)", .automatic)
            option("잔여가 가장 적은 구간", .lowestRemaining)
            Divider()
            ForEach(account.limits) { limit in
                let value = QuotaPercent.text(store.preferences.mode.percent(used: limit.usedPercent))
                option("\(limit.selectionTitle) · \(store.preferences.mode.shortTitle) \(value)", .fixed(limit.selection))
            }
        } label: {
            HStack(spacing: 3) {
                Text(title).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }.foregroundStyle(Color.accentColor)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .frame(maxWidth: compact ? 120 : 180, alignment: compact ? .leading : .trailing)
        .help("메뉴바 표시 구간 변경 · \(title)")
        .accessibilityLabel("\(store.name(for: account)) 메뉴바 구간 변경, \(title)")
        .accessibilityIdentifier("limit-menu")
    }
    private func option(_ name: String, _ value: MenuLimitChoice) -> some View {
        Button {
            store.setMenuLimit(value, for: account.id)
        } label: {
            if choice == value { Label(name, systemImage: "checkmark") }
            else { Text(name) }
        }
    }
}

private struct CompactAccountView: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let limit = store.menuBarLimit(for: account)
            let percent = store.preferences.mode.percent(used: limit?.usedPercent)
            let warning = store.accountWarning(for: account, now: context.date)
            let color = store.color(for: account.id).swiftUIColor
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    if store.preferences.menuBarStyle == .characters {
                        BuddyLevel(character: store.character(for: account.id),
                                   background: store.color(for: account.id).nsColor.cgColor, value: percent ?? -1)
                            .frame(width: 18, height: 18).accessibilityHidden(true)
                    } else {
                        Image(systemName: store.icon(for: account)).foregroundStyle(color).frame(width: 18)
                    }
                    Text(store.name(for: account)).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        .help(account.email ?? store.name(for: account))
                    Spacer(minLength: 8)
                    if let warning {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 10))
                            .foregroundStyle(.orange).help(warning).accessibilityLabel(warning)
                    }
                    Text(QuotaPercent.text(percent)).monospacedDigit().fontWeight(.semibold)
                        .accessibilityLabel("\(store.preferences.mode.shortTitle) \(QuotaPercent.text(percent, spoken: true))")
                }.font(.system(size: 12))
                HStack {
                    if account.limits.isEmpty { Text(account.isClaude ? "Claude 상태줄" : "제공된 한도 없음") }
                    else { LimitMenu(store: store, account: account, compact: true) }
                    Spacer(minLength: 6)
                    Text(warning ?? limit.map { LimitView.resetText(for: $0, now: context.date) } ?? (account.limits.isEmpty ? "—" : "구간을 다시 선택하세요"))
                        .lineLimit(1).truncationMode(.tail)
                        .help(limit?.resetHelp(now: context.date) ?? "초기화 시간 미제공")
                        .accessibilityHint(limit?.resetHelp(now: context.date) ?? "")
                }.font(.system(size: 10)).foregroundStyle(.secondary)
                GeometryReader { geometry in
                    Capsule().fill(Color.primary.opacity(0.07))
                    if let percent {
                        Capsule().fill(color.opacity(0.8)).frame(width: geometry.size.width * percent / 100)
                    }
                }.frame(height: 3).accessibilityHidden(true)
            }.padding(.horizontal, 16).frame(height: 76)
        }
    }
}

struct AccountView: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount
    var showEmailAlways = false
    @ViewState<Bool> private var editing = false
    private var choosingIcon: Bool { store.appearanceAccountID == account.id }
    @ViewState<String> private var draft = ""
    @FocusState private var nameFocused: Bool

    private var isSelected: Bool { store.preferences.selectedAccountID == account.id }
    private var validName: Bool {
        let clean = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !clean.isEmpty && clean.count <= 24
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Button {
                    store.toggleAppearance(for: account.id)
                    editing = false
                } label: {
                    Image(systemName: store.icon(for: account)).font(.system(size: 11, weight: .medium))
                        .foregroundStyle(store.color(for: account.id).swiftUIColor).frame(width: 25, height: 25)
                        .background(store.color(for: account.id).swiftUIColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                }.buttonStyle(.plain).help("계정 아이콘·색상 변경")
                    .accessibilityLabel("\(store.name(for: account)) 아이콘 변경")
                Text(store.name(for: account)).font(.system(size: 12, weight: .semibold))
                    .lineLimit(showEmailAlways ? 2 : 1).truncationMode(.middle).help(store.name(for: account))
                Button {
                    store.closeAppearance()
                    draft = store.name(for: account)
                    editing.toggle()
                    nameFocused = editing
                } label: { Image(systemName: "pencil").font(.system(size: 10)).foregroundStyle(.secondary) }
                    .buttonStyle(.plain).help("계정 표시 이름 변경")
                    .accessibilityLabel("\(store.name(for: account)) 이름 변경")
                Spacer(minLength: 4)
                if store.preferences.menuBarMode == .all {
                    Label(store.isMenuBarVisible(account.id) ? "메뉴바 표시" : "메뉴바 숨김", systemImage: store.isMenuBarVisible(account.id) ? "checkmark" : "eye.slash")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                } else {
                Button { store.setMenuBarVisible(true, for: account.id); store.select(account.id) } label: {
                    HStack(spacing: 3) {
                        Text(isSelected ? "표시 중" : "메뉴바에 표시")
                        if isSelected { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)) }
                    }.font(.system(size: 10)).foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .padding(.horizontal, 6).padding(.vertical, 4)
                        .background(isSelected ? Color.accentColor.opacity(0.08) : .clear, in: Capsule())
                }.buttonStyle(.plain).help("이 계정의 선택한 구간을 메뉴바 요약에 표시")
                    .accessibilityLabel("\(store.name(for: account)) 메뉴바 요약 선택")
                }
            }
            if showEmailAlways {
                HStack(spacing: 8) {
                    Toggle("메뉴바 표시", isOn: Binding(get: { store.isMenuBarVisible(account.id) }, set: { store.setMenuBarVisible($0, for: account.id) }))
                        .toggleStyle(.switch).controlSize(.mini).font(.system(size: 11))
                        .accessibilityLabel("\(store.name(for: account)) 메뉴바 표시")
                        .help("끄더라도 상세 화면과 사용량 갱신은 유지됩니다")
                    Spacer()
                    Button { store.moveAccount(account.id, by: -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(!store.canMoveAccount(account.id, by: -1)).help("계정 순서 위로")
                        .accessibilityLabel("\(store.name(for: account)) 위로 이동")
                    Button { store.moveAccount(account.id, by: 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(!store.canMoveAccount(account.id, by: 1)).help("계정 순서 아래로")
                        .accessibilityLabel("\(store.name(for: account)) 아래로 이동")
                }.controlSize(.small)
            }
            if let email = account.email, store.name(for: account) != email {
                Text(email).font(.system(size: 11)).foregroundStyle(.secondary)
                    .lineLimit(showEmailAlways ? 2 : 1).truncationMode(.middle).textSelection(.enabled).help(email)
            }
            if !store.isDemo {
                Text(account.planTitle).font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary).padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                    .accessibilityLabel(account.isClaude ? "Claude Code 상태줄" : "ChatGPT 구독 플랜: \(account.planTitle)")
            }
            if let status = store.accountStatus(account.id) {
                HStack {
                    Text(status)
                    Spacer()
                    if let updated = store.accountUpdatedAt(account.id) {
                        Text(updated.formatted(date: .omitted, time: .shortened)).monospacedDigit()
                    }
                }.font(.system(size: 10)).foregroundStyle(.secondary)
            }
            if choosingIcon {
                IconPicker(selected: store.icon(for: account), selectedColor: store.color(for: account.id), choose: { icon in
                    store.setIcon(icon, for: account.id)
                }, chooseColor: { color in
                    if let color { store.setColor(color, for: account.id) }
                    else { store.resetColor(for: account.id) }
                }, close: { store.closeAppearance() })
            }
            if editing {
                VStack(alignment: .leading, spacing: 6) {
                    Text("표시 이름 · 최대 24자").font(.system(size: 10)).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        TextField("계정 표시 이름", text: $draft).textFieldStyle(.roundedBorder)
                            .focused($nameFocused).onSubmit { saveName() }
                            .onExitCommand { editing = false }
                        Button("취소") { editing = false }.controlSize(.small)
                        Button("저장") { saveName() }.controlSize(.small).disabled(!validName)
                    }
                }.padding(9).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
            }
            if !account.limits.isEmpty {
                HStack {
                    Text("메뉴바 구간").font(.system(size: 10)).foregroundStyle(.secondary)
                    Spacer()
                    LimitMenu(store: store, account: account).font(.system(size: 11))
                }
            }
            if store.preferences.limitSelections[account.id] != nil && store.menuBarLimit(for: account) == nil {
                Text("선택한 구간이 현재 없습니다. 다른 구간 또는 자동을 선택하세요.")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            ForEach(account.limits) { limit in
                HStack(alignment: .top, spacing: 9) {
                    Button {
                        store.setMenuLimit(.fixed(limit.selection), for: account.id)
                    } label: {
                        Image(systemName: store.menuBarLimit(for: account)?.id == limit.id ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(store.menuBarLimit(for: account)?.id == limit.id ? store.color(for: account.id).swiftUIColor : .secondary)
                    }.buttonStyle(.plain).padding(.top, 1)
                        .help("메뉴바에 \(limit.selectionTitle) 표시")
                        .accessibilityLabel("\(limit.selectionTitle) 메뉴바 표시\(store.menuBarLimit(for: account)?.id == limit.id ? ", 선택됨" : "")")
                    LimitView(limit: limit, mode: store.preferences.mode, accountColor: store.color(for: account.id))
                }
            }
            if showEmailAlways {
                Divider()
                let alertsEnabled = store.accountNotificationsEnabled(account.id)
                HStack {
                    Toggle("계정 알림", isOn: Binding(
                        get: { store.accountNotificationsEnabled(account.id) },
                        set: { store.setAccountNotifications($0, for: account.id) }))
                        .toggleStyle(.switch).controlSize(.small).font(.system(size: 11, weight: .medium))
                        .accessibilityLabel("\(store.name(for: account)) 계정 알림")
                        .accessibilityIdentifier("account-notifications")
                        .help("부족·초기화 알림을 함께 끄거나 켭니다. 선택한 구간은 유지됩니다.")
                    Spacer()
                    Picker("알림 받을 구간", selection: Binding(
                        get: { store.preferences.notificationLimitSelections[account.id] == nil },
                        set: { store.setAllNotificationLimits($0, for: account.id) })) {
                        Text("모든 구간").tag(true)
                        Text("직접 선택").tag(false)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 180)
                        .disabled(!alertsEnabled)
                        .accessibilityLabel("\(store.name(for: account)) 알림 구간 방식")
                }
                if !alertsEnabled {
                    Text("이 계정의 모든 알림을 껐습니다. 다시 켜면 기존 구간 선택이 적용됩니다.")
                        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if let selected = store.preferences.notificationLimitSelections[account.id] {
                    ForEach(account.limits) { limit in
                        Toggle(limit.selectionTitle, isOn: Binding(
                            get: { store.isNotificationLimitEnabled(limit, for: account.id) },
                            set: { store.setNotificationLimit(limit, enabled: $0, for: account.id) }))
                            .toggleStyle(.checkbox).font(.system(size: 11))
                            .accessibilityLabel("\(store.name(for: account)) \(limit.selectionTitle) 알림")
                    }
                    if selected.isEmpty {
                        Text("선택한 구간 없음 · 이 계정의 알림을 받지 않습니다.")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    } else if !selected.allSatisfy({ selection in account.limits.contains(where: { selection.matches($0) }) }) {
                        Text("선택한 구간 중 현재 제공되지 않는 구간이 있습니다. 새 구간으로 자동 대체하지 않습니다.")
                            .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if alertsEnabled {
                    Text("일반 설정에서 켠 부족·초기화 알림을 선택한 구간에 적용합니다.")
                        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if account.limits.isEmpty {
                Text(account.isClaude ? "터미널에서 claude를 새로 실행한 뒤 질문하면 제공된 구독 한도가 표시됩니다." : "이 계정에서 제공된 사용 한도 구간이 없습니다. 무제한을 의미하지는 않습니다.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.horizontal, 16).padding(.vertical, 14)
    }
    private func saveName() {
        if store.rename(account.id, to: draft) { editing = false }
    }
}

struct IconPicker: View {
    let selected: String
    let selectedColor: AccountColor
    let choose: (AccountIcon) -> Void
    let chooseColor: (AccountColor?) -> Void
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("아이콘 · 색상").font(.system(size: 11, weight: .medium))
                Spacer()
                Button("완료", action: close).font(.system(size: 10)).buttonStyle(.plain).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(AccountIcon.allCases, id: \.self) { icon in
                    Button { choose(icon) } label: {
                        Image(systemName: icon.rawValue).font(.system(size: 15))
                            .foregroundStyle(selected == icon.rawValue ? selectedColor.swiftUIColor : .secondary)
                            .frame(maxWidth: .infinity).frame(height: 32)
                            .background(selected == icon.rawValue ? selectedColor.swiftUIColor.opacity(0.12) : Color.primary.opacity(0.035),
                                        in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(
                                selected == icon.rawValue ? selectedColor.swiftUIColor.opacity(0.6) : .clear))
                    }.buttonStyle(.plain).help(icon.title)
                        .accessibilityLabel("\(icon.title) 아이콘\(selected == icon.rawValue ? ", 선택됨" : "")")
                }
            }
            Divider().padding(.vertical, 2)
            HStack {
                Text("색상 · \(selectedColor.title)").font(.system(size: 10)).foregroundStyle(.secondary)
                Spacer()
                Button("자동 배정") { chooseColor(nil) }.font(.system(size: 10)).buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                ForEach(AccountColor.allCases, id: \.self) { color in
                    Button { chooseColor(color) } label: {
                        Circle().fill(color.swiftUIColor).frame(width: 23, height: 23)
                            .overlay {
                                if color == selectedColor {
                                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                }
                            }
                            .padding(3)
                            .overlay(Circle().strokeBorder(color == selectedColor ? Color.primary.opacity(0.6) : .clear, lineWidth: 1.5))
                    }.buttonStyle(.plain).help(color.title)
                        .accessibilityLabel("\(color.title) 색상\(color == selectedColor ? ", 선택됨" : "")")
                }
            }
        }.padding(10).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .onExitCommand(perform: close)
    }
}

private struct LimitView: View {
    let limit: UsageLimit
    let mode: DisplayMode
    let accountColor: AccountColor
    private var percent: Double? { mode.percent(used: limit.usedPercent) }
    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 10) {
                Text(limit.selectionTitle).foregroundStyle(.secondary).frame(minWidth: 33, maxWidth: 100, alignment: .leading).lineLimit(2)
                GeometryReader { geometry in
                    Capsule().fill(Color.primary.opacity(0.07))
                    if let percent {
                        Capsule().fill(accountColor.swiftUIColor.opacity(0.82))
                            .frame(width: geometry.size.width * percent / 100)
                    }
                }.frame(height: 4).accessibilityHidden(true)
                Text(QuotaPercent.text(percent))
                    .monospacedDigit().frame(width: 38, alignment: .trailing)
            }.font(.system(size: 11))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(limit.label), \(mode.shortTitle) \(QuotaPercent.text(percent, spoken: true))")
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text(Self.resetText(for: limit, now: context.date)).font(.system(size: 10)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .help(limit.resetHelp(now: context.date))
                    .accessibilityHint(limit.resetHelp(now: context.date))
            }
        }
    }
    static func resetText(for limit: UsageLimit, now: Date) -> String {
        guard let reset = limit.resetsAt else { return "초기화 시간 미제공" }
        let seconds = reset.timeIntervalSince(now)
        guard seconds > 0 else { return "초기화 예정 시각 지남 · 재조회 필요" }
        let minutes = max(1, Int(ceil(seconds / 60)))
        if minutes >= 1440 { return "초기화까지 \(minutes / 1440)일 \((minutes % 1440) / 60)시간" }
        if minutes >= 60 { return "초기화까지 \(minutes / 60)시간 \(minutes % 60)분" }
        return "초기화까지 \(minutes)분"
    }
}

enum SettingsSection: String {
    case general, accounts, display
}

// Keep explicit setter closures in these bindings. Passing method references
// directly can crash the Swift 6.2/6.3 compiler on Intel Macs.
private struct MenuBarPreview: NSViewRepresentable {
    let title: NSAttributedString
    func makeNSView(context: Context) -> NSTextField {
        NSTextField(labelWithAttributedString: title)
    }
    func updateNSView(_ field: NSTextField, context: Context) {
        field.attributedStringValue = title
        field.invalidateIntrinsicContentSize()
    }
}

struct SettingsView: View {
    @ObservedObject var shortcuts: SummaryShortcutController
    @ObservedObject var store: UsageStore
    @ObservedObject var loginLaunch: LoginLaunchController
    @ObservedObject var usageNotifications: UsageNotificationController
    let manageAccounts: () -> Void
    let diagnoseConnections: () -> Void
    @ViewState<SettingsSection> private var selection: SettingsSection

    init(store: UsageStore, shortcuts: SummaryShortcutController, loginLaunch: LoginLaunchController, usageNotifications: UsageNotificationController, manageAccounts: @escaping () -> Void, diagnoseConnections: @escaping () -> Void,
         initialSection: SettingsSection = .general) {
        self.store = store
        self.shortcuts = shortcuts
        self.loginLaunch = loginLaunch
        self.usageNotifications = usageNotifications
        self.diagnoseConnections = diagnoseConnections
        self.manageAccounts = manageAccounts
        _selection = ViewState(wrappedValue: initialSection)
    }

    var body: some View {
        TabView(selection: $selection) {
            generalSettings
                .tabItem { Label("일반", systemImage: "gearshape") }.tag(SettingsSection.general)
            accountSettings
                .tabItem { Label("계정", systemImage: "person.2") }.tag(SettingsSection.accounts)
            displaySettings
                .tabItem { Label("메뉴바 표시", systemImage: "menubar.rectangle") }.tag(SettingsSection.display)
        }
        .padding(20)
        .frame(width: 520, height: 580)
        .onAppear { loginLaunch.refresh() }
        .task { await usageNotifications.refresh() }
    }

    private var generalSettings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heading("일반", detail: "앱 실행·알림·사용량 갱신을 관리합니다.")
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("로그인 시 자동 실행", isOn: Binding(get: { loginLaunch.isEnabled }, set: { loginLaunch.setEnabled($0) }))
                            .toggleStyle(.switch).disabled(!loginLaunch.canChange)
                            .accessibilityIdentifier("launch-at-login")
                        Text(loginLaunch.errorMessage ?? loginLaunch.message)
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        if loginLaunch.canOpenSettings {
                            Button("시스템 로그인 항목 열기") { loginLaunch.openSettings() }.controlSize(.small)
                        }
                    }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("잔여 한도 부족 알림", isOn: Binding(get: { usageNotifications.enabled }, set: { value in
                            Task { await usageNotifications.setEnabled(value) }
                        })).toggleStyle(.switch).disabled(!usageNotifications.canChange || usageNotifications.busy)
                        HStack {
                            Picker("알림 시점", selection: Binding(get: { usageNotifications.threshold }, set: { usageNotifications.setThreshold($0) })) {
                                ForEach(UsageNotificationController.thresholds, id: \.self) { Text("잔여 \($0)% 이하").tag($0) }
                            }.frame(maxWidth: 270).disabled(!usageNotifications.enabled)
                            Spacer()
                            Button("테스트 알림") { Task { await usageNotifications.test() } }
                                .disabled(!usageNotifications.canTest).controlSize(.small)
                        }
                        Divider()
                        Toggle("한도 초기화 알림", isOn: Binding(get: { usageNotifications.resetEnabled }, set: { value in
                            Task { await usageNotifications.setResetEnabled(value) }
                        })).toggleStyle(.switch).disabled(!usageNotifications.canChange || usageNotifications.busy)
                        Text("정상 조회에서 새 주기와 잔여량 회복이 함께 확인되면 알립니다. 첫 조회와 초기화 시각이 없는 구간은 제외합니다.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Text(usageNotifications.message).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("한 번에 여러 구간이 해당되면 계정별로 알림을 하나만 보냅니다. 잔여량이 적은 구간부터 표시하며 이메일은 숨깁니다.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("사용량 자동 갱신", systemImage: "arrow.clockwise").font(.headline)
                        Text("Codex는 60초마다, Claude는 상태줄에 새 값이 오면 갱신합니다. 절전 중에는 쉽니다.")
                        Text("조회에 실패해도 마지막 정상값을 유지합니다.")
                    }.font(.callout).foregroundStyle(.secondary)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                }
                if store.isDemo {
                    Text("미리보기 · 샘플 계정과 임시 설정을 사용합니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(20)
        }
    }

    private var accountSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                heading("계정", detail: "이름·아이콘·색상과 표시 순서를 설정합니다.")
                Spacer(minLength: 8)
                if !store.isDemo { Button("계정 추가·관리", action: manageAccounts).controlSize(.small) }
            }
            HStack {
                Text("계정별 메뉴바 표시와 한도 구간을 선택하세요.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(action: diagnoseConnections) { Label("연결 상태 진단", systemImage: "stethoscope") }
                    .controlSize(.small)
            }
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(store.orderedAccounts) { account in
                        AccountView(store: store, account: account, showEmailAlways: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    }
                    if store.accounts.isEmpty {
                        Text("연결된 계정이 없습니다. 계정 추가·관리에서 연결할 계정을 선택하세요.")
                            .font(.callout).foregroundStyle(.secondary).padding(.vertical, 24)
                    }
                }.padding(1)
            }
            Text("Claude는 이메일 없이 최근 세션 한 개만 표시합니다. 로그인·연결 해제는 계정 추가·관리에서 진행하세요.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(20)
    }

    private var displaySettings: some View {
        let style = store.preferences.menuBarStyle
        let resolved = style == .automatic ? shortcuts.automaticStyle : style
        let summaries = store.menuBarSummaries
        let title = MenuBarTitle.make(summaries, showNames: store.preferences.showMenuBarNames,
                                      isDemo: false, maxWidth: 350, style: resolved)
        return ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                HStack {
                    Text("표시 방식").font(.headline)
                    Spacer()
                    if style == .automatic {
                        Text("현재 " + resolved.title).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Picker("표시 방식", selection: Binding(get: { store.preferences.menuBarStyle }, set: { store.setMenuBarStyle($0) })) {
                    ForEach(MenuBarStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                VStack(spacing: 7) {
                    MenuBarPreview(title: title)
                        .fixedSize().frame(maxWidth: .infinity).frame(height: 36)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("메뉴바 미리보기")
                    Text(styleHint(style)).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                if style == .characters {
                    ForEach(store.orderedAccounts) { account in
                        characterRow(account)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        Text("표시할 계정")
                        Spacer()
                        Picker("표시할 계정", selection: Binding(get: { store.preferences.menuBarMode }, set: { store.setMenuBarMode($0) })) {
                            ForEach(MenuBarMode.allCases, id: \.self) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().frame(width: 240, alignment: .trailing)
                    }
                    HStack {
                        Text("퍼센트 기준")
                        Spacer()
                        Picker("퍼센트 기준", selection: Binding(get: { store.preferences.mode }, set: { store.setMode($0) })) {
                            ForEach(DisplayMode.allCases, id: \.self) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().frame(width: 240, alignment: .trailing)
                    }
                    HStack {
                        Text("계정 이름 표시")
                        Spacer()
                        Toggle("계정 이름 표시", isOn: Binding(get: { store.preferences.showMenuBarNames }, set: { store.setShowMenuBarNames($0) }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    Text("끄면 일반 표시와 도움말, 음성 안내에서 이름과 이메일을 숨깁니다.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("요약 열기 단축키")
                        Spacer()
                        Picker("요약 열기 단축키", selection: Binding(get: { store.preferences.summaryShortcut }, set: { store.setSummaryShortcut($0) })) {
                            ForEach(SummaryShortcut.allCases, id: \.self) { Text($0.title).tag($0) }
                        }.labelsHidden().frame(width: 120, alignment: .trailing)
                    }
                    Text(shortcuts.failed ? "단축키를 등록할 수 없습니다. 다른 조합을 선택하세요." :
                         "메뉴바가 가려져도 포인터가 있는 화면에서 요약을 열고 닫습니다.")
                        .font(.caption).foregroundStyle(shortcuts.failed ? Color.orange : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.padding(20)
        }
    }

    private func characterRow(_ account: UsageAccount) -> some View {
        HStack {
            Text(store.name(for: account)).lineLimit(1).truncationMode(.middle)
            Spacer()
            ForEach(BuddyCharacter.allCases, id: \.self) { character in
                let selected = store.character(for: account.id) == character
                Button {
                    store.setCharacter(character, for: account.id)
                } label: {
                    HStack(spacing: 4) {
                        BuddyLevel(character: character, background: store.color(for: account.id).nsColor.cgColor, value: 100)
                            .frame(width: 22, height: 22)
                        Text(character.title).font(.caption)
                    }
                    .padding(5)
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(store.name(for: account)) \(character.title)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func styleHint(_ style: MenuBarStyle) -> String {
        switch style {
        case .automatic: "내장 화면과 폭이 좁은 화면에서는 컴팩트로, 넓은 외부 화면에서는 일반으로 표시합니다."
        case .regular: "아이콘과 퍼센트를 표시합니다. 공간이 좁으면 이름부터 생략하고 나머지 계정은 +숫자로 묶습니다."
        case .compact: "계정 아이콘과 숫자만 표시합니다. 1% 미만은 <1로 표시합니다."
        case .characters: "계정 색상 위에 노란색으로 선택한 비율을 채웁니다. 가운데 선은 값이 없다는 뜻입니다."
        case .rings: "계정 색상으로 비율을 표시합니다. 가운데 선은 값이 없다는 뜻입니다. 마우스를 올리면 수치를 볼 수 있습니다."
        }
    }

    private func heading(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.title3.bold())
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
    }
}
