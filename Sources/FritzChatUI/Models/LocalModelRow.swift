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
    let kind: String
    private(set) var family: String

    // Some community builds list the repository owner as their family.
    // Only substitute a family present in this catalog, before filtering it.
    static func catalogRows(_ rows: [Self]) -> [Self] {
        let families = Dictionary(rows.map { ($0.familyKey, $0.family) }, uniquingKeysWith: { first, _ in first })
        return rows.map { row in
            guard let owner = row.descriptor?.repository?.split(separator: "/").first,
                  owner.lowercased() == row.familyKey, let version = row.comparison.version,
                  let range = row.name.range(of: version) else { return row }
            let prefix = row.name[..<range.lowerBound].trimmingCharacters(in: .whitespaces).lowercased()
            guard let family = families[prefix] ?? prefix.split(separator: " ").last.flatMap({ families[String($0)] })
            else { return row }
            var result = row
            result.family = family
            return result
        }
    }

    var versionGroup: String {
        guard let version = comparison.version?.trimmingCharacters(in: .whitespacesAndNewlines),
              !version.isEmpty else { return "Unversioned" }
        let major = version.prefix { $0 != "." }
        guard !major.isEmpty, major.allSatisfy(\.isNumber) else { return version }
        return "\(major).x"
    }

    var familyKey: String { family.lowercased() }
    let comparison: LocalModelComparison
    var score: LocalModelComparison.Score? { isChat || kind == "LLM" ? comparison.score : nil }
    var popularity: UInt64? { descriptor?.modelSpecs?.huggingFaceDownloads?.allTime }
    var popularityDetails: String {
        guard let downloads = descriptor?.modelSpecs?.huggingFaceDownloads else {
            return "No published download count for this model."
        }
        let source = descriptor?.repository ?? "this repository"
        return "\(downloads.allTime.formatted()) all-time Hugging Face downloads across all files in \(source) as of \(downloads.asOf)."
    }

    var summaryName: String {
        guard let quant = comparison.quantization?.name else { return name }
        let suffix = " (\(quant))"
        return name.uppercased().hasSuffix(suffix) ? String(name.dropLast(suffix.count)) : name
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

    public init(id: String, name: String, kind: String = "LLM", help: String,
                searchTerms: [String] = [], descriptor: (any LocalModelMetadata)?,
                status: String?, isRunning: Bool, installed: Bool?,
                context: ModelContext? = nil, isChat: Bool = true, cache: Cache? = nil,
                download: LocalModelInstallState? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.family = descriptor?.discoveryFamily ?? "Other"
        self.comparison = descriptor?.comparison ?? LocalModelComparison(name: name)
        self.download = download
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
        self.family = Self.familyName(family)
        self.comparison = LocalModelComparison(name: name)
        self.download = nil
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
