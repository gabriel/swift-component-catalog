import Foundation
import ModelCatalogTypes

/// A snapshot for one download. Publisher metadata takes precedence over names.
/// Parsing a user file can supply labels, never another pin's evaluation.
public struct LocalModelComparison: Sendable {
    public let version: String?
    public let parametersB: Double?
    public let activeParametersB: Double?
    public let quantization: Quantization?
    public let score: Score

    public struct Quantization: Sendable, Equatable {
        public let format: String
        public let variant: String?
        public var name: String { [format, variant].compactMap { $0 }.joined(separator: "_") }

        // The grade is separate from the method. Keep K and the numeric
        // scheme in Q4_K and Q4_0, and keep the dynamic UD prefix.
        package static let grades = ["XXS", "XS", "S", "M", "L", "XL", "XXL"]

        fileprivate init(_ raw: String) {
            let normalized = raw.uppercased().replacingOccurrences(of: "Q_", with: "Q")
            if let suffix = normalized.split(separator: "_").last.map(String.init), Self.grades.contains(suffix) {
                format = String(normalized.dropLast(suffix.count + 1))
                variant = suffix
            } else {
                format = normalized
                variant = nil
            }
        }

        fileprivate static func parse(_ value: String) -> Self? {
            let pattern = /(?:^|[^A-Z0-9])((?:UD-)?(?:(?:I|T|PT)?Q_?[0-9]{1,2}(?:_K)?(?:_[0-9A-Z]{1,3})?|BF16|F16|F32|F8_E4M3|MXFP4_MOE|NVFP4))(?=$|[^A-Z0-9])/
            // Catalog labels separate the grade with a hyphen. GGUF files use an underscore.
            let label = value.uppercased().replacing(/-(XXS|XS|S|M|L|XL|XXL)\)$/, with: { "_\($0.1))" })
            return label.firstMatch(of: pattern).map { Self(String($0.1)) }
        }
    }

    /// Each configuration covers nine jobs, repeated three times. Throughput
    /// describes that configuration and never participates in the ranking.
    public struct Benchmark: Sendable {
        public let source: LocalModelSpecs.KingyBenchmark
        public let isExact: Bool
        public let median: Double

        fileprivate init?(_ data: LocalModelSpecs.KingyBenchmark?, sha256: String?) {
            guard let data, data.edition.hasPrefix("v2-js0.3-"),
                  !data.measurements.isEmpty,
                  data.measurements.allSatisfy({ (0...100).contains($0.score) }) else { return nil }
            if let digest = data.fileSHA256 {
                // Discard stale file evidence. A different build must be an
                // explicit comparison in the catalog, never a failed match.
                guard digest.count == 64, digest.allSatisfy(\.isHexDigit), digest == sha256 else { return nil }
            }
            source = data
            isExact = data.fileSHA256 != nil
            let scores = data.measurements.map(\.score).sorted()
            median = (scores[(scores.count - 1) / 2] + scores[scores.count / 2]) / 2
        }
    }

    public struct Score: Sendable {
        public let points: Double
        public let benchmark: Benchmark?
        public let artificialAnalysis: LocalModelSpecs.IntelligenceIndex?
        public let reference: LocalModelSpecs.BaseECI?
        public let checks: Int?
        public let parametersB: Double?
        public var isEstimate: Bool { artificialAnalysis != nil || benchmark?.isExact != true }

        fileprivate init(specs: LocalModelSpecs?, sha256: String?, checks: Int?, parametersB: Double?) {
            benchmark = Benchmark(specs?.kingy, sha256: sha256)
            reference = specs?.baseECI
            self.checks = checks
            self.parametersB = parametersB

            // An upstream index is common to all builds of that release.
            // Keep local measurements visible without blending their scales.
            if let index = specs?.artificialAnalysis, (0...100).contains(index.score) {
                artificialAnalysis = index
                points = index.score
                return
            }
            artificialAnalysis = nil
            if let benchmark, benchmark.isExact {
                // Report the measured median directly, without blending in
                // the smaller, separate set of three conversation checks.
                points = (benchmark.median * 10).rounded() / 10
                return
            }

            // Prefer other builds of this release, then its upstream ECI
            // mapped from 60...160. Size alone is a weak signal.
            let baseline: Double
            if let benchmark {
                baseline = benchmark.median
            } else if let reference {
                baseline = min(100, max(0, reference.score - 60))
            } else if let parametersB {
                baseline = min(70, max(25, 50 + 5 * log2(parametersB / 4)))
            } else {
                baseline = 50
            }
            // Missing checks are different from a measured zero.
            let value = checks.map { 0.7 * baseline + 10 * Double($0) } ?? baseline
            points = benchmark == nil ? value.rounded() : (value * 10).rounded() / 10
        }
    }

    public init(name: String, file: String? = nil, sha256: String? = nil, specs: LocalModelSpecs? = nil,
                quantization: String? = nil, evaluation: LocalModelEvaluation? = nil) {
        let labels = [name, file].compactMap { $0 }
        let total = Self.validSize(specs?.parametersB)
        let active = Self.validSize(specs?.activeParametersB)
        let parsed = total == nil || active == nil ? labels.lazy.compactMap(Self.parameters).first : nil
        version = specs?.version ?? labels.lazy.compactMap { Self.modelStem($0)?.version }.first
        parametersB = total ?? parsed?.total
        activeParametersB = active ?? (total == nil || total == parsed?.total ? parsed?.active : nil)
        self.quantization = quantization.flatMap { $0.isEmpty ? nil : Quantization($0) }
            ?? labels.lazy.compactMap(Quantization.parse).first
        score = Score(specs: specs, sha256: sha256, checks: evaluation?.chatChecksPassed, parametersB: parametersB)
    }

    private static func validSize(_ size: Double?) -> Double? {
        guard let size, size.isFinite, size > 0 else { return nil }
        return size
    }

    private static func parameters(_ label: String) -> (total: Double, active: Double?)? {
        // Both 35B-A3B and 35B (3B-IQ3-XXS) describe the same active count.
        let pattern = /(?:^|[\s._(-])([0-9]+(?:\.[0-9]+)?)([BMT])(?:(?:[-_ ]+A| +\()([0-9]+(?:\.[0-9]+)?)([BMT]))?(?=$|[^A-Z0-9])/
        guard let match = label.uppercased().firstMatch(of: pattern) else { return nil }
        func billions(_ number: Substring, _ unit: Substring) -> Double? {
            validSize(Double(number).map { $0 * (unit == "M" ? 0.001 : unit == "T" ? 1000 : 1) })
        }
        guard let total = billions(match.1, match.2) else { return nil }
        if let number = match.3, let unit = match.4, let active = billions(number, unit), active <= total {
            return (total, active)
        }
        return (total, nil)
    }

    private static func modelStem(_ label: String) -> (family: String, version: String?)? {
        // Keep the family in Qwen-7B, but never treat a parameter count, a
        // quantization method or a release date such as 2507 as a version.
        let pattern = /(?:^|[\s._(\/-])([a-zA-Z]{2,})[ _-]*[vV]?([0-9]{1,3}(?:\.[0-9]+)*)([bBmMtT])?(?=$|[\s_)-]|\.gguf)/
        for match in label.matches(of: pattern) {
            guard !["IQ", "TQ", "PTQ", "BF", "FP", "F"].contains(match.1.uppercased()) else { continue }
            return (String(match.1), match.3 == nil ? String(match.2) : nil)
        }
        return nil
    }

    /// File names may supply a useful family, but never a catalog identity.
    public static func importedFamily(name: String, file: String, repository: String?) -> String {
        modelStem(name)?.family ?? modelStem(file)?.family ?? repository ?? "GGUF"
    }
}
