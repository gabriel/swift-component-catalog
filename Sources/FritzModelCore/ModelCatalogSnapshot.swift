import Foundation
import FritzChatCore
import ModelCatalog
import Observation
import Synchronization

/// All typed projections must decode before either the UI or the agent may
/// adopt a release. The bundled snapshot stays available offline at first run.
struct ModelCatalogSnapshot: Decodable, Sendable {
    let native: NativeModelDescriptor.Inventories
    let guidance: [String: [String: ModelGuidance.Entry]]
    let openAI: [String: OpenAIModelCatalog.Entry]
    let pricing: RemoteModelIndex
    private let decisions: [String: Decision]
    private struct Decision: Decodable, Sendable { let id: String; let name: String }
    private struct Decisions: Decodable { let remote_decision: [String: Decision] }

    init(from decoder: any Decoder) throws {
        native = try NativeModelDescriptor.Inventories(from: decoder)
        guidance = try ModelGuidance.entries(from: decoder)
        openAI = try OpenAIModelCatalog.models(from: decoder)
        pricing = try RemoteModelIndex(from: decoder)
        decisions = try Decisions(from: decoder).remote_decision
        for key in [AIProviderKind.openAIDecisions.rawValue, AIProviderKind.jev.rawValue] {
            guard let entry = decisions[key], !entry.id.isEmpty, !entry.name.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
        }
    }

    func decisionModel(for provider: AIProviderKind) -> DiscoveredAIModel {
        guard let decision = decisions[provider.rawValue] else {
            preconditionFailure("Unknown decision provider \(provider.rawValue)")
        }
        return DiscoveredAIModel(id: decision.id, displayName: decision.name)
    }

    static let bundled: Self = {
        do { return try PinnedCatalog.decode(Self.self) }
        catch { preconditionFailure("Invalid bundled model catalog: \(error)") }
    }()

    static let active = ActiveModelCatalog(bundled)
    static var current: Self { active.snapshot }
}

/// Only a signed catalog release can become the app-wide model snapshot. The host
/// prepares it before asking its runtime to activate the same version.
public struct VerifiedModelCatalog: Sendable {
    private let snapshot: ModelCatalogSnapshot

    public init(_ release: NativeCatalogRelease) throws {
        snapshot = try JSONDecoder().decode(ModelCatalogSnapshot.self, from: release.data)
    }

    @concurrent public static func prepare(_ release: NativeCatalogRelease) async throws -> Self {
        try Self(release)
    }

    @MainActor public func install() -> RemoteModelIndex {
        ModelCatalogSnapshot.active.install(snapshot)
        return snapshot.pricing
    }
}

/// Synchronous model lookups also run off the main actor. Track reads from
/// SwiftUI and replace the complete immutable snapshot on the main actor.
final class ActiveModelCatalog: Observable, Sendable {
    private let registrar = ObservationRegistrar()
    private let value: Mutex<ModelCatalogSnapshot>

    init(_ snapshot: ModelCatalogSnapshot) { value = Mutex(snapshot) }

    var snapshot: ModelCatalogSnapshot {
        registrar.access(self, keyPath: \.snapshot)
        return value.withLock { $0 }
    }

    @MainActor func install(_ next: ModelCatalogSnapshot) {
        guard next.pricing.version > snapshot.pricing.version else { return }
        registrar.withMutation(of: self, keyPath: \.snapshot) {
            value.withLock { $0 = next }
        }
    }
}
