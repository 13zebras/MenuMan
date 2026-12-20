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

    /// Saved once MenuMan has turned itself on, so that it never undoes a later choice.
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
        guard !defaults.bool(forKey: Self.wasSetUpKey) else { return }
        setOn(true)
        if error == nil { defaults.set(true, forKey: Self.wasSetUpKey) }
    }

    public func setOn(_ isOn: Bool) {
        error = nil
        do {
            if isOn {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            log.error("Start at login didn't change to \(isOn): \(error.localizedDescription, privacy: .public)")
            // macOS also refuses when the item is off in System Settings. `needsApproval` tells that.
            if service.status != .requiresApproval { self.error = error.localizedDescription }
        }
        refresh()
        log.notice("Start at login: \(self.isOn), needs approval: \(self.needsApproval)")
    }

    /// Reads the setting again. macOS doesn't report a change in System Settings.
    public func refresh() {
        status = service.status
    }
}
