import Foundation

/// The host owns the executable, credentials, and connection test.
@MainActor public protocol MCPSettingsConnection {
    var executableURL: URL { get }
    func configuration() throws -> String
    func test() async throws
}
