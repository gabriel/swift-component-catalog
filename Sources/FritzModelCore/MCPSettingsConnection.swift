import Foundation

/// The host owns the executable, credentials, and connection test.
@MainActor public protocol MCPSettingsConnection {
    var isAvailable: Bool { get }
    var executableURL: URL { get }
    func configuration() throws -> String
    func test() async throws
}

public extension MCPSettingsConnection {
    var isAvailable: Bool { FileManager.default.isExecutableFile(atPath: executableURL.path) }
}
