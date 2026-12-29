import Foundation

package extension LocalModelMetadata {
    func estimatedMemoryBytes(quantized: Bool) -> Double {
        let cacheBytes = quantized ? kvCacheEstimate?.quantizedBytes : kvCacheEstimate?.standardBytes
        return Double(residentWeightBytes) + Double(cacheBytes ?? 0)
    }

    var discoveryFamily: String {
        let value = family.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "Other" : value
    }
}

package extension LocalModelHardware {
    enum Fit {
        case needsMetal, belowRecommendation, insufficientMemory, mayFit, reducedContext, likely
    }

    /// Runnable asks whether automatic chat can start. Keep the reference
    /// window for the fit label and recommendations, even when chat can adapt.
    func isRunnable(_ model: any LocalModelMetadata, isChat: Bool, quantized: Bool) -> Bool {
        switch fit(for: model, quantized: quantized) {
        case .likely:
            return true
        case .reducedContext:
            guard isChat, let cache = model.kvCacheEstimate, cache.tokens > 0 else { return false }
            // Match ChatWindow.initial in fritz-gguf. Only the cache scales
            // with the window. The loader measures actual buffers at startup.
            let minimum = min(4_096, model.context?.windowTokens ?? cache.tokens)
            let bytes = min(cache.standardBytes, cache.quantizedBytes ?? cache.standardBytes)
            let cacheBytes = (Double(bytes) * Double(minimum) / Double(cache.tokens)).rounded(.up)
            let budget = memoryBudget(requiresMetal: model.requiresMetal)
            return Double(model.residentWeightBytes) + cacheBytes < Double(budget)
        case .needsMetal, .belowRecommendation, .insufficientMemory, .mayFit:
            return false
        }
    }

    func fit(for model: any LocalModelMetadata, quantized: Bool = false) -> Fit {
        if model.requiresMetal && !metalAvailable { return .needsMetal }
        if memoryGB < model.memoryGB { return .belowRecommendation }
        let budget = memoryBudget(requiresMetal: model.requiresMetal)
        if model.residentWeightBytes >= budget {
            let limit = maximumMemoryBudget(requiresMetal: model.requiresMetal)
            return budget > 0 && model.residentWeightBytes < limit ? .mayFit : .insufficientMemory
        }
        // A shorter window can shrink the cache, never the resident weights.
        guard model.estimatedMemoryBytes(quantized: quantized) < Double(budget) else { return .reducedContext }
        return .likely
    }
}

public extension LocalModelHardware {
    /// A recorded run on the same configuration is stronger evidence than
    /// meeting the published requirements. Neither guarantees free RAM now.
    func matchingRun(for model: any LocalModelMetadata) -> LocalModelVerification? {
        guard let chip else { return nil }
        return model.hardwareVerifications?.first {
            $0.chip == chip && $0.memoryGB == memoryGB && !$0.measurements.isEmpty
        }
    }

    /// The For This Mac sort and the compact chat picker share this ranking.
    /// A host can also supply reference listings with no downloadable pin.
    func recommendations<Item>(
        from items: [Item], quantized: (Item) -> Bool = { _ in false },
        model: (Item) -> (any LocalModelMetadata)?
    ) -> (picks: [Item], remaining: [Item]) {
        let ranked = items.map { ($0, Rank(model($0), on: self, quantized: quantized($0))) }
            .sorted { $0.1.precedes($1.1) }
        var families = Set<String>()
        var picks: [Item] = []
        var remaining: [Item] = []
        for (item, rank) in ranked {
            if picks.count < 3, rank.isPick, let family = model(item)?.discoveryFamily,
               families.insert(family.lowercased()).inserted {
                picks.append(item)
            } else {
                remaining.append(item)
            }
        }
        return (picks, remaining)
    }
}

private struct Rank {
    let meetsRequirements: Bool
    let verifiedHere: Bool
    let checks: Int?
    let release: String
    let name: String
    let isPick: Bool

    init(_ model: (any LocalModelMetadata)?, on hardware: LocalModelHardware, quantized: Bool) {
        meetsRequirements = model.map { hardware.fit(for: $0, quantized: quantized) == .likely } ?? false
        verifiedHere = model.map { hardware.matchingRun(for: $0) != nil } ?? false
        checks = model?.localEvaluation?.chatChecksPassed
        release = model?.releaseDate ?? ""
        name = model?.name ?? ""
        isPick = meetsRequirements && checks == 3 && model?.runtimeVerified != false && model?.isArchived != true
    }

    // Keep untested downloads between positive evidence and observed failures.
    private var evidence: Int { checks.map { $0 * 2 } ?? 3 }

    func precedes(_ rhs: Self) -> Bool {
        if meetsRequirements != rhs.meetsRequirements { return meetsRequirements }
        if evidence != rhs.evidence { return evidence > rhs.evidence }
        if verifiedHere != rhs.verifiedHere { return verifiedHere }
        if release != rhs.release { return release > rhs.release }
        return name.localizedStandardCompare(rhs.name) == .orderedAscending
    }
}
