/// Which apps a user runs is private, and a log message is open to every local diagnostic tool. So only a DEV build
/// logs bundle IDs, for the experiments in the VMs. A Release build logs how many there are.
enum LogDetail {
    #if DEBUG
        static let namesApps = true
    #else
        static let namesApps = false
    #endif

    /// The text is safe to log as public.
    static func text(_ apps: some Collection, namesApps: Bool = namesApps) -> String {
        namesApps ? "\(apps)" : "\(apps.count)"
    }
}
