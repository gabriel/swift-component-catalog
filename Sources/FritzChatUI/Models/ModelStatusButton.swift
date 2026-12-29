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
    @State private var expanded = false
    @State private var popoverHeight: CGFloat?
    let models: [LocalModelStatus]
    let chatModel: LocalModelStatus?
    let modelWeights: UInt64?
    let attempt: ModelMemoryAttempt?
    let inProcess: Bool
    private let statusName: (LocalModelStatus) -> String
    private let shortcuts: [Shortcut]
    private let selectModel: (LocalModelStatus) -> Void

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
                attempt: ModelMemoryAttempt? = nil, inProcess: Bool = false,
                statusName: @escaping (LocalModelStatus) -> String = { $0.name },
                openLocalModels: (() -> Void)? = nil,
                additionalActions: [Shortcut] = [], selectModel: @escaping (LocalModelStatus) -> Void) {
        self.models = models
        self.chatModel = chatModel
        self.modelWeights = modelWeights
        self.attempt = attempt
        self.inProcess = inProcess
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
        let active = models.contains { $0.phase == .loaded || $0.phase == .running }
        let status = models.map { model in
            let buffers = model.memory.map { ", \(memorySize($0.bufferBytes)) model buffers" } ?? ""
            return "\(statusName(model)) · \(model.title)\(buffers)"
        }.joined(separator: "\n")
        let summary = models.isEmpty ? "No local model running" : status

        Button {
            expanded = false
            popoverHeight = nil
            showingPopover.toggle()
        } label: {
            HStack(spacing: 6) {
                if let model = chatModel ?? models.first {
                    Image(systemName: active ? "circle.fill" : "clock.fill")
                        .font(.caption)
                        .foregroundStyle(active ? FritzStatusColor.success : FritzStatusColor.warning)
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
            // Measure the full stack so a disclosure or model change resizes
            // the popover instead of scrolling inside its original short frame.
            ScrollView {
                details(summary: summary, weights: weights)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { ceil($0.size.height) } action: { height in
                        if height > 0 { popoverHeight = min(height, 570) }
                    }
            }
            .frame(width: 378, height: popoverHeight)
            .presentationSizing(.fitted)
            .monospacedDigit()
        }
        .task(id: showingPopover) {
            var previous: LocalModelHardware.MemoryStatus?
            while !Task.isCancelled {
                let memory = LocalModelHardware.memoryStatus
                systemMemory = memory
                if showingPopover {
                    readings = MemoryReadings(memory: memory, previous: previous, inProcess: inProcess)
                    previous = memory
                } else {
                    readings = nil
                }
                try? await Task.sleep(for: .seconds(showingPopover ? 1 : 2))
            }
        }
    }

    private func details(summary: String, weights: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PressureRow(title: "Memory pressure", pressure: readings?.pressure).font(.headline)
            let total = systemMemory?.totalBytes ?? ProcessInfo.processInfo.physicalMemory
            let free = systemMemory.map { memorySize($0.freeAndCachedBytes) } ?? "—"
            MemoryRow("Free or cached", "\(free) of \(memorySize(total))")
                .help("The toolbar shows the share of RAM that’s unused or can be reclaimed from caches.")
            Divider()
            ForEach(models) { model in
                Button {
                    showingPopover = false
                    selectModel(model)
                } label: {
                    HStack {
                        Text(statusName(model)).font(.headline).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Text(model.title).foregroundStyle(.secondary).fixedSize()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens Model Status")
                if let memory = model.memory {
                    ModelMemorySummary(memory: memory, usage: model.lastUsage)
                }
            }
            if let weights {
                let label = models.contains { $0.memory != nil } ? "Other weights (est.)" : "Model weights (est.)"
                MemoryRow(label, weights)
            }
            if let attempt {
                AttemptSummary(attempt: attempt, showName: chatModel?.name != attempt.modelName)
            }
            HStack {
                if models.isEmpty { Text(summary).foregroundStyle(.secondary) }
                Spacer()
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Text(expanded ? "Hide details" : "Show details")
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.caption.bold()).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.link)
                .accessibilityIdentifier("memory-details")
            }
            if expanded {
                if let attempt { AttemptDetails(attempt: attempt) }
                ForEach(models) { model in
                    if let memory = model.memory {
                        Divider()
                        Text(models.count > 1 ? statusName(model) : "Model memory").font(.headline)
                        ModelMemoryDetails(memory: memory, usage: model.lastUsage)
                    }
                }
                Divider()
                Text("System memory").font(.headline)
                SystemMemoryDetails(memory: systemMemory, readings: readings)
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
        .padding(16)
    }
}

private extension LocalModelHardware.MemoryStatus {
    var toolbarLabel: String {
        let percent = freeAndCachedFraction.formatted(.percent.precision(.fractionLength(0)))
        return "\(percent) free + cached"
    }

    var summary: String {
        "\(toolbarLabel) (\(memorySize(freeAndCachedBytes)) of \(memorySize(totalBytes)))"
            + "\n\(memorySize(availableBytes)) available including \(memorySize(pageableAppBytes)) of pageable app memory"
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
