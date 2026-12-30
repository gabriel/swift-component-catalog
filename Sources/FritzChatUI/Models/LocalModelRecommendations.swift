import FritzChatCore

/// Pick within one publisher's builds after search and filters, before sorting.
/// The base model score says nothing about differences between these files.
struct LocalModelRecommendations {
    let rows: [LocalModelRow]
    let variantCounts: [String: Int]

    init(matches: [LocalModelRow], hardware: LocalModelHardware) {
        var best: [LocalModelRow.VariantKey: Candidate] = [:]
        var counts: [LocalModelRow.VariantKey: Int] = [:]
        var selected: [String: Int] = [:]
        for row in matches {
            if let key = row.variantKey { counts[key, default: 0] += 1 }
            guard let candidate = Candidate(row, hardware: hardware) else { continue }
            guard let key = row.variantKey else {
                selected[row.id] = 1
                continue
            }
            if let current = best[key], !candidate.precedes(current) { continue }
            best[key] = candidate
        }
        for (key, candidate) in best { selected[candidate.id] = counts[key] }
        variantCounts = selected
        rows = matches.filter { selected[$0.id] != nil }
    }

    private struct Candidate {
        let id: String
        let checks: Int
        let testedHere: Bool
        let hasHeadroom: Bool
        let precision: Int
        let installed: Bool
        let speed: Double?
        let bytes: UInt64

        init?(_ row: LocalModelRow, hardware: LocalModelHardware) {
            guard let model = row.descriptor, model.runtimeVerified != false,
                  hardware.fit(for: model, quantized: row.quantized) == .likely else { return nil }
            // As in For This Mac, prefer positive evidence to untested files.
            // Don't recommend a file that failed most of its chat checks.
            if let passed = model.localEvaluation?.chatChecksPassed, passed < 2 { return nil }
            id = row.id
            checks = model.localEvaluation?.chatChecksPassed ?? 0
            testedHere = hardware.matchingRun(for: model) != nil
            let budget = hardware.memoryBudget(requiresMetal: model.requiresMetal)
            hasHeadroom = model.estimatedMemoryBytes(quantized: row.quantized) + 1_073_741_824 <= Double(budget)
            // Prefer at least four bits when possible. Beyond that, favor
            // speed and smaller downloads instead of always picking Q8.
            let digits = row.comparison.quantization?.format.drop(while: { !$0.isNumber }).prefix(while: \.isNumber)
            precision = min(4, digits.flatMap { Int($0) } ?? 0)
            installed = row.installed == true
            speed = row.speedMidpoint
            bytes = model.size
        }

        func precedes(_ other: Self) -> Bool {
            if checks != other.checks { return checks > other.checks }
            if testedHere != other.testedHere { return testedHere }
            if hasHeadroom != other.hasHeadroom { return hasHeadroom }
            if precision != other.precision { return precision > other.precision }
            if installed != other.installed { return installed }
            if speed != other.speed { return (speed ?? 0) > (other.speed ?? 0) }
            if bytes != other.bytes { return bytes < other.bytes }
            return id < other.id
        }
    }
}
