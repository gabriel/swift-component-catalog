import FritzChatCore
import Foundation

extension LocalModelVerification {
    var hardware: String { "\(chip) · \(memoryGB) GB" }

    var summary: String? {
        guard let low = minimumAvailableGiB else { return nil }
        let apps = Set(measurements.map(\.app))
        let scope = apps.count == 1 ? " in \(measurements[0].app)" : ""
        return "\(hardware.trimmingPrefix("Apple ")) · \(Self.gib(low)) GiB left\(scope)"
    }

    var details: String {
        let results = measurements.map { measurement in
            let cache = measurement.kvCache == .standard ? "Standard" : "8-bit"
            let start = Self.gib(measurement.startAvailableGiB)
            let low = Self.gib(measurement.minimumAvailableGiB)
            return "\(measurement.app) · \(cache) KV · \(start) → \(low) GiB"
        }
        return (["\(verifiedAt) · \(contextTokens.formatted())-token window",
                 "Estimated available memory at start → lowest during chat"] + results)
            .joined(separator: "\n")
    }

    private static func gib(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(2)))
    }
}

/// A snapshot of one catalog entry. Identity belongs to the host, which may
/// have several saved connections referring to the same weights.
public struct LocalModelRow: Identifiable {
    public let id: String
    let name: String
    struct VariantKey: Hashable {
        let repository: String
        let title: String
    }
    let variantKey: VariantKey?
    let kind: String
    let family: String
    var versionGroup: String {
        guard let version = comparison.version?.trimmingCharacters(in: .whitespacesAndNewlines),
              !version.isEmpty else { return "Unversioned" }
        let major = version.prefix { $0 != "." }
        guard !major.isEmpty, major.allSatisfy(\.isNumber) else { return version }
        return "\(major).x"
    }

    var familyKey: String { family.lowercased() }
    let comparison: LocalModelComparison
    // Sort by the published model even when filtering leaves only one file.
    // A download never acquires its own benchmark by becoming a single row.
    var baseScore: LocalModelSpecs.CatalogScore? { isChat || kind == "LLM" ? comparison.score : nil }
    var score: LocalModelSpecs.CatalogScore? {
        variantKey == nil && comparison.quantization == nil ? baseScore : nil
    }
    let estimatedTokensPerSecond: ClosedRange<Int>?
    var speedMidpoint: Double? {
        estimatedTokensPerSecond.map { (Double($0.lowerBound) + Double($0.upperBound)) / 2 }
    }

    var popularity: UInt64? { descriptor?.modelSpecs?.huggingFaceDownloads?.allTime }
    func popularityLabel(locale: Locale = .current) -> String {
        guard let popularity else { return "—" }
        guard popularity >= 1_000 else { return popularity.formatted(.number.locale(locale)) }
        return popularity.formatted(.number.notation(.compactName).precision(.fractionLength(1)).locale(locale))
    }

    var popularityDetails: String {
        guard let downloads = descriptor?.modelSpecs?.huggingFaceDownloads else {
            return "No published download count for this model."
        }
        let source = descriptor?.repository ?? "this repository"
        return "\(downloads.allTime.formatted()) all-time Hugging Face downloads across all files in \(source) as of \(downloads.asOf)."
    }

    /// Keep secondary metrics available when the window is too narrow for all columns.
    var detailMetrics: String {
        let ram = memoryBytes.map { "Est. RAM " + compactRAM($0 / 1_073_741_824) }
        let context = contextTokens.map { "Context " + ModelContext.compactTokenCount(UInt64($0)) }
        return [releaseDate, ram, context].compactMap { $0 }.joined(separator: " · ")
    }
    let download: LocalModelInstallState?
    let help: String
    let searchTerms: [String]
    let capabilities: [String]
    let releaseDate: String?
    let activity: String?
    var status: String {
        if case .failed = download { return "Failed" }
        if download?.isBusy == true { return "Downloading" }
        return activity ?? (installed == true ? "Downloaded" : "Not Downloaded")
    }
    let isRunning: Bool
    let installed: Bool?
    let descriptor: (any LocalModelMetadata)?
    let context: ModelContext?
    let isChat: Bool
    let cache: Cache?
    let reference: Reference?

    public struct Cache {
        let forceQuantized: Bool
        let active: LocalModelMemory?
        let standardFit: UInt32?
        let quantizedFit: UInt32?

        var quantized: Bool { active?.quantized ?? forceQuantized }
        var title: String? { quantized ? "8-bit" : active == nil ? nil : "Standard" }

        public init(quantized: Bool = false, active: LocalModelMemory? = nil,
                    standardFit: UInt32? = nil, quantizedFit: UInt32? = nil) {
            forceQuantized = quantized
            self.active = active
            self.standardFit = standardFit
            self.quantizedFit = quantizedFit
        }
    }

    /// Informational listings can report a range of sizes and a published context.
    package struct Metric {
        let title: String
        let details: String
        let value: Double?

        package init(_ title: String, _ details: String, _ value: Double?) {
            self.title = title
            self.details = details
            self.value = value
        }
    }

    package struct Reference {
        let download: Metric
        let memory: Metric
        let context: Metric

        package init(download: Metric, memory: Metric, context: Metric) {
            self.download = download
            self.memory = memory
            self.context = context
        }
    }

    public init(id: String, name: String, variantGroup: String? = nil, kind: String = "LLM", help: String,
                searchTerms: [String] = [], descriptor: (any LocalModelMetadata)?,
                status: String?, isRunning: Bool, installed: Bool?,
                context: ModelContext? = nil, isChat: Bool = true, cache: Cache? = nil,
                download: LocalModelInstallState? = nil, estimatedTokensPerSecond: ClosedRange<Int>? = nil) {
        self.id = id
        self.name = name
        if let title = variantGroup, !title.isEmpty, let repository = descriptor?.repository,
           !repository.isEmpty, descriptor?.quantization != nil {
            variantKey = VariantKey(repository: repository, title: title)
        } else {
            variantKey = nil
        }
        self.kind = kind
        self.family = descriptor?.discoveryFamily ?? "Other"
        self.comparison = descriptor?.comparison ?? LocalModelComparison(name: name)
        self.download = download
        self.estimatedTokensPerSecond = estimatedTokensPerSecond
        let verifications = descriptor?.hardwareVerifications?.map { "Verified on \($0.hardware)\n\($0.details)" } ?? []
        self.help = ([help] + verifications).filter { !$0.isEmpty }.joined(separator: "\n")
        self.searchTerms = searchTerms
        self.descriptor = descriptor
        self.capabilities = descriptor?.catalogCapabilities ?? []
        self.releaseDate = descriptor?.releaseDate
        self.activity = status
        self.isRunning = isRunning
        self.installed = installed
        self.context = descriptor?.context ?? context
        self.isChat = isChat
        self.cache = cache
        self.reference = nil
    }

    private static func familyName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Other" : trimmed
    }

    package init(id: String, name: String, kind: String, family: String, help: String, searchTerms: [String],
                 capabilities: [String], releaseDate: String?, status: String, reference: Reference) {
        self.id = id
        self.name = name
        self.kind = kind
        variantKey = nil
        self.family = Self.familyName(family)
        self.comparison = LocalModelComparison(name: name)
        self.download = nil
        self.estimatedTokensPerSecond = nil
        self.help = help
        self.searchTerms = searchTerms
        self.capabilities = capabilities
        self.releaseDate = releaseDate
        self.activity = status
        self.reference = reference
        isRunning = false
        installed = nil
        descriptor = nil
        context = nil
        isChat = false
        cache = nil
    }

    func matches(_ query: String) -> Bool {
        query.isEmpty || name.localizedStandardContains(query)
            || help.localizedStandardContains(query)
            || family.localizedStandardContains(query)
            || comparison.quantization?.name.localizedStandardContains(query) == true
            || capabilities.joined(separator: " ").localizedStandardContains(query)
            || searchTerms.contains { $0.localizedStandardContains(query) }
    }

    var quantized: Bool { cache?.quantized == true }
    var automaticContextFit: UInt32? {
        if quantized { return cache?.quantizedFit }
        return cache?.standardFit ?? cache?.quantizedFit
    }
    var maximumContext: UInt32? { context?.windowTokens ?? context?.inputTokens }
    var contextTokens: UInt32? {
        isChat ? cache?.active?.contextTokens ?? automaticContextFit ?? maximumContext : maximumContext
    }
    var downloadBytes: Double? { descriptor.map { Double($0.size) } ?? reference?.download.value }
    var memoryBytes: Double? { descriptor?.estimatedMemoryBytes(quantized: quantized) ?? reference?.memory.value }
    var contextValue: Double? { contextTokens.map(Double.init) ?? reference?.context.value }

    var kvCacheDetails: String {
        var details: String
        if let active = cache?.active {
            details = active.quantized ? "This chat is using 8-bit cache." : "This chat is using standard cache."
        } else if cache?.forceQuantized == true {
            details = "Chat will request an 8-bit cache on the next load."
        } else {
            details = "Chat will choose standard or 8-bit cache based on available memory."
        }
        if let standard = cache?.standardFit, let quantized = cache?.quantizedFit {
            details += " Automatic last fit \(standard.formatted()) tokens with Standard and \(quantized.formatted()) with 8-bit."
        }
        return details
    }
}

package func compactRAM(_ gibibytes: Double) -> String {
    let rounded = (gibibytes * 2).rounded() / 2
    return rounded.formatted(.number.precision(.fractionLength(0...1))) + "G"
}
