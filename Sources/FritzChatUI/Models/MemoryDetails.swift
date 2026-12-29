import FritzChatCore
import Metal
import SwiftUI

func memorySize(_ bytes: UInt64) -> String {
    let units: [(String, UInt64)] = [("GiB", 1 << 30), ("MiB", 1 << 20), ("KiB", 1 << 10)]
    let unit = units.first { bytes >= $0.1 } ?? ("B", 1)
    let value = Double(bytes) / Double(unit.1)
    return "\(value.formatted(.number.precision(.fractionLength(0...2)))) \(unit.0)"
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

/// Only sampled while the popover is open. Metal allocations describe this process alone.
struct MemoryReadings {
    let pressure = LocalModelHardware.memoryPressure
    let swap = LocalModelHardware.swapUsedBytes
    let usable = LocalModelHardware.usableBytes
    let traffic: String?
    let metal: String?

    init(memory: LocalModelHardware.MemoryStatus?, previous: LocalModelHardware.MemoryStatus?, inProcess: Bool) {
        if let memory, let previous, memory.swapInBytes >= previous.swapInBytes, memory.swapOutBytes >= previous.swapOutBytes {
            traffic = "\(memorySize(memory.swapInBytes - previous.swapInBytes)) / \(memorySize(memory.swapOutBytes - previous.swapOutBytes))"
        } else { traffic = nil }
        if inProcess, let device = MTLCreateSystemDefaultDevice(), device.hasUnifiedMemory {
            metal = "\(memorySize(UInt64(device.currentAllocatedSize))) / \(memorySize(device.recommendedMaxWorkingSetSize))"
        } else { metal = nil }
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

    var body: some View {
        VStack(spacing: 6) {
            if let memory {
                MemoryRow("Pageable app memory", memorySize(memory.pageableAppBytes))
                    .help("In use by apps. macOS can compress these pages or move them to disk.")
                let available = memory.availableFraction.formatted(.percent.precision(.fractionLength(0)))
                MemoryRow("Including pageable", "\(memorySize(memory.availableBytes)) · \(available)")
                    .help("Free and cached memory plus pageable app memory. Using it all can cause swapping.")
                MemoryRow("Host estimate", memorySize(memory.hostEstimateBytes))
                    .help("Starting point for the ordinary load budget, before reserves. Excludes wired, compressed and nonpurgeable app pages.")
                MemoryRow("Unused / VM usable", "\(memorySize(memory.unusedBytes)) / \(readings?.usable.map(memorySize) ?? "—")")
                    .help("Unused pages exclude speculative file reads. VM usable excludes RAM reserved by the system.")
                MemoryRow("Wired / compressed", "\(memorySize(memory.wiredBytes)) / \(memorySize(memory.compressedBytes))")
                if let swap = readings?.swap {
                    MemoryRow("Swap used", memorySize(swap))
                    MemoryRow("Recent swap in / out", readings?.traffic ?? "—")
                        .help("System-wide data moved since the previous reading, about one second ago.")
                }
            } else {
                Text("System readings unavailable").foregroundStyle(.secondary)
            }
            if let metal = readings?.metal {
                MemoryRow("Metal / recommended", metal)
                    .help("Current allocations in this app and the recommended working set. Metal shares system memory with the CPU.")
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
                PeakPressureRow(attempt: attempt)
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

private struct PeakPressureRow: View {
    let attempt: ModelMemoryAttempt

    var body: some View {
        PressureRow(title: "Peak pressure", pressure: attempt.peakPressure)
            .help("Highest memory pressure observed during this attempt.")
    }
}

struct AttemptDetails: View {
    let attempt: ModelMemoryAttempt

    var body: some View {
        if attempt.peakPressure == .normal {
            PeakPressureRow(attempt: attempt)
        }
        if let failure = attempt.failure, failure.reason != .pressure, let fit = failure.fit {
            MemoryRow("Requested context", "\(fit.contextTokens.formatted()) tokens")
            MemoryRow("Microbatch / KV cache", "\(fit.microbatchTokens.formatted()) / \(cacheName(fit.quantized))")
            FitDetails(fit: fit)
        }
    }
}

func cacheName(_ quantized: Bool) -> String {
    quantized ? "8-bit (Q8_0)" : "16-bit (F16)"
}

private struct FitDetails: View {
    let fit: LocalModelFit
    var idleGrowth = false

    private var method: String {
        if idleGrowth { return "Idle growth" }
        if fit.transferBytes > 0 { return "State transfer" }
        if fit.expandedAfterLoad { return "Expanded after load" }
        return fit.pageable ? "Minimum window" : "Automatic"
    }

    var body: some View {
        let resizing = idleGrowth || fit.transferBytes > 0
        VStack(spacing: 6) {
            MemoryRow(resizing ? "Resize estimates" : "Load estimates", method).fontWeight(.medium)
            Group {
                if let minimum = fit.minimumContextTokens, let target = fit.targetContextTokens, minimum > 0, minimum < target {
                    MemoryRow("Minimum / target", "\(minimum.formatted()) / \(target.formatted()) tokens")
                        .help("The smallest window that preserves the prompt and the largest requested for this load.")
                }
                MemoryRow("Unified / budget", "\(memorySize(fit.systemBytes)) / \(memorySize(fit.systemLimitBytes))")
                    .help("Estimated buffers including Metal, compared with the unified memory budget at the time of the fit.")
                MemoryRow(fit.expandedMetal ? "Metal / raised budget" : "Metal / budget",
                          "\(memorySize(fit.metalBytes)) / \(memorySize(fit.metalLimitBytes))")
                    .help("The estimated device portion and its limit at load time. Already included in unified memory.")
                if fit.checkedAfterLoad == true, let system = fit.contextSystemLimitBytes, let metal = fit.contextMetalLimitBytes {
                    MemoryRow("RAM / Metal for context", "\(memorySize(system)) / \(memorySize(metal))")
                        .help("Unified memory / Metal for a larger cache, state and compute buffers after loading weights. Excludes pageable app memory and the host reserve. Metal overlaps RAM.")
                }
                if fit.transferBytes > 0 {
                    MemoryRow("State copied", memorySize(fit.transferBytes))
                        .help("Resize estimates exclude weights that stayed loaded.")
                }
            }
            .foregroundStyle(.secondary)
        }
    }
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
    let usage: LocalModelUsage?

    var body: some View {
        VStack(spacing: 6) {
            Group {
                MemoryRow("Model weights", memorySize(memory.weightBytes))
                MemoryRow("KV cache & state", memorySize(memory.contextBytes))
                    .help("Includes recurrent state on hybrid models.")
                MemoryRow("Compute buffers", memorySize(memory.computeBytes))
                    .help("Working space for processing prompts and generating tokens.")
                if memory.mappedBytes > 0 {
                    MemoryRow("Disk-backed weights", memorySize(memory.mappedBytes))
                        .help("Read on demand from the model file. Excluded from model buffers.")
                }
            }
            .foregroundStyle(.secondary)
            Divider()
            if let usage {
                let used = usage.inputTokens + usage.outputTokens
                let capacity = UInt64(memory.contextTokens)
                let remaining = capacity - min(used, capacity)
                MemoryRow("Input / output", "\(usage.inputTokens.formatted()) / \(usage.outputTokens.formatted()) tokens")
                let reused = usage.cachedInputTokens
                let fraction = usage.inputTokens > 0 ? Double(reused) / Double(usage.inputTokens) : 0
                let percent = fraction.formatted(.percent.precision(.fractionLength(0...1)))
                MemoryRow("Prompt reused", "\(reused.formatted()) / \(usage.inputTokens.formatted()) · \(percent)")
                    .help("Prompt tokens reused from the previous call. These are part of the input count.")
                MemoryRow("Context remaining", "\(remaining.formatted()) tokens")
                    .help("Window minus the last input and output. The next message also needs room for a reply.")
            }
            if let allocated = memory.allocatedTokens, allocated != memory.contextTokens {
                MemoryRow("Allocated context", "\(allocated.formatted()) tokens")
                    .help("The model or app limit can be lower than the allocated block.")
            }
            if let fit = memory.fit, memory.extraContextTokens > 0 {
                MemoryRow("Requested context", "\(fit.contextTokens.formatted()) tokens")
                MemoryRow("Extra usable space", "+\(memory.extraContextTokens.formatted()) tokens")
                    .help("Space from rounding up the selected window. Already included in the usable context.")
            }
            if let batch = memory.batchTokens, let micro = memory.microbatchTokens {
                MemoryRow("Batch / microbatch", "\(batch.formatted()) / \(micro.formatted()) tokens")
                    .help("Logical batch and physical batch reported by the loaded context.")
            }
            MemoryRow("KV cache precision", cacheName(memory.quantized))
            if let previous = memory.previousContextTokens, previous > 0,
               let before = memory.previousBufferBytes {
                Divider()
                MemoryRow("Idle resize", "\(previous.formatted()) → \(memory.contextTokens.formatted()) tokens")
                    .fontWeight(.medium)
                Group {
                    if before > memory.bufferBytes {
                        MemoryRow("Buffers released", memorySize(before - memory.bufferBytes))
                    } else {
                        MemoryRow("Buffers added", memorySize(memory.bufferBytes - before))
                    }
                    if previous > memory.contextTokens {
                        MemoryRow("Cache at resize", "Cleared")
                            .help("The conversation is saved. The next send processes its messages again.")
                    }
                }
                .foregroundStyle(.secondary)
            }
            if let fit = memory.fit {
                Divider()
                FitDetails(fit: fit, idleGrowth: (memory.previousContextTokens ?? 0) > 0)
            }
        }
    }
}
