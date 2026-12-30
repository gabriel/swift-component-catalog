import FritzChatCore
import SwiftUI

public struct LocalModelStatus: Identifiable, Sendable {
    public enum Phase: Int, Sendable {
        case loaded, running, stopping, starting

        public var title: String {
            switch self {
            case .loaded: "Loaded"
            case .starting: "Starting"
            case .running: "Running"
            case .stopping: "Stopping"
            }
        }
    }

    public let id: String
    public let name: String
    public var phase: Phase
    public var loadProgress: Double?
    public var memory: LocalModelMemory?
    public var lastUsage: LocalModelUsage?
    public var lastTiming: LocalModelTiming?

    public init(id: String, name: String, phase: Phase, loadProgress: Double? = nil) {
        self.id = id
        self.name = name
        self.phase = phase
        self.loadProgress = loadProgress
    }

    public var title: String {
        guard phase == .starting else { return phase.title }
        return Self.startupTitle(loadProgress: loadProgress)
    }

    public var toolbarName: String {
        name.prefix { $0 != "(" }.split(whereSeparator: \.isWhitespace).prefix(2).joined(separator: " ")
    }

    public static func startupTitle(loadProgress: Double?) -> String {
        guard let loadProgress else { return "Starting…" }
        if loadProgress >= 1 { return "Preparing context…" }
        let percent = loadProgress.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down))
        return "Loading weights \(percent)"
    }

    public static var usedMemoryBytes: UInt64? { LocalModelHardware.usedMemoryBytes }
}

public struct ModelStatusButton: View {
    @State private var showingPopover = false
    private enum Tab: String, CaseIterable { case overview = "Overview", details = "Details" }
    @State private var tab = Tab.overview
    @State private var popoverHeight: CGFloat?
    let models: [LocalModelStatus]
    let chatModel: LocalModelStatus?
    let modelWeights: UInt64?
    let attempt: ModelMemoryAttempt?
    let inProcess: Bool
    private let compactLabel: Bool
    private let statusName: (LocalModelStatus) -> String
    private let shortcuts: [Shortcut]
    private let selectModel: (LocalModelStatus) -> Void

    /// The same sample used for the toolbar percentage, including its
    /// unavailable state. Pageable memory is separate from free and cached.
    public struct UnifiedMemory {
        public let totalBytes: UInt64
        public let unusedBytes: UInt64?
        public let freeAndCachedBytes: UInt64?
        public let pageableBytes: UInt64?
        public let pressure: DispatchSource.MemoryPressureEvent?
        public let expanded: Bool

        init(memory: LocalModelHardware.MemoryStatus?, pressure: DispatchSource.MemoryPressureEvent?, expanded: Bool) {
            totalBytes = memory?.totalBytes ?? ProcessInfo.processInfo.physicalMemory
            unusedBytes = memory?.unusedBytes
            freeAndCachedBytes = memory?.freeAndCachedBytes
            pageableBytes = memory?.pageableAppBytes
            self.pressure = pressure
            self.expanded = expanded
        }
    }

    private var unifiedMemoryContent: ((UnifiedMemory) -> AnyView)?

    /// Replace only the Unified Memory section inside the open popover.
    /// The host can add app-specific readings and actions without taking
    /// over sampling, model status, GPU, swap or last-attempt details.
    public func unifiedMemory<Content: View>(@ViewBuilder _ content: @escaping (UnifiedMemory) -> Content) -> Self {
        var button = self
        button.unifiedMemoryContent = { AnyView(content($0)) }
        return button
    }

    public struct Shortcut {
        let title: LocalizedStringKey
        let systemImage: String
        let hint: String
        let action: () -> Void

        public init(_ title: LocalizedStringKey, systemImage: String, hint: String = "", action: @escaping () -> Void) {
            self.title = title
            self.systemImage = systemImage
            self.hint = hint
            self.action = action
        }
    }

    public init(models: [LocalModelStatus], chatModel: LocalModelStatus?, modelWeights: UInt64? = nil,
                attempt: ModelMemoryAttempt? = nil, inProcess: Bool = false, compactLabel: Bool = false,
                statusName: @escaping (LocalModelStatus) -> String = { $0.name },
                openLocalModels: (() -> Void)? = nil,
                additionalActions: [Shortcut] = [], selectModel: @escaping (LocalModelStatus) -> Void) {
        self.models = models
        self.chatModel = chatModel
        self.modelWeights = modelWeights
        self.attempt = attempt
        self.inProcess = inProcess
        self.compactLabel = compactLabel
        self.statusName = statusName
        let local = openLocalModels.map { Shortcut("Local Models", systemImage: "cpu", action: $0) }
        self.shortcuts = [local].compactMap { $0 } + additionalActions
        self.selectModel = selectModel
    }

    @State private var systemMemory: LocalModelHardware.MemoryStatus?
    @State private var readings: MemoryReadings?

    public var body: some View {
        let weights = modelWeights.flatMap { $0 > 0 ? memorySize($0) : nil }
        let spokenMemory = (systemMemory?.summary ?? "Memory information unavailable")
            + (weights.map { ", \($0) estimated model weights" } ?? "")
        let status = models.map { model in
            let buffers = model.memory.map { ", \(memorySize($0.bufferBytes)) model buffers" } ?? ""
            return "\(statusName(model)) · \(model.title)\(buffers)"
        }.joined(separator: "\n")
        let summary = models.isEmpty ? "No local model running" : status

        Button {
            tab = .overview
            popoverHeight = nil
            showingPopover.toggle()
        } label: {
            toolbarLabel
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(minHeight: 36)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Model Status")
        .accessibilityValue("\(summary), \(spokenMemory)")
        .help("\(summary)\n\(spokenMemory)")
        .popover(isPresented: $showingPopover, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                MemoryUsageTabs(Tab.allCases, selected: tab, title: \.rawValue) { tab = $0 }
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                // Measure the full stack so live readings resize the popover.
                ScrollView {
                    details(summary: summary, weights: weights)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { height in
                            if height > 0 { popoverHeight = min(height, 529) }
                        }
                }
                .id(tab)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: popoverHeight)
            }
            .frame(width: 378)
            .presentationSizing(.fitted)
            .monospacedDigit()
        }
        .task(id: showingPopover) {
            while !Task.isCancelled {
                systemMemory = LocalModelHardware.memoryStatus
                readings = showingPopover ? MemoryReadings.read(inProcess: inProcess) : nil
                try? await Task.sleep(for: .seconds(showingPopover ? 1 : 2))
            }
        }
    }

    private var hasActiveModel: Bool {
        models.contains { $0.phase == .loaded || $0.phase == .running }
    }

    var showsGPUMemory: Bool { inProcess && hasActiveModel }

    @ViewBuilder private var toolbarLabel: some View {
        if compactLabel {
            MemoryUsageGroup(symbol: "memorychip") {
                Text(systemMemory?.percentage ?? "—")
            }
        } else {
            HStack(spacing: 6) {
                if let model = chatModel ?? models.first {
                    Image(systemName: hasActiveModel ? "circle.fill" : "clock.fill")
                        .font(.caption)
                        .foregroundStyle(hasActiveModel ? FritzStatusColor.success : FritzStatusColor.warning)
                    Text(model.toolbarName)
                        .lineLimit(1)
                        .frame(maxWidth: 110)
                    if models.count > 1 { Text("+\(models.count - 1)") }
                    Text("·")
                } else {
                    Image(systemName: "memorychip")
                }
                Text(systemMemory?.toolbarLabel ?? "—")
            }
            .font(.callout.monospacedDigit())
        }
    }

    private func details(summary: String, weights: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SystemMemoryDetails(memory: systemMemory, readings: readings, showGPU: showsGPUMemory,
                                expanded: tab == .details, unifiedMemory: unifiedMemoryContent)
            ForEach(models) { model in
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        showingPopover = false
                        selectModel(model)
                    } label: {
                        MemoryHeading(title: statusName(model), subtitle: model.title, symbol: "cpu", opensModel: true)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens Model Status")
                    if let memory = model.memory {
                        VStack(spacing: 0) {
                            ModelMemorySummary(memory: memory, usage: model.lastUsage)
                            if tab == .details {
                                ModelMemoryDetails(memory: memory)
                            }
                        }
                        .memoryRows()
                    }
                }
            }
            if let weights {
                let label = models.contains { $0.memory != nil } ? "Other weights (est.)" : "Model weights (est.)"
                MemoryRow(label, weights).padding(.horizontal, 12)
            }
            if let attempt {
                let sameModel = chatModel?.name == attempt.modelName
                if sameModel, attempt.outcome == LocalModelStatus.Phase.loaded.title,
                   chatModel?.phase == .loaded, attempt.failure == nil {
                    // The model heading already shows the outcome. Keep any pressure warning.
                    if attempt.peakPressure != .normal {
                        PressureRow(title: "Peak pressure during load", pressure: attempt.peakPressure)
                            .memoryRows()
                    }
                } else {
                    AttemptSummary(attempt: attempt, showName: !sameModel)
                }
            }
            if models.isEmpty {
                Label(summary, systemImage: "cpu")
                    .labelStyle(.titleAndIcon)
                    .font(.callout).foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
            }
            if !shortcuts.isEmpty {
                VStack(spacing: 8) {
                    ForEach(shortcuts, id: \.systemImage) { item in
                        FritzButton(isPrimary: shortcuts.count == 1) {
                            showingPopover = false
                            item.action()
                        } label: {
                            Label(item.title, systemImage: item.systemImage)
                                .labelStyle(.titleAndIcon)
                                .frame(maxWidth: .infinity)
                        }
                        .accessibilityHint(item.hint)
                    }
                }
                .controlSize(.large)
                .modifier(FritzGlassControlGroup())
            }
        }
        .padding(12)
    }
}

private extension LocalModelHardware.MemoryStatus {
    var percentage: String {
        freeAndCachedFraction.formatted(.percent.precision(.fractionLength(0)))
    }

    var toolbarLabel: String {
        "\(percentage) free + cached"
    }

    var summary: String {
        "\(toolbarLabel) (\(memorySize(freeAndCachedBytes)) of \(memorySize(totalBytes)))"
    }
}

public struct ChatLocalModelButton: View {
    public enum Status { case starting, running, stopping, stopped }
    public init(status: Status, modelName: String, action: @escaping () -> Void) {
        self.status = status
        self.modelName = modelName
        self.action = action
    }

    let status: Status
    let modelName: String
    let action: () -> Void

    private var title: LocalizedStringKey {
        switch status {
        case .starting: "Cancel Start of \(modelName)"
        case .running: "Stop \(modelName)"
        case .stopping: "Stopping \(modelName)"
        case .stopped: "Start \(modelName)"
        }
    }

    public var body: some View {
        FritzIconButton(title, action: action) {
            Image(systemName: status == .stopped ? "play.fill" : "xmark")
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 20, height: 20)
                .contentShape(Circle())
        }
        .controlSize(.small)
    }
}
