import FormsUI
import FritzChatCore
import FritzModelCore
import FritzUI
import SwiftUI

struct ProviderConnectionExample: View {
    @State private var endpoint = "https://models.example.invalid/v1"
    @State private var sampleKey = "example"
    @State private var revealed = false
    @State private var refreshing = false
    @State private var simulateFailure = false
    @State private var count = 2
    @State private var error: String?

    private var presentation: ProviderConnectionPresentation {
        .init(baseURLTitle: "Base URL", baseURLPrompt: "Sample endpoint",
              baseURLHelp: "Offline example. No requests are sent.",
              apiKeyTitle: "Sample API key", apiKeyHelp: "Use sample values only.",
              hasStoredAPIKey: false, isAPIKeyVisible: revealed,
              apiKeyVisibilityButtonTitle: revealed ? "Hide sample key" : "Show sample key",
              canToggleAPIKeyVisibility: true, modelCount: count, isDiscovering: refreshing)
    }

    var body: some View {
        GroupedForm {
            Section {
                FormToggle("Simulate discovery failure", isOn: $simulateFailure)
                    .disabled(refreshing)
            } header: {
                Text("Offline provider")
            } footer: {
                Text("Use sample values only. This example keeps edits in memory.")
            }
            ProviderConnectionSection(baseURL: $endpoint, apiKey: $sampleKey, presentation: presentation,
                                      toggleAPIKeyVisibility: { revealed.toggle() },
                                      refresh: { error = nil; refreshing = true }) {
                if let error {
                    ConnectionFeedback(appName: "Component Catalog", issue: .failure(error))
                }
            }
        }
        .task(id: refreshing) {
            guard refreshing else { return }
            do { try await Task.sleep(for: .milliseconds(850)) } catch { return }
            if simulateFailure {
                error = "Couldn’t reach the sample provider."
            } else if endpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sampleKey.isEmpty {
                error = "Enter a sample URL and key."
            }
            count = error == nil ? SamplePicker.models.count : 0
            refreshing = false
        }
    }
}

struct ProvidersExample: View {
    @Bindable var models: SampleModels

    var body: some View {
        VStack(spacing: 12) {
            Picker("Sample data", selection: $models.scenario) {
                ForEach(SampleModels.Scenario.allCases, id: \.self) { state in
                    Text(state.rawValue).tag(state)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .padding(.top, 20)
            Text("Offline demo · Use sample values only.").foregroundStyle(.secondary)
            ModelsConfigurationScreen(store: models, runtime: models)
                .id(models.scenario)
        }
    }
}

struct CatalogsExample: View {
    let models: SampleModels
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ExampleColumn {
            Label("Local Models", systemImage: "cpu").font(.title2)
            ExampleValue("Catalog entries", value: "\(models.nativeModelCatalog.count)")
            ExampleValue("Installed", value: "\(models.installedIDs.count)")
            FritzButton("Open Local Models") { openWindow(id: "local-models") }
            Divider()
            Label("Remote Models", systemImage: "cloud").font(.title2)
            ForEach(models.connections) { connection in
                ExampleValue(connection.provider.name, value: connection.name)
            }
            FritzButton("Open Remote Models") { openWindow(id: "remote-models") }
            Divider()
            Text("Sample connections · Simulated downloads").foregroundStyle(.secondary)
        }
    }
}

struct DownloadsExample: View {
    enum Stage: String, CaseIterable {
        case ready = "Available", verifying = "Checking", progress = "Downloading", installed = "Installed", failed = "Error"

        var state: LocalModelInstallState {
            switch self {
            case .ready: .available
            case .verifying: .checking
            case .progress: .downloading(downloaded: 650_000_000, total: 1_000_000_000, bytesPerSecond: 18_000_000)
            case .installed: .installed
            case .failed: .failed("The sample download was interrupted.")
            }
        }
    }

    @Bindable var models: SampleModels
    @State private var stage = Stage.progress
    @State private var modelID = ""
    @State private var showingSetup = false
    @State private var showingDownloads = false
    private var choices: [NativeModelDescriptor] {
        models.nativeModelCatalog.filter { $0.category == .llm && !$0.isArchived }
    }
    private var current: NativeModelDescriptor? { choices.first { $0.id == modelID } ?? choices.first }

    var body: some View {
        ExampleColumn {
            Picker("Preview", selection: $stage) {
                ForEach(Stage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.menu)
            GroupedForm {
                LocalModelInstallSection(modelID: $modelID, models: choices.map { model in
                    .init(id: model.id, name: model.name, downloadSummary: model.downloadSummary, memoryGB: model.memoryGB)
                }, state: stage.state, memoryGB: models.hardware.memoryGB, appleSilicon: true) { error in
                    Text(error).foregroundStyle(FritzStatusColor.failure)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            FritzButton("Preview Setup…") { showingSetup = true }
            Divider()
            Toggle("Simulate Failure", isOn: $models.failDownloads)
            FritzButton("Download Models…", isPrimary: true) { showingDownloads = true }
            Text("Downloads use simulated data. No files are saved.").foregroundStyle(.secondary)
        }
        .onAppear { modelID = choices.first { !models.installedIDs.contains($0.id) }?.id ?? current?.id ?? "" }
        .sheet(isPresented: $showingDownloads) {
            ModelsDownloadSheet(store: models, hardware: models.hardware, modelID: modelID, category: .llm)
        }
        .sheet(isPresented: $showingSetup) {
            if let current {
                LocalModelSetupDialog(
                    model: current, guidance: .lookup(.adapter(.fritz), modelID: current.id), state: stage.state,
                    memoryGB: models.hardware.memoryGB, installedDirectory: URL(filePath: "/Sample/Models"),
                    primaryActionTitle: stage == .installed ? "Use Model" : "Download", canSubmit: stage != .verifying,
                    isDownloading: stage == .progress, close: { showingSetup = false },
                    stopDownload: { stage = .ready }, submit: {
                        if stage == .installed { showingSetup = false } else { stage = .progress }
                    }
                ) {
                    ModelStorageDestination(storage: models.modelStorage)
                }
                .task(id: stage) {
                    guard stage == .progress || stage == .verifying else { return }
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                    stage = models.failDownloads ? .failed : .installed
                }
            }
        }
    }
}

struct StorageExample: View {
    @Bindable var models: SampleModels
    @State private var importing = false

    var body: some View {
        ExampleColumn {
            Text("Model storage").font(.headline)
            ModelStorageDestination(storage: models.modelStorage)
            if let info = models.modelStorage.info {
                ExampleValue("Sample models", value: "\(info.modelCount)")
                ExampleValue("Storage used", value: ByteCountFormatter.string(fromByteCount: Int64(clamping: info.bytes),
                                                                                countStyle: .file))
            }
            Divider()
            Toggle("Simulate Failure", isOn: $models.failDownloads)
            FritzButton("Import from Hugging Face…") { importing = true }
            Text("The sample repository contains two GGUF files. Storage changes stay in memory.")
                .foregroundStyle(.secondary)
        }
        .sheet(isPresented: $importing, onDismiss: { Task { await models.modelStorage.refresh() } }) {
            HuggingFaceImportSheet(store: models)
        }
    }
}

struct SessionsExample: View {
    let models: SampleModels
    @State private var selected: NativeModelDescriptor?
    @State private var empty = false
    @Environment(\.openWindow) private var openWindow

    private var installed: [NativeModelDescriptor] {
        empty ? [] : models.nativeModelCatalog.filter { models.installedIDs.contains($0.id) }
    }

    private var running: [LocalModelStatus] {
        installed.compactMap { model in
            guard models.sessions[model.id]?.status == .running else { return nil }
            return LocalModelStatus(id: model.id, name: model.name, phase: .running)
        }
    }

    private var sessions: [LocalModelSessionItem<String>] {
        installed.map { model in
            let session = models.sessions[model.id] ?? .init()
            return .init(id: model.id, modelID: model.id, modelName: model.name, scope: "Sample workspace",
                         processID: nil, isRunning: session.status == .running, isResponding: false, canStart: true,
                         status: session.status.title, errorMessage: session.error)
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Toggle("Empty list", isOn: $empty)
                Spacer()
                if let first = installed.first {
                    ChatLocalModelButton(status: models.sessions[first.id]?.status == .running ? .running : .stopped,
                                         modelName: first.name) { selected = first }
                }
                ModelStatusButton(models: running, chatModel: running.first, openLocalModels: openLocal) { status in
                    selected = installed.first { $0.id == status.id }
                }
            }
            .padding(.horizontal, 20)
            Divider()
            LocalModelSessionsView(sessions: sessions, start: models.start, stop: models.stop,
                                   restart: { models.stop($0); models.start($0) },
                                   emptyDescription: "No sample models are installed.",
                                   listBackground: FritzWindowStyle.contentBackground, download: openLocal)
        }
        .padding(.top, 20)
        .sheet(item: $selected) { model in
            LocalModelStatusSheet(store: models, runtime: models, modelID: model.id, name: model.name,
                                  activeModel: { running.first { $0.id == model.id } },
                                  canStopChats: { false }, stopChats: {})
        }
    }

    private func openLocal() { openWindow(id: "local-models") }
}

struct OllamaExample: View {
    @Bindable var models: SampleModels
    @State private var selected = "coast"
    @State private var connected = true
    @State private var request: String?
    @State private var progress: Double?
    @State private var error: String?
    @State private var installed = Set<String>()
    @State private var status = "Sample connection"

    var body: some View {
        ExampleColumn(minimumWidth: 600) {
            HStack {
                Toggle("Connected", isOn: $connected)
                Toggle("Simulate Failure", isOn: $models.failDownloads)
            }
            .disabled(request != nil)
            OllamaModelsView(
                selectedModel: $selected, models: [.init(id: "coast", name: "Coast 4B"), .init(id: "summit", name: "Summit 8B")],
                connected: connected, busy: request != nil, status: status, error: error,
                fraction: progress, isSelectedModelInstalled: installed.contains(selected),
                contentBackground: FritzWindowStyle.contentBackground, openOllama: connect, checkConnection: connect,
                cancelOperation: cancel, cancel: cancel, install: {
                    error = nil
                    progress = 0
                    request = UUID().uuidString
                }
            ) {
                Text("Offline demo · No model files are downloaded.")
            } errorContent: { Text($0).foregroundStyle(FritzStatusColor.failure) }
                .examplePanel()
        }
        .task(id: request) {
            guard let id = request else { return }
            do {
                if !installed.contains(selected) {
                    try await models.installInOllama(selected, requestID: id) { description, fraction in
                        status = description ?? ""
                        progress = fraction
                    }
                    installed.insert(selected)
                }
                try await models.save(.init(name: selected.capitalized, provider: .ollama, modelID: selected), key: "")
                status = "Provider added"
            } catch is CancellationError {
                return
            } catch {
                status = "Download stopped"
                self.error = error.localizedDescription
            }
            request = nil
        }
    }

    private func connect() {
        connected = true
        status = "Sample connection"
    }

    private func cancel() {
        if let request { models.cancelOllamaInstallation(request) }
        request = nil
        error = nil
        progress = nil
        status = "Canceled"
    }
}
