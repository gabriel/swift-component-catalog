import FritzChatCore
import Metal
import SwiftUI

func memorySize(_ bytes: UInt64) -> String {
    let units: [(String, UInt64)] = [("GiB", 1 << 30), ("MiB", 1 << 20), ("KiB", 1 << 10)]
    let unit = units.first { bytes >= $0.1 } ?? ("B", 1)
    let value = Double(bytes) / Double(unit.1)
    let digits = bytes >= 1 << 30 ? 1 : 0
    return "\(value.formatted(.number.precision(.fractionLength(0...digits)))) \(unit.0)"
}

struct MemoryRow: View {
    let label: String
    let value: String
    let tint: Color

    init(_ label: String, _ value: String, tint: Color = .secondary) {
        self.label = label
        self.value = value
        self.tint = tint
    }

    var body: some View {
        HStack {
            Text(label)
            Spacer(minLength: 12)
            Text(value).foregroundStyle(tint).fixedSize()
        }
        .frame(minHeight: 24)
        .accessibilityElement(children: .combine)
    }
}

/// The most recent explicit load or send, independent of any resident model.
public struct ModelMemoryAttempt {
    public let modelName: String
    public let operation: String
    public let started = Date()
    public var outcome: String?
    public var peakPressure: DispatchSource.MemoryPressureEvent?
    public var failure: LocalMemoryFailure?

    public init(modelName: String, operation: String, pressure: DispatchSource.MemoryPressureEvent?) {
        self.modelName = modelName
        self.operation = operation
        peakPressure = pressure
    }
}

/// Metal measures only the host process. Swap and pressure cover the whole Mac.
struct MemoryReadings {
    var pressure: DispatchSource.MemoryPressureEvent? = LocalModelHardware.memoryPressure
    var swap: UInt64? = LocalModelHardware.swapUsedBytes
    var metal: UInt64?

    static func read(inProcess: Bool) -> Self {
        var readings = Self()
        if inProcess, let device = MTLCreateSystemDefaultDevice(), device.hasUnifiedMemory {
            readings.metal = UInt64(device.currentAllocatedSize)
        }
        return readings
    }

    var explanation: String {
        switch pressure {
        case .normal:
            "macOS can compress pageable app memory or move it to disk when RAM runs low."
        case .warning:
            "Memory is running low. Closing apps you aren’t using can free up RAM."
        case .critical:
            "Memory is critically low. Close other apps before trying to load a model."
        default:
            "macOS couldn’t report memory pressure."
        }
    }
}

struct PressureRow: View {
    let title: LocalizedStringKey
    let pressure: DispatchSource.MemoryPressureEvent?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            switch pressure {
            case .normal: Text("Normal").foregroundStyle(FritzStatusColor.success)
            case .warning: Text("Warning").foregroundStyle(FritzStatusColor.warning)
            case .critical: Text("Critical").foregroundStyle(FritzStatusColor.failure)
            default: Text("Unavailable").foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 24)
        .accessibilityElement(children: .combine)
    }
}

struct MemoryHeading: View {
    let title: String
    let subtitle: String?
    let symbol: String
    var opensModel = false

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 15, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            if opensModel {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            Spacer(minLength: 2)
            if let subtitle {
                Text(subtitle).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary).fixedSize()
            }
            Image(systemName: symbol).font(.system(size: 14))
                .foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .frame(minHeight: 20)
        .padding(.horizontal, 10)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func memoryRows() -> some View {
        font(.system(size: 12.5))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .memoryUsageCard()
    }
}

struct SystemMemoryDetails: View {
    let memory: LocalModelHardware.MemoryStatus?
    let readings: MemoryReadings?
    let inProcess: Bool
    let expanded: Bool
    var unifiedMemory: ((ModelStatusButton.UnifiedMemory) -> AnyView)?

    var body: some View {
        if let unifiedMemory {
            unifiedMemory(.init(memory: memory, pressure: readings?.pressure, expanded: expanded))
        } else {
            standardSummary
        }
        gpuAndSwap
    }

    private var standardSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            let total = memory?.totalBytes ?? ProcessInfo.processInfo.physicalMemory
            MemoryHeading(title: "Unified Memory", subtitle: memorySize(total), symbol: "memorychip")
            VStack(spacing: 0) {
                if let memory {
                    let fraction = memory.freeAndCachedFraction
                    let tint: Color = switch readings?.pressure {
                    case .critical: .red
                    case .warning: .orange
                    default: .blue
                    }
                    HStack(spacing: 9) {
                        Text("Free + cached").fixedSize()
                        MemoryUsageBar(fraction: fraction, tint: tint)
                        Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                            .frame(minWidth: 38, alignment: .trailing)
                        Text(memorySize(memory.freeAndCachedBytes))
                            .frame(minWidth: 78, alignment: .trailing)
                    }
                    .frame(minHeight: 24)
                    .accessibilityElement(children: .combine)
                    .help("Unused RAM and caches macOS can reclaim. This is the share shown in the toolbar.")
                } else {
                    MemoryRow("Free + cached", "Unavailable")
                }
                PressureRow(title: "Pressure", pressure: readings?.pressure)
                if expanded, let memory {
                    MemoryRow("Pageable apps", "≈ \(memorySize(memory.pageableAppBytes))")
                        .help("Estimated memory macOS could compress or move to disk. Quitting apps may free a different amount.")
                }
            }
            .memoryRows()
            if expanded, let readings {
                Text(readings.explanation)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
            }
        }
    }

    @ViewBuilder private var gpuAndSwap: some View {
        if expanded, inProcess || readings?.swap != nil {
            VStack(alignment: .leading, spacing: 6) {
                MemoryHeading(title: inProcess ? "GPU & Swap" : "Swap", subtitle: nil,
                              symbol: inProcess ? "display" : "arrow.left.arrow.right")
                VStack(spacing: 0) {
                    if inProcess {
                        let app = ProcessInfo.processInfo.processName
                        MemoryRow("\(app) GPU memory (Metal)", readings?.metal.map(memorySize) ?? "Unavailable")
                            .help("GPU allocations include the interface. The CPU and GPU share RAM, so this can overlap with model buffers.")
                    }
                    if let swap = readings?.swap {
                        MemoryRow("Swap on disk", swap == 0 ? "None" : memorySize(swap))
                            .help("Disk space macOS uses to free up RAM across your Mac.")
                    }
                }
                .memoryRows()
            }
        }
    }
}

struct AttemptSummary: View {
    let attempt: ModelMemoryAttempt
    let showName: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let title = attempt.outcome == nil ? attempt.operation : "Last \(attempt.operation.lowercased())"
            MemoryHeading(title: title, subtitle: attempt.started.formatted(date: .omitted, time: .shortened),
                          symbol: "clock.arrow.circlepath")
            VStack(alignment: .leading, spacing: 0) {
                if showName {
                    Text(attempt.modelName).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true).frame(minHeight: 24)
                }
                MemoryRow("Result", attempt.outcome ?? "In progress")
                if attempt.peakPressure != .normal {
                    PressureRow(title: "Peak pressure", pressure: attempt.peakPressure)
                        .help("Highest memory pressure observed during this attempt.")
                }
                if let failure = attempt.failure {
                    if let bytes = failure.systemShortfallBytes { shortfall("Unified memory", bytes) }
                    if let bytes = failure.metalShortfallBytes { shortfall("Metal", bytes) }
                    if failure.systemShortfallBytes != nil, failure.metalShortfallBytes != nil {
                        Text("The shortfalls overlap. Metal uses unified memory.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .memoryRows()
        }
    }

    private func shortfall(_ resource: String, _ bytes: UInt64) -> some View {
        let mib = 1 + ((bytes - 1) >> 20)
        return MemoryRow("\(resource) shortfall", "\(mib.formatted()) MiB", tint: FritzStatusColor.failure)
            .foregroundStyle(FritzStatusColor.failure).fontWeight(.medium)
    }
}

func cacheName(_ quantized: Bool) -> String {
    quantized ? "8-bit (Q8_0)" : "16-bit (F16)"
}

struct ModelMemorySummary: View {
    let memory: LocalModelMemory
    let usage: LocalModelUsage?

    var body: some View {
        VStack(spacing: 0) {
            MemoryRow("Model buffers", memorySize(memory.bufferBytes))
                .fontWeight(.medium)
                .help("Allocated weights, context and compute buffers. Excludes weights read on demand.")
            if let usage {
                let used = usage.inputTokens + usage.outputTokens
                MemoryRow("Context used", "\(used.formatted()) of \(memory.contextTokens.formatted()) tokens")
                    .help("Input and output from the last completed model call, including cached input.")
            } else {
                MemoryRow("Context window", "\(memory.contextTokens.formatted()) tokens")
            }
        }
    }
}

struct ModelMemoryDetails: View {
    let memory: LocalModelMemory

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MemoryRow("Model weights", memorySize(memory.weightBytes))
                .help("The part of the model loaded into memory. Excludes weights read from disk on demand.")
            MemoryRow("Conversation cache", memorySize(memory.contextBytes))
                .help("Memory reserved for the conversation and the model’s internal state.")
            MemoryRow("Working space", memorySize(memory.computeBytes))
                .help("Memory for processing messages and generating replies.")
            if let previous = memory.previousContextTokens, previous > 0, previous != memory.contextTokens {
                Text(previous > memory.contextTokens
                     ? "The context window shrank to free up memory. Your chat is saved."
                     : "The context window grew to fit a longer conversation.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
