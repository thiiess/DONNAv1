import Foundation

/// Unit tests are hosted by the real app. While they run, the app must not touch the
/// user's database, notifications or the „already shown today" markers.
enum TestEnvironment {
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
        || NSClassFromString("XCTestCase") != nil

    /// See DemoData. Always false in release builds.
    static let isDemo: Bool = {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "donna_demo")
        #else
        false
        #endif
    }()

    /// Nothing outside the app's memory may change.
    static var isIsolated: Bool { isRunningTests || isDemo }
}
