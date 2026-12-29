import Foundation
import Metal
import ModelCatalogTypes
import ModelCatalogUpdates

public struct LocalModelHardware: Sendable {
    public let memoryGB: Int
    public let appleSilicon: Bool
    public let metalAvailable: Bool
    public let chip: String?
    private let systemLimit: UInt64
    private let metalLimit: UInt64
    private let systemBudget: UInt64
    private let metalBudget: UInt64

    public init(memoryGB: Int, appleSilicon: Bool, metalAvailable: Bool = true, chip: String? = nil,
                availableMemoryBytes: UInt64? = nil, recommendedWorkingSetBytes: UInt64? = nil,
                allocatedMetalBytes: UInt64 = 0) {
        self.memoryGB = memoryGB
        self.appleSilicon = appleSilicon
        self.metalAvailable = metalAvailable
        self.chip = chip

        // Mirror the reserves in Fritz’s native chat loader. The
        // catalog has a single estimate for weights and cache, so compare it
        // with both overlapping budgets and leave room for compute buffers.
        let gib: UInt64 = 1 << 30
        let physical = UInt64(max(0, memoryGB)) * gib
        let available = availableMemoryBytes ?? physical
        systemLimit = min(physical / 4 * 3, physical - min(physical, 2 * gib))
        systemBudget = min(systemLimit, available - min(available, 2 * gib))
        let workingSet = recommendedWorkingSetBytes ?? physical
        metalLimit = workingSet - min(workingSet, max(4 * gib, workingSet / 4))
        metalBudget = metalLimit - min(metalLimit, allocatedMetalBytes)
    }

    /// Upper bound with no competing allocations. Only used to distinguish a
    /// temporary shortage from weights that exceed the Mac's model capacity.
    func maximumMemoryBudget(requiresMetal: Bool) -> UInt64 {
        requiresMetal ? min(systemLimit, metalLimit) : systemLimit
    }

    package func memoryBudget(requiresMetal: Bool) -> UInt64 {
        requiresMetal ? min(systemBudget, metalBudget) : systemBudget
    }

    public static var current: Self { current(replacing: nil) }

    /// Both hosts unload their resident chat model before switching weights.
    /// Count those buffers once, excluding lazily mapped pages.
    public static func current(replacing active: LocalModelMemory?) -> Self {
        #if arch(arm64)
        let appleSilicon = true
        #else
        let appleSilicon = false
        #endif
        let device = MTLCreateSystemDefaultDevice()
        let physical = ProcessInfo.processInfo.physicalMemory
        let reclaimable = active?.bufferBytes ?? 0
        let allocated = UInt64(device?.currentAllocatedSize ?? 0)
        return Self(
            memoryGB: Int(physical / 1_073_741_824),
            appleSilicon: appleSilicon,
            metalAvailable: device != nil, chip: device?.name,
            availableMemoryBytes: usedMemoryBytes.map { physical - $0 + min($0, reclaimable) },
            recommendedWorkingSetBytes: device?.recommendedMaxWorkingSetSize,
            allocatedMetalBytes: allocated - min(allocated, reclaimable)
        )
    }

    /// Keep private pages in use when budgeting for a model, even if macOS could page them out.
    package static var usedMemoryBytes: UInt64? {
        guard let (stats, pageSize) = memoryStatistics() else { return nil }
        return occupiedBytes(stats, pageSize, ProcessInfo.processInfo.physicalMemory)
    }

    private static func occupiedBytes(_ stats: vm_statistics64, _ pageSize: UInt64, _ total: UInt64) -> UInt64 {
        let occupied = Int64(stats.internal_page_count) + Int64(stats.wire_count)
            + Int64(stats.compressor_page_count) - Int64(stats.purgeable_count)
        return min(UInt64(max(0, occupied)) * pageSize, total)
    }

    /// The toolbar counts free and cached pages. The wider available figure
    /// includes app pages that macOS can compress or move to disk.
    package struct MemoryStatus: Sendable {
        package let totalBytes: UInt64
        package let availableBytes: UInt64
        package let pageableAppBytes: UInt64
        package let freeAndCachedBytes: UInt64
        package let hostEstimateBytes: UInt64
        package let unusedBytes: UInt64
        package let wiredBytes: UInt64
        package let compressedBytes: UInt64
        package let swapInBytes: UInt64
        package let swapOutBytes: UInt64
        package var freeAndCachedFraction: Double { Double(freeAndCachedBytes) / Double(totalBytes) }
        package var availableFraction: Double { Double(availableBytes) / Double(totalBytes) }

        init(stats: vm_statistics64, pageSize: UInt64, totalBytes: UInt64) {
            self.totalBytes = totalBytes
            // XNU's AVAILABLE_NON_COMPRESSED_MEMORY. Mach includes speculative pages
            // in free_count, and the active/inactive queues already include caches.
            let pages = UInt64(stats.free_count) + UInt64(stats.active_count) + UInt64(stats.inactive_count)
            availableBytes = min(totalBytes, pages * pageSize)

            // Match the native fitter. Speculative pages are also file-backed.
            let unused = UInt64(stats.free_count) - UInt64(min(stats.free_count, stats.speculative_count))
            let reclaimable = unused + UInt64(stats.external_page_count) + UInt64(stats.purgeable_count)
            hostEstimateBytes = totalBytes - occupiedBytes(stats, pageSize, totalBytes)
            freeAndCachedBytes = min(availableBytes, hostEstimateBytes, reclaimable * pageSize)
            pageableAppBytes = availableBytes - freeAndCachedBytes
            unusedBytes = unused * pageSize
            wiredBytes = UInt64(stats.wire_count) * pageSize
            compressedBytes = UInt64(stats.compressor_page_count) * pageSize
            swapInBytes = stats.swapins * pageSize
            swapOutBytes = stats.swapouts * pageSize
        }
    }

    public static var memoryPressure: DispatchSource.MemoryPressureEvent? {
        guard let level = kernelValue("kern.memorystatus_vm_pressure_level", UInt32(0)) else { return nil }
        return DispatchSource.MemoryPressureEvent(rawValue: UInt(level))
    }

    /// The same system-wide count shown in Model Status. Excludes pageable app data.
    public static var freeAndCachedBytes: UInt64? { memoryStatus?.freeAndCachedBytes }

    package static var swapUsedBytes: UInt64? { kernelValue("vm.swapusage", xsw_usage())?.xsu_used }
    package static var usableBytes: UInt64? { kernelValue("hw.memsize_usable", UInt64(0)) }

    private static func kernelValue<T>(_ name: String, _ initial: T) -> T? {
        var value = initial
        var size = MemoryLayout<T>.size
        let result = withUnsafeMutablePointer(to: &value) { sysctlbyname(name, $0, &size, nil, 0) }
        return result == 0 && size == MemoryLayout<T>.size ? value : nil
    }

    package static var memoryStatus: MemoryStatus? {
        let total = ProcessInfo.processInfo.physicalMemory
        guard total > 0, let (stats, pageSize) = memoryStatistics(), pageSize > 0 else { return nil }
        return MemoryStatus(stats: stats, pageSize: pageSize, totalBytes: total)
    }

    private static func memoryStatistics() -> (vm_statistics64, UInt64)? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS, host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }
        return (stats, UInt64(pageSize))
    }

    public var summary: String {
        "\(appleSilicon ? "Apple silicon" : "Intel Mac") · \(memoryGB) GB memory"
    }

    public func canRun(memoryGB: Int, requiresMetal: Bool = true) -> Bool {
        self.memoryGB >= memoryGB && (metalAvailable || !requiresMetal)
    }
}

/// The loaded GGUF's buffer sizes, captured after context fitting by fritz-gguf.
public struct LocalModelMemory: Decodable, Equatable, Sendable {
    public let weightBytes: UInt64
    public let contextBytes: UInt64
    public let computeBytes: UInt64
    public let mappedBytes: UInt64
    public let contextTokens: UInt32
    public let quantized: Bool
    // Earlier hosts report only buffer sizes, capacity and precision.
    public let batchTokens: UInt32?
    public let microbatchTokens: UInt32?
    public let allocatedTokens: UInt32?
    public let fit: LocalModelFit?
    /// The measured allocation just before an idle resize of these same weights.
    public let previousContextTokens: UInt32?
    public let previousBufferBytes: UInt64?

    /// Usable tokens from rounding up the selected window, after applying the model limit.
    public var extraContextTokens: UInt32 {
        guard let fit, fit.pageable, contextTokens > fit.contextTokens else { return 0 }
        return contextTokens - fit.contextTokens
    }

    /// On-demand mappings are separate from the buffers allocated at load.
    public var bufferBytes: UInt64 { weightBytes + contextBytes + computeBytes }
}

/// One measured candidate at load time. Device buffers are also included in systemBytes.
/// When transferring a sequence, both estimates exclude the already resident weights.
public struct LocalModelFit: Decodable, Equatable, Sendable {
    public let systemBytes: UInt64
    public let systemLimitBytes: UInt64
    public let metalBytes: UInt64
    public let metalLimitBytes: UInt64
    public let transferBytes: UInt64
    public let contextTokens: UInt32
    public let microbatchTokens: UInt32
    public let quantized: Bool
    public let pageable: Bool
    public let expandedMetal: Bool
    // Older runtimes omit the requested bounds and the second budget check.
    public let minimumContextTokens: UInt32?
    public let targetContextTokens: UInt32?
    public let checkedAfterLoad: Bool?
    public let contextSystemLimitBytes: UInt64?
    public let contextMetalLimitBytes: UInt64?

    package var expandedAfterLoad: Bool {
        guard pageable, checkedAfterLoad == true, let minimumContextTokens else { return false }
        return contextTokens > minimumContextTokens
    }
}

public struct LocalMemoryFailure: Decodable, Equatable, Sendable {
    public enum Reason: String, Decodable, Sendable { case system, metal, pressure }
    public let reason: Reason
    public let fit: LocalModelFit?

    /// Both checks use the same unified memory. Their deficits can overlap.
    package var systemShortfallBytes: UInt64? {
        guard reason != .pressure, let fit, fit.systemBytes > fit.systemLimitBytes else { return nil }
        return fit.systemBytes - fit.systemLimitBytes
    }

    package var metalShortfallBytes: UInt64? {
        guard reason != .pressure, let fit, fit.metalBytes > fit.metalLimitBytes else { return nil }
        return fit.metalBytes - fit.metalLimitBytes
    }

    /// The first failed check reported in the error banner.
    public var shortfallBytes: UInt64? {
        switch reason {
        case .system: systemShortfallBytes
        case .metal: metalShortfallBytes
        case .pressure: nil
        }
    }
}

/// Inference-only wall time, including prompt processing and reasoning.
public struct LocalModelTiming: Decodable, Equatable, Sendable {
    public let elapsed: Double
    public let firstText: Double?

    public init(elapsed: Double, firstText: Double?) {
        self.elapsed = elapsed
        self.firstText = firstText
    }
}

/// One completed local inference call. Cached input is a subset of the prompt.
public struct LocalModelUsage: Decodable, Equatable, Sendable {
    public let inputTokens: UInt64
    public let cachedInputTokens: UInt64
    public let outputTokens: UInt64

    public init(inputTokens: UInt64, cachedInputTokens: UInt64, outputTokens: UInt64) {
        self.inputTokens = inputTokens
        self.cachedInputTokens = cachedInputTokens
        self.outputTokens = outputTokens
    }
}

// Preserve the public FritzChatCore names for hosts that only link the chat UI.
public typealias KVCacheEstimate = ModelCatalogTypes.KVCacheEstimate
public typealias LocalModelVerification = ModelCatalogTypes.LocalModelVerification
public typealias LocalModelEvaluation = ModelCatalogTypes.LocalModelEvaluation
public typealias LocalModelSpecs = ModelCatalogTypes.LocalModelSpecs
public typealias NativeCatalogUpdates = ModelCatalogUpdates.CatalogUpdates
public typealias NativeCatalogRelease = ModelCatalogUpdates.CatalogRelease

/// Newer clients also install complete split GGUFs. The original v1
/// array remains readable by clients that can only install single files.
public struct NativeChatInventory<Model: Decodable>: Decodable {
    public let models: [Model]

    private enum CodingKeys: String, CodingKey { case models, splitModels = "split_models" }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        models = try values.decode([Model].self, forKey: .models)
            + (values.decodeIfPresent([Model].self, forKey: .splitModels) ?? [])
    }
}

public enum LocalModelCapabilities {
    public static func tags(_ capabilities: [String]?, tests capabilityTests: [String: Bool]?,
                            runtimeVerified: Bool?, additional: [String] = []) -> [String] {
        var tags = capabilities ?? []
        let tests = capabilityTests ?? [:]
        if ["tool_selection", "tool_arguments", "tool_result"].allSatisfy({ tests[$0] == true }) {
            tags.append("Verified tools")
        }
        if tests["structured_output"] == true { tags.append("Structured output") }
        if tests["reasoning_control"] == true { tags.append("Verified reasoning control") }
        for tag in additional where tag != "Tools" && !tags.contains(tag) {
            tags.append(tag)
        }
        if tags.contains("Native tools") || tags.contains("Emulated tools") { tags.append("Tools") }
        if let runtimeVerified { tags.append(runtimeVerified ? "Verified chat" : "Unverified chat") }
        return tags
    }
}

public struct ModelContext: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable { case provider, catalog, fritz, unknown }
    public let windowTokens: UInt32?
    public let inputTokens: UInt32?
    public let outputTokens: UInt32?
    public let effectiveWindowTokens: UInt32?
    public let source: Source

    public init(windowTokens: UInt32? = nil, inputTokens: UInt32? = nil, outputTokens: UInt32? = nil,
                effectiveWindowTokens: UInt32? = nil, source: Source) {
        self.windowTokens = windowTokens
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.effectiveWindowTokens = effectiveWindowTokens
        self.source = source
    }

    public static func compactTokenCount(_ tokens: UInt64) -> String {
        switch tokens {
        case 999_500...:
            return "\((Double(tokens) / 1_000_000).formatted(.number.precision(.fractionLength(0...1))))M"
        case 1_000...:
            return "\((Double(tokens) / 1_000).formatted(.number.precision(.fractionLength(0))))k"
        default:
            return tokens.formatted()
        }
    }

    public var summary: String {
        var details: [String] = []
        if let windowTokens { details.append("\(windowTokens.formatted()) context tokens") }
        if let effectiveWindowTokens, effectiveWindowTokens != windowTokens {
            let label = source == .fritz ? "tokens in Fritz" : "effective context tokens"
            details.append("\(effectiveWindowTokens.formatted()) \(label)")
        }
        if let inputTokens { details.append("\(inputTokens.formatted()) input tokens") }
        if let outputTokens { details.append("\(outputTokens.formatted()) output tokens") }
        return details.isEmpty ? "Context limit unknown" : details.joined(separator: " · ")
    }
}

public enum ChatReasoningEffort: String, CaseIterable, Codable, Identifiable, Sendable {
    case none, on, minimal, low, medium, high, xhigh, max
    public var id: String { rawValue }
    public var displayName: String { self == .none ? "Off" : self == .xhigh ? "Extra High" : rawValue.capitalized }
}

public struct ModelGuidance: Sendable {
    public struct Option: Decodable, Sendable {
        public let type: String
        public let tags: [String]?
        public let values: [ChatReasoningEffort]?
        public let `default`: ChatReasoningEffort?
        public var choices: [ChatReasoningEffort] { type == "toggle" ? [.none, .on] : values ?? [] }
    }

    public let description: String?
    public let efforts: [ChatReasoningEffort]
    public let defaultEffort: ChatReasoningEffort?
    private let reasons: Bool

    public var reasoningSummary: String? {
        guard let defaultEffort else { return reasons ? "Reasoning managed by the model" : nil }
        if efforts.count == 1 { return "Reasoning effort · \(defaultEffort.displayName) only" }
        let labels = efforts.map { $0.displayName + ($0 == defaultEffort ? " (default)" : "") }
        return "Reasoning effort · " + labels.joined(separator: ", ")
    }

    public var details: String {
        [description, reasoningSummary].compactMap { $0 }.joined(separator: "\n")
    }

    public init(description: String?, efforts: [ChatReasoningEffort] = [],
                defaultEffort: ChatReasoningEffort? = nil, reasons: Bool = false) {
        self.description = description
        self.efforts = efforts
        self.defaultEffort = defaultEffort
        self.reasons = reasons
    }
}

/// Only display metadata crosses the boundary from a host's model inventory.
/// There is no requirement to link a provider registry, service or agent.
public protocol LocalModelMetadata: Sendable {
    var name: String { get }
    var family: String { get }
    var repository: String? { get }
    var modelSpecs: LocalModelSpecs? { get }
    var quantization: String? { get }
    var modelFilename: String? { get }
    var modelSHA256: String? { get }
    var size: UInt64 { get }
    var residentWeightBytes: UInt64 { get }
    var memoryGB: Int { get }
    var downloadSource: String? { get }
    var isAbliterated: Bool { get }
    var isArchived: Bool { get }
    var releaseDate: String? { get }
    var runtimeVerified: Bool? { get }
    var localEvaluation: LocalModelEvaluation? { get }
    var hardwareVerifications: [LocalModelVerification]? { get }
    var catalogCapabilities: [String] { get }
    var kvCacheEstimate: KVCacheEstimate? { get }
    var context: ModelContext? { get }
    var requiresMetal: Bool { get }
    func recommendsQuantizedKVCache(on hardware: LocalModelHardware) -> Bool
}

public extension LocalModelMetadata {
    var repository: String? { nil }
    var modelSpecs: LocalModelSpecs? { nil }
    var quantization: String? { nil }
    var modelFilename: String? { nil }
    var modelSHA256: String? { nil }
    var comparison: LocalModelComparison {
        LocalModelComparison(name: name, file: modelFilename, sha256: modelSHA256, specs: modelSpecs,
                             quantization: quantization, evaluation: localEvaluation)
    }
    var isArchived: Bool { false }
    var localEvaluation: LocalModelEvaluation? { nil }
    var hardwareVerifications: [LocalModelVerification]? { nil }

    /// An archive flag only changes discovery. Installed weights stay in the main list.
    func belongsInArchive(installed: Bool) -> Bool {
        isArchived && !installed
    }
}
