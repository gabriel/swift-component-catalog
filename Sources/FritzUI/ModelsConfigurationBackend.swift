import FritzModelCore
import Foundation
import Observation

public enum ModelsImportPolicy: String, CaseIterable {
    case skip, overwrite
}

/// Host persistence and networking. Configuration UI belongs to FritzUI.
@MainActor public protocol ModelsProviderStore: AnyObject, Observable {
    var connections: [ProviderConnection] { get }
    var catalog: [UUID: [DiscoveredAIModel]] { get }
    var discoveryErrors: [UUID: String] { get }
    var isLoading: Bool { get }
    var error: String? { get set }
    var recentIDs: [String] { get }
    var modelStorage: ModelStorage { get }
    var modelDownloads: ModelDownloads { get }
    var installedLocalModelIDs: Set<String> { get }
    var nativeModelCatalog: [NativeModelDescriptor] { get }
    func refresh() async
    func save(_ connection: ProviderConnection, key: String) async throws
    func remove(_ connection: ProviderConnection) async
    func importProviders(_ text: String, policy: ModelsImportPolicy) async throws
    func exportProviders(_ connections: [ProviderConnection], includeKeys: Bool) throws -> String
    func discoverModels(_ connection: ProviderConnection, key: String) async throws -> [DiscoveredAIModel]
    func modelEvents(category: AIModelCategory, modelID: String, install: Bool, directory: URL?,
                     requestID: String) -> AsyncThrowingStream<Data, Error>
    func cancelModelRequest(_ requestID: String)
}

public extension ModelsProviderStore {
    var installedLocalModelIDs: Set<String> { [] }
}

public struct ModelsRuntimeSession {
    public enum Status {
        case stopped, starting, running, stopping, failed
        public var title: String {
            switch self {
            case .stopped: "Stopped"
            case .starting: "Starting"
            case .running: "Running"
            case .stopping: "Stopping"
            case .failed: "Failed"
            }
        }
    }
    public var status: Status
    public var processID: Int32?
    public var address: String?
    public var error: String?
    public var loadProgress: Double?

    var displayTitle: String {
        status == .starting ? Self.startupTitle(loadProgress: loadProgress) : status.title
    }

    public static func startupTitle(loadProgress: Double?) -> String {
        LocalModelStatus.startupTitle(loadProgress: loadProgress)
    }

    public init(status: Status = .stopped, processID: Int32? = nil,
                address: String? = nil, error: String? = nil, loadProgress: Double? = nil) {
        self.status = status; self.processID = processID
        self.address = address; self.error = error; self.loadProgress = loadProgress
    }
}

/// Host process ownership stays outside the UI package.
@MainActor public protocol ModelsRuntimeStore: AnyObject, Observable {
    var installedIDs: Set<String> { get }
    var sessions: [String: ModelsRuntimeSession] { get }
    var service: ModelsRuntimeSession { get }
    var isLoading: Bool { get }
    var error: String? { get }
    func refresh() async
    func start(_ modelID: String)
    func stop(_ modelID: String)
}

public struct ModelsEditorSelection: Identifiable {
    public let id = UUID()
    public var connection: ProviderConnection?
    public var preset: AIProviderPreset?
    public init(connection: ProviderConnection? = nil, preset: AIProviderPreset? = nil) {
        self.connection = connection; self.preset = preset
    }
}

/// Additional actions for the Local Models and Remote Models windows. The
/// host controls which runtime, inventory, and credential store back them.
@MainActor public protocol ModelsCatalogStore: ModelsProviderStore, Sendable {
    var availableModels: [ChatModelOption] { get }
    var decisionModels: [ChatModelOption] { get }
    var modelIndex: RemoteModelIndex { get }
    var isRefreshingCatalog: Bool { get }
    func refreshCatalog() async -> String?
    var huggingFaceImport: HuggingFaceImport { get }
    func setupConnection(for model: ChatModelOption) -> ProviderConnection?
    func exportProvider(_ connection: ProviderConnection, format: ProviderConfigurationFormat, includeKey: Bool) throws -> String
    func installedDecisionModels() async throws -> Set<String>
    func refreshLocalInventory() async
    func lookupRepository(_ input: String) async throws -> HuggingFaceRepository
    func importEvents(for file: HuggingFaceRepository.File, in repository: HuggingFaceRepository,
                      requestID: String) -> AsyncThrowingStream<Data, Error>
    func isInstalledInOllama(_ modelID: String) async throws -> Bool
    func installInOllama(_ modelID: String, requestID: String,
                         progress: @MainActor (String?, Double?) -> Void) async throws
    func cancelOllamaInstallation(_ requestID: String)
}

@MainActor public protocol ModelsCatalogRuntime: ModelsRuntimeStore, Sendable {
    var hasCheckedInventory: Bool { get }
}

struct ModelTransferError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
