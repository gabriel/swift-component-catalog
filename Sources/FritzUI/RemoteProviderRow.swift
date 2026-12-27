import Foundation
import FritzChatUI
import FritzModelCore

struct RemoteProviderRow: Identifiable {
    let id: String
    let name: String
    let preset: AIProviderPreset?
    let toolProvider: RemoteToolProvider?
    let connection: ProviderConnection?
    let models: [ChatModelOption]
    let modelNames: String
    let latestRelease: String?
    let status: String

    init(tool: RemoteToolProvider) {
        id = "tool:\(tool.id)"
        name = tool.name
        preset = nil
        toolProvider = tool
        connection = nil
        models = []
        modelNames = tool.models
        latestRelease = nil
        status = tool.status
    }

    init(preset: AIProviderPreset, connection: ProviderConnection?, models: [ChatModelOption],
         discoveryErrors: [UUID: String], releaseDate: (String) -> String?) {
        id = connection?.id.uuidString ?? "provider:\(preset.id)"
        name = connection?.name ?? preset.displayName
        self.preset = preset
        toolProvider = nil
        self.connection = connection
        self.models = models
        modelNames = models.map(\.displayName).joined(separator: ", ")
        latestRelease = models.compactMap { releaseDate($0.modelID) }.max()
        status = connection.map {
            if discoveryErrors[$0.id] != nil { return "Needs Setup" }
            return preset == .amazonBedrockRuntime ? "Configured" : "Ready"
        } ?? "Setup Required"
    }
}

struct RemoteProviderSort: SortComparator {
    enum Column { case provider, models, released, status }

    let column: Column
    var order: SortOrder = .forward

    func compare(_ lhs: RemoteProviderRow, _ rhs: RemoteProviderRow) -> ComparisonResult {
        switch column {
        case .provider: compareValues(lhs.name, rhs.name, using: { $0.localizedStandardCompare($1) })
        case .models: compareValues(lhs.modelNames, rhs.modelNames, using: { $0.localizedStandardCompare($1) })
        case .released: compareValues(lhs.latestRelease, rhs.latestRelease)
        case .status: compareValues(lhs.status, rhs.status, using: { $0.localizedStandardCompare($1) })
        }
    }
}
