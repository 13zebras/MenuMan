import Foundation
import Observation
import os
import ServiceManagement

/// What macOS does for a login item. Tests use a made-up one.
@MainActor
public protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

/// Whether macOS opens MenuMan at login. macOS keeps this setting, and it can change in System Settings too.
@MainActor
@Observable
public final class LoginItem {
    /// As of the last change here, or the last `refresh()`.
    public private(set) var status: SMAppService.Status
    /// Why the last change failed.
    public private(set) var error: String?

    /// Saved after the first change that worked, so that `setUp()` never undoes a later choice.
    private static let wasSetUpKey = "startAtLoginWasSetUp"

    @ObservationIgnored private let service: any LoginItemService
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "MenuMan", category: "login-item",
    )

    public init(service: any LoginItemService, defaults: UserDefaults) {
        self.service = service
        self.defaults = defaults
        status = service.status
    }

    public var isOn: Bool { status == .enabled }

    /// Turned off in System Settings, and only the user can turn it on there.
    public var needsApproval: Bool { status == .requiresApproval }

    /// On is the default, so this turns it on at MenuMan's first launch.
    public func setUp() {
        if !defaults.bool(forKey: Self.wasSetUpKey) { setOn(true) }
    }

    public func setOn(_ isOn: Bool) {
        var failure: any Error?
        do {
            if isOn {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            failure = error
        }
        refresh()
        // macOS also throws when the item already is as asked, or is off in System Settings. `needsApproval` tells
        // that.
        if let failure, self.isOn != isOn, !needsApproval {
            error = failure.localizedDescription
            log.error("Start at login didn't change to \(isOn): \(failure.localizedDescription, privacy: .public)")
        } else {
            error = nil
            defaults.set(true, forKey: Self.wasSetUpKey)
        }
        log.notice("Start at login: \(self.isOn), needs approval: \(self.needsApproval)")
    }

    /// Reads the setting again. macOS doesn't report a change in System Settings.
    public func refresh() {
        let current = service.status
        guard current != status else { return }
        status = current
        error = nil
    }
}
