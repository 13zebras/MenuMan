import AppKit

@MainActor
protocol IconLocationCheck: IconCheck {
    func locationOfShownIcon(of bundleID: String) async -> IconLocationResult
}

enum IconLocationResult {
    case absent
    case unresolved
    case located(MenuItemLocation)
}

extension WorkspaceApps {
    @concurrent
    nonisolated func locationOfShownIcon(of bundleID: String) async -> IconLocationResult {
        var owner: NSRunningApplication?
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
            switch Self.showsIcon(app.processIdentifier) {
            case true:
                guard owner == nil else { return .unresolved }
                owner = app
            case false: continue
            case nil: return .unresolved
            }
        }
        guard let owner, !owner.isTerminated else { return .absent }
        guard let executable = owner.executableURL,
              let bundle = owner.bundleURL.flatMap(Bundle.init(url:)), let bundleExecutable = bundle.executableURL
        else { return .unresolved }
        return .located(.live(
            bundleID: bundleID, executable: executable, bundleExecutable: bundleExecutable,
            home: FileManager.default.homeDirectoryForCurrentUser,
        ))
    }
}

enum MenuItemLocation: Equatable {
    case bundle(String)
    case binary(URL)

    init?(_ value: Any) {
        guard let entry = value as? [String: [String: Any]], entry.count == 1 else { return nil }
        if let id = entry["bundle"]?["_0"] as? String {
            self = .bundle(id)
        } else if let binary = entry["adhocBinary"]?["_0"] as? [String: String],
                  let relative = binary["relative"], let url = URL(string: relative), url.isFileURL
        {
            self = .binary(url.standardizedFileURL)
        } else {
            return nil
        }
    }

    var record: [String: Any] {
        switch self {
        case let .bundle(id): ["bundle": ["_0": id]]
        case let .binary(url): ["adhocBinary": ["_0": ["relative": url.absoluteString]]]
        }
    }

    var binaryPath: String? {
        guard case let .binary(url) = self else { return nil }
        return url.path
    }

    /// A bundle outside the home folder uses its ID. A home folder app or a helper uses its own executable.
    static func live(bundleID: String, executable: URL, bundleExecutable: URL, home: URL) -> Self {
        let executable = executable.standardizedFileURL
        let homePath = home.standardizedFileURL.path
        if executable.path.hasPrefix(homePath + "/") || executable.path != bundleExecutable.standardizedFileURL.path {
            return .binary(executable)
        }
        return .bundle(bundleID)
    }
}
