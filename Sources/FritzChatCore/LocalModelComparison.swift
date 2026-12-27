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
            return value.uppercased().firstMatch(of: pattern).map { Self(String($0.1)) }
        }
    }

    /// A browsing estimate, independent of this Mac's speed and memory.
    /// ECI is a reference for an upstream model, not a GGUF benchmark.
    public struct Score: Sendable {
        public let points: Int
        public let reference: LocalModelSpecs.BaseECI?
        public let checks: Int?
        public let parametersB: Double?

        fileprivate init(reference: LocalModelSpecs.BaseECI?, checks: Int?, parametersB: Double?) {
            self.reference = reference
            self.checks = checks
            self.parametersB = parametersB

            // Map ECI 60...160 to 0...100. In the absence of a match, use a
            // deliberately narrow size estimate, 50 at 4B and 5 per doubling.
            let baseline: Double
            if let reference {
                baseline = min(100, max(0, reference.score - 60))
            } else if let parametersB {
                baseline = min(70, max(25, 50 + 5 * log2(parametersB / 4)))
            } else {
                baseline = 50
            }
            // Only a known per-file result gets a vote. Missing is not zero.
            let value = checks.map { 0.7 * baseline + 10 * Double($0) } ?? baseline
            points = Int(value.rounded())
        }
    }

    public init(name: String, file: String? = nil, specs: LocalModelSpecs? = nil,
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
        score = Score(reference: specs?.baseECI, checks: evaluation?.chatChecksPassed, parametersB: parametersB)
    }

    private static func validSize(_ size: Double?) -> Double? {
        guard let size, size.isFinite, size > 0 else { return nil }
        return size
    }

    private static func parameters(_ label: String) -> (total: Double, active: Double?)? {
        let pattern = /(?:^|[\s._(-])([0-9]+(?:\.[0-9]+)?)([BMT])(?:[-_ ]+A([0-9]+(?:\.[0-9]+)?)([BMT]))?(?=$|[^A-Z0-9])/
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
