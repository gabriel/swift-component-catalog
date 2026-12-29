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

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack {
            Text(label)
            Spacer(minLength: 12)
            Text(value).fixedSize()
        }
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
        case .normal where (swap ?? 0) > 0:
            "macOS can keep some data on disk even when there’s enough RAM for your current apps."
        case .normal:
            "Your current apps have enough RAM. macOS can reuse cached memory as needed."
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
        .accessibilityElement(children: .combine)
    }
}

struct SystemMemoryDetails: View {
    let memory: LocalModelHardware.MemoryStatus?
    let readings: MemoryReadings?
    let inProcess: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if inProcess {
                let app = ProcessInfo.processInfo.processName
                MemoryRow("\(app) GPU memory (Metal)", readings?.metal.map(memorySize) ?? "Unavailable")
                    .help("Memory this app allocates for GPU work, including its interface. The CPU and GPU share RAM, so this can overlap with model buffers.")
            } else if let memory {
                MemoryRow("RAM in use", memorySize(memory.totalBytes - memory.freeAndCachedBytes))
                    .help("Memory used across your Mac, excluding free and cached RAM.")
            }
            if let swap = readings?.swap {
                MemoryRow("Swap on disk", swap == 0 ? "None" : memorySize(swap))
                    .help("Disk space macOS uses to free up RAM across your Mac.")
            }
            if let readings {
                Text(readings.explanation)
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
            MemoryRow("\(title) · \(attempt.started.formatted(date: .omitted, time: .standard))", attempt.outcome ?? "In progress")
                .fontWeight(.medium)
            if showName { Text(attempt.modelName).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if attempt.peakPressure != .normal {
                PressureRow(title: "Peak pressure", pressure: attempt.peakPressure)
                    .help("Highest memory pressure observed during this attempt.")
            }
            if let failure = attempt.failure {
                if let bytes = failure.systemShortfallBytes { shortfall("Unified memory", bytes) }
                if let bytes = failure.metalShortfallBytes { shortfall("Metal", bytes) }
                if failure.systemShortfallBytes != nil, failure.metalShortfallBytes != nil {
                    Text("The shortfalls overlap. Metal uses unified memory.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func shortfall(_ resource: String, _ bytes: UInt64) -> some View {
        let mib = 1 + ((bytes - 1) >> 20)
        return MemoryRow("\(resource) shortfall", "\(mib.formatted()) MiB")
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
        VStack(spacing: 6) {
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
        VStack(alignment: .leading, spacing: 6) {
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
