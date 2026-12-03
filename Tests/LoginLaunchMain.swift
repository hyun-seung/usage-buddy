import Foundation

@MainActor
final class FakeLoginLaunchService: LoginLaunchService {
    var state: LoginLaunchState = .off
    var registerState: LoginLaunchState = .enabled
    var registrationFails = false
    var removalFails = false
    var changesStateBeforeThrow = false
    var registerCalls = 0
    var unregisterCalls = 0
    var settingsCalls = 0
    func register() throws {
        registerCalls += 1
        if !registrationFails || changesStateBeforeThrow { state = registerState }
        if registrationFails { throw CocoaError(.featureUnsupported) }
    }
    func unregister() throws {
        unregisterCalls += 1
        if removalFails { throw CocoaError(.featureUnsupported) }
        state = .off
    }
    func openSettings() { settingsCalls += 1 }
}

@main
struct LoginLaunchTests {
    @MainActor
    static func main() {
        var count = 0
        func expect(_ condition: @autoclosure () -> Bool, _ name: String) {
            count += 1
            guard condition() else { print("FAIL: \(name)"); exit(EXIT_FAILURE) }
        }
        let service = FakeLoginLaunchService()
        let controller = LoginLaunchController(service: service)
        expect(!controller.isEnabled && service.registerCalls == 0, "opening settings never enables login launch")
        controller.setEnabled(true)
        expect(controller.isEnabled && controller.state == .enabled && service.registerCalls == 1, "enable uses real backend state")
        controller.setEnabled(true)
        expect(service.registerCalls == 1, "enable is idempotent")
        controller.setEnabled(false)
        expect(!controller.isEnabled && service.unregisterCalls == 1, "disable unregisters")
        controller.setEnabled(false)
        expect(service.unregisterCalls == 1, "disable is idempotent")
        service.registerState = .requiresApproval
        controller.setEnabled(true)
        expect(controller.state == .requiresApproval && controller.canOpenSettings && controller.isEnabled, "approval pending distinguished from enabled")
        expect(controller.message.contains("허용"), "pending approval explanation")
        controller.openSettings()
        expect(service.settingsCalls == 1, "settings opened only on explicit action")
        controller.setEnabled(false)
        expect(!controller.isEnabled, "cancel pending registration")
        service.registerState = .enabled
        service.registrationFails = true
        controller.setEnabled(true)
        expect(!controller.isEnabled && controller.errorMessage != nil, "register failure does not fake enabled")
        service.registrationFails = false
        controller.setEnabled(true)
        expect(controller.isEnabled && controller.errorMessage == nil, "retry after failure")
        service.removalFails = true
        controller.setEnabled(false)
        expect(controller.isEnabled && controller.errorMessage != nil, "unregister failure retains actual state")
        service.state = .off
        controller.refresh()
        expect(!controller.isEnabled && controller.errorMessage == nil, "external OS settings changes read back")
        service.registrationFails = true
        service.changesStateBeforeThrow = true
        service.registerState = .requiresApproval
        controller.setEnabled(true)
        expect(controller.state == .requiresApproval && controller.errorMessage == nil, "native denied error with pending approval shows OS state")
        service.state = .notFound
        controller.refresh()
        expect(!controller.isEnabled && controller.canOpenSettings, "service missing handled")
        service.state = .unavailable
        controller.refresh()
        let calls = service.registerCalls
        controller.setEnabled(true)
        expect(!controller.canChange && service.registerCalls == calls, "unavailable service not mutated")
        let preview = LoginLaunchController(service: nil)
        preview.setEnabled(true)
        expect(!preview.canChange && !preview.isEnabled && !preview.canOpenSettings, "preview cannot change system state")
        print("PASS: \(count) login launch checks (fake service; real login items unchanged)")
    }
}
