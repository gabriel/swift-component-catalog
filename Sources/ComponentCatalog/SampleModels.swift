import Foundation
import FritzModelCore
import FritzUI

enum DemoError: LocalizedError {
    case transfer, download, service

    var errorDescription: String? {
        switch self {
        case .transfer: "The demo keeps provider data in memory. File transfers are unavailable."
        case .download: "The sample download was interrupted. Turn off Simulate Failure and try again."
        case .service: "The sample service is offline."
        }
    }
}

/// The catalog never instantiates a provider client, launches a service or stores a credential.
@MainActor @Observable
final class SampleModels: ModelsCatalogStore, ModelsCatalogRuntime {
    enum Scenario: String, CaseIterable {
        case populated = "Populated", loading = "Loading", empty = "Empty", failure = "Error"
    }

    let modelIndex = RemoteModelIndex.bundled
    let modelDownloads = ModelDownloads()
    let huggingFaceImport = HuggingFaceImport()
    let hardware = LocalModelHardware(memoryGB: 32, appleSilicon: true)
    private(set) var nativeModelCatalog = NativeModelDescriptor.catalog + NativeModelDescriptor.decisionCatalog
    private var saved: [ProviderConnection] = [
        .init(name: "Planning", provider: .openAI, modelID: "grove"),
        .init(name: "Writing", provider: .anthropic, modelID: "dawn"),
        .init(name: "Desktop", provider: .ollama, modelID: "coast"),
    ]
    private var folder = "/Sample/Models"
    private var ollamaIDs = Set<String>()
    @ObservationIgnored private var requests: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var ollamaRequests = Set<String>()
    var scenario = Scenario.populated {
        didSet { error = scenario == .failure ? DemoError.service.localizedDescription : nil }
    }
    var failDownloads = false
    var error: String?
    private var discovered: [UUID: [DiscoveredAIModel]] = [:]
    var catalog: [UUID: [DiscoveredAIModel]] { isLoading ? [:] : discovered }
    private(set) var installedIDs = Set<String>()
    private(set) var sessions: [String: ModelsRuntimeSession] = [:]
    var service = ModelsRuntimeSession(status: .running)
    var isLoading: Bool { scenario == .loading }
    var hasCheckedInventory: Bool { !isLoading }
    var connections: [ProviderConnection] {
        switch scenario {
        case .populated, .loading: saved
        case .empty, .failure: []
        }
    }
    var installedLocalModelIDs: Set<String> { installedIDs }
    var discoveryErrors: [UUID: String] { [:] }
    var recentIDs: [String] { [] }
    private let remoteModels = RemoteModelIndex.bundled.chatModels
    private let remoteDecisions = AIProviderKind.allCases.compactMap { provider -> ChatModelOption? in
        guard let model = provider.decisionModel else { return nil }
        return ChatModelOption(id: "decision:\(provider.id)", displayName: model.displayName,
                               provider: provider, modelID: model.id)
    }

    // A catalog entry can be available for setup before it has a saved connection.
    var availableModels: [ChatModelOption] {
        let configured = connections.flatMap { connection in
            (catalog[connection.id] ?? []).map { ChatModelOption(connection: connection, model: $0) }
        }
        let builtIn = nativeModelCatalog.map { model in
            ChatModelOption(id: "local:\(model.id)", displayName: model.name,
                            provider: model.category == .llm ? .fritz : .ollaya, modelID: model.id, context: model.context)
        }
        let configuredKeys = Set(configured.map(\.usageKey))
        return configured + (builtIn + remoteModels + remoteDecisions).filter { !configuredKeys.contains($0.usageKey) }
    }

    var decisionModels: [ChatModelOption] { availableModels.filter { $0.category == .decision } }

    init() {
        huggingFaceImport.query = "sample/coast-gguf"
        for connection in saved { discovered[connection.id] = fixtures(for: connection) }
        if let first = nativeModelCatalog.first(where: { !$0.isArchived && $0.category == .llm }) {
            installedIDs.insert(first.id)
            start(first.id)
        }
    }

    private func fixtures(for connection: ProviderConnection) -> [DiscoveredAIModel] {
        if connection.provider.isNative {
            return nativeModelCatalog.filter { $0.id == connection.modelID }.map(\.model)
        }
        let id = connection.modelID.isEmpty ? "grove" : connection.modelID
        return [.init(id: id, displayName: id.capitalized)]
    }

    private(set) var isRefreshingCatalog = false

    func refreshCatalog() async -> String? {
        isRefreshingCatalog = true
        defer { isRefreshingCatalog = false }
        do { try await Task.sleep(for: .milliseconds(600)) } catch { return nil }
        return error
    }

    func refresh() async {}
    func refreshLocalInventory() async {}
    func installedDecisionModels() async throws -> Set<String> {
        Set(nativeModelCatalog.filter { $0.category == .decision }.map(\.id)).intersection(installedIDs)
    }

    func setupConnection(for model: ChatModelOption) -> ProviderConnection? {
        saved.first { connection in
            connection.id == model.connectionID
                || (connection.provider == model.provider && connection.modelID == model.modelID)
        }
    }

    func save(_ connection: ProviderConnection, key: String) async throws {
        saved.removeAll { $0.id == connection.id }
        saved.append(connection)
        discovered[connection.id] = fixtures(for: connection)
        scenario = .populated
    }

    func remove(_ connection: ProviderConnection) async {
        saved.removeAll { $0.id == connection.id }
        discovered[connection.id] = nil
    }

    func discoverModels(_ connection: ProviderConnection, key: String) async throws -> [DiscoveredAIModel] {
        if scenario == .failure { throw DemoError.service }
        return fixtures(for: connection)
    }

    func importProviders(_ text: String, policy: ModelsImportPolicy) async throws { throw DemoError.transfer }
    func exportProviders(_ connections: [ProviderConnection], includeKeys: Bool) throws -> String { throw DemoError.transfer }
    func exportProvider(_ connection: ProviderConnection, format: ProviderConfigurationFormat,
                        includeKey: Bool) throws -> String { throw DemoError.transfer }

    func start(_ modelID: String) {
        guard installedIDs.contains(modelID) else { return }
        sessions[modelID] = .init(status: .running)
    }

    func stop(_ modelID: String) { sessions[modelID] = .init(status: .stopped) }

    @ObservationIgnored lazy var modelStorage = ModelStorage(events: { [weak self] _, parameters, _ in
        AsyncThrowingStream { stream in
            guard let self else { stream.finish(throwing: CancellationError()); return }
            if let directory = parameters["directory"] as? String { self.folder = directory }
            let contents = self.nativeModelCatalog.filter { self.installedIDs.contains($0.id) }
            let result: [String: Any] = ["directory": self.folder, "modelCount": contents.count,
                                          "bytes": contents.reduce(UInt64(0)) { $0 + $1.size }]
            do {
                stream.yield(try JSONSerialization.data(withJSONObject: ["type": "result", "result": result]))
                stream.finish()
            } catch { stream.finish(throwing: error) }
        }
    }, cancel: { _ in })

    func modelEvents(category: AIModelCategory, modelID: String, install: Bool, directory: URL?,
                     requestID: String) -> AsyncThrowingStream<Data, Error> {
        events(modelID: modelID, install: install, requestID: requestID)
    }

    private func events(modelID: String, install: Bool, requestID: String,
                        imported: NativeModelDescriptor? = nil) -> AsyncThrowingStream<Data, Error> {
        let (stream, output) = AsyncThrowingStream<Data, Error>.makeStream()
        let task = Task { @MainActor [weak self] in
            guard let self else { output.finish(throwing: CancellationError()); return }
            defer { requests[requestID] = nil }
            do {
                let result: [String: Any]
                if install {
                    for step in 1...20 {
                        try await Task.sleep(for: .milliseconds(140))
                        if failDownloads && step == 6 { throw DemoError.download }
                        output.yield(try JSONSerialization.data(withJSONObject: [
                            "type": "progress", "status": "downloading",
                            "downloaded": step * 50_000_000, "total": 1_000_000_000,
                        ]))
                    }
                    try Task.checkCancellation()
                    installedIDs.insert(modelID)
                    if let imported, !nativeModelCatalog.contains(where: { $0.id == modelID }) {
                        nativeModelCatalog.append(imported)
                    }
                    result = ["modelId": modelID, "installed": true]
                } else {
                    let entry: [String: Any] = ["id": modelID, "installed": installedIDs.contains(modelID),
                                                 "directory": folder]
                    result = ["models": [entry]]
                }
                output.yield(try JSONSerialization.data(withJSONObject: ["type": "result", "result": result]))
                output.finish()
            } catch { output.finish(throwing: error) }
        }
        requests[requestID] = task
        output.onTermination = { _ in task.cancel() }
        return stream
    }

    func cancelModelRequest(_ requestID: String) { requests[requestID]?.cancel() }

    func lookupRepository(_ input: String) async throws -> HuggingFaceRepository {
        try await Task.sleep(for: .milliseconds(350))
        if failDownloads { throw DemoError.download }
        let response: [String: Any] = [
            "repository": input, "url": "https://example.org/models", "revision": "example",
            "files": [
                ["path": "Coast-Q4.gguf", "size": 2_400_000_000, "id": "coast-q4"],
                ["path": "Coast-Q8.gguf", "size": 4_400_000_000, "id": "coast-q8"],
            ],
        ]
        return try JSONDecoder().decode(HuggingFaceRepository.self, from: JSONSerialization.data(withJSONObject: response))
    }

    func importEvents(for file: HuggingFaceRepository.File, in repository: HuggingFaceRepository,
                      requestID: String) -> AsyncThrowingStream<Data, Error> {
        let model = NativeModelDescriptor(id: file.id, name: file.path, size: file.size, memoryGB: 8, licenseURL: repository.url)
        return events(modelID: file.id, install: true, requestID: requestID, imported: model)
    }

    func isInstalledInOllama(_ modelID: String) async throws -> Bool { ollamaIDs.contains(modelID) }

    func installInOllama(_ modelID: String, requestID: String,
                         progress: @MainActor (String?, Double?) -> Void) async throws {
        ollamaRequests.insert(requestID)
        defer { ollamaRequests.remove(requestID) }
        for step in 1...20 {
            try await Task.sleep(for: .milliseconds(140))
            guard ollamaRequests.contains(requestID) else { throw CancellationError() }
            if failDownloads && step == 6 { throw DemoError.download }
            progress("Downloading", Double(step) / 20)
        }
        ollamaIDs.insert(modelID)
    }

    func cancelOllamaInstallation(_ requestID: String) { ollamaRequests.remove(requestID) }
}
