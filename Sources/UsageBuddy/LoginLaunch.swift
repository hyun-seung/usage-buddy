import Foundation
import Combine
import ServiceManagement

enum LoginLaunchState: Equatable {
    case off, enabled, requiresApproval, notFound, unavailable
    var registered: Bool { self == .enabled || self == .requiresApproval }
    var message: String {
        switch self {
        case .off: "꺼짐 · 로그인 후 직접 실행합니다"
        case .enabled: "켜짐 · 다음 macOS 로그인부터 자동 실행합니다"
        case .requiresApproval: "등록됨 · 시스템 설정의 로그인 항목에서 허용이 필요합니다"
        case .notFound: "macOS가 앱을 찾지 못했습니다. 앱 위치와 서명을 확인해주세요"
        case .unavailable: "이 환경에서는 로그인 자동 실행을 설정할 수 없습니다"
        }
    }
}

@MainActor
protocol LoginLaunchService: AnyObject {
    var state: LoginLaunchState { get }
    func register() throws
    func unregister() throws
    func openSettings()
}

@MainActor
final class SystemLoginLaunchService: LoginLaunchService {
    var state: LoginLaunchState {
        guard #available(macOS 13, *) else { return .unavailable }
        switch SMAppService.mainApp.status {
        case .notRegistered: return .off
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notFound: return .notFound
        @unknown default: return .unavailable
        }
    }
    func register() throws {
        if #available(macOS 13, *) { try SMAppService.mainApp.register() }
        else { throw CocoaError(.featureUnsupported) }
    }
    func unregister() throws {
        if #available(macOS 13, *) { try SMAppService.mainApp.unregister() }
        else { throw CocoaError(.featureUnsupported) }
    }
    func openSettings() {
        if #available(macOS 13, *) { SMAppService.openSystemSettingsLoginItems() }
    }
}

@MainActor
final class LoginLaunchController: ObservableObject {
    @Published private(set) var state: LoginLaunchState = .unavailable
    @Published private(set) var errorMessage: String?
    private let service: (any LoginLaunchService)?
    var canChange: Bool { service != nil && state != .unavailable }
    var isEnabled: Bool { state.registered }
    var canOpenSettings: Bool { service != nil && (state == .requiresApproval || state == .notFound || errorMessage != nil) }
    var message: String { service == nil ? "미리보기에서는 자동 실행 설정을 변경하지 않습니다" : state.message }

    init(service: (any LoginLaunchService)?) {
        self.service = service
        refresh()
    }
    func refresh() {
        let current = service?.state ?? .unavailable
        if current != state { errorMessage = nil }
        state = current
    }
    func setEnabled(_ enabled: Bool) {
        guard let service else { return }
        refresh()
        guard canChange else { return }
        errorMessage = nil
        if enabled == state.registered { return }
        do {
            if enabled { try service.register() }
            else { try service.unregister() }
            refresh()
            if enabled && !state.registered {
                errorMessage = "자동 실행 등록을 확인하지 못했습니다. 시스템 로그인 항목을 확인해주세요."
            } else if !enabled && state.registered {
                errorMessage = "자동 실행 해제를 확인하지 못했습니다. 시스템 로그인 항목을 확인해주세요."
            }
        } catch {
            refresh()
            if state.registered == enabled { return }
            // Do not expose native errors, bundle paths or account data in UI/logs.
            errorMessage = enabled
                ? "자동 실행을 등록하지 못했습니다. 앱 위치·서명과 시스템 로그인 항목을 확인해주세요."
                : "자동 실행을 해제하지 못했습니다. 시스템 로그인 항목을 확인해주세요."
        }
    }
    func openSettings() { service?.openSettings() }
}
