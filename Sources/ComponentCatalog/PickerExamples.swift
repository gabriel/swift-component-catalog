import FritzChatCore
import FritzModelCore
import FritzUI
import SwiftUI

@MainActor enum SamplePicker {
    static let models: [ModelPickerItem<String>] = [
        .init(id: "coast", value: "coast", displayName: "Coast 4B", modelID: "coast-4b",
              provider: .init(.fritz), isInstalled: true, details: "4B · 3 GB"),
        .init(id: "summit", value: "summit", displayName: "Summit 8B", modelID: "summit-8b",
              provider: .init(.fritz), details: "8B · 5 GB"),
        .init(id: "dawn", value: "dawn", displayName: "Dawn", modelID: "dawn",
              provider: .init(.anthropic), sourceName: "Writing"),
        .init(id: "grove", value: "grove", displayName: "Grove", modelID: "grove",
              provider: .init(.openAI), sourceName: "Planning"),
        .init(id: "bay", value: "bay", displayName: "Bay", modelID: "bay",
              provider: .init(.openAI), isRecommended: false),
    ]

    static func name(_ id: String?) -> String? { models.first { $0.id == id }?.displayName }
}

struct SampleModelButton: View {
    @Binding var selection: String?
    @State private var presented = false

    var body: some View {
        ChatModelPickerButton(title: SamplePicker.name(selection), isPresented: $presented) {
            SampleModelPicker(selection: $selection) { presented = false }
        }
    }
}

struct SampleModelPicker: View {
    @Binding var selection: String?
    var dismiss: () -> Void
    @State private var effort: ChatReasoningEffort = .medium
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ChatModelConfiguration(efforts: [.low, .medium, .high], defaultEffort: .medium, selectedEffort: $effort) {
            ModelPickerPopover(
                models: SamplePicker.models, recentModels: Array(SamplePicker.models.prefix(2)),
                modelProviders: [], selectedModelID: selection, runningModelID: "coast",
                selectModel: { selection = $0.value; dismiss() },
                configureModels: { dismiss(); openWindow(id: "remote-models") },
                configureLocalModels: { dismiss(); openWindow(id: "local-models") }
            )
        }
    }
}

struct ModelPickerExample: View {
    @State private var selected: String? = "coast"
    @State private var orchestration = false
    @State private var decision: String?
    private let decisions = [ModelPickerItem(id: "ridge", value: "ridge", displayName: "Ridge",
                                              modelID: "ridge", provider: PickerProvider(.jev))]
    @State private var useAccent = false

    var body: some View {
        ExampleColumn(minimumWidth: 440) {
            HStack {
                SampleModelButton(selection: $selected)
                Spacer()
                OrchestrationButton { orchestration = true }
                    .popover(isPresented: $orchestration) {
                        ModelPickerField("Decision model", models: decisions, selectedModelID: decision, showsFilters: false) {
                            decision = $0
                        }
                        .padding()
                    }
            }
            ModelPickerField("Chat model", models: SamplePicker.models, selectedModelID: selected) { selected = $0 }
            Toggle("Accent selection", isOn: $useAccent)
            SampleModelPicker(selection: $selected, dismiss: {})
                .examplePanel()
                .frame(maxWidth: .infinity)
        }
        .fritzPickerStyle(.init(selectionFill: useAccent ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.11)))
    }
}

struct ProviderPickerExample: View {
    private static let categories: [PickerCategory] = [
        .all,
        .init(id: "llm", title: "LLMs", help: "Show language models"),
        .init(id: "decision", title: "Decision Models", help: "Show decision models"),
    ]
    private static let providers = AIProviderPreset.allCases.map { preset in
        ProviderPickerItem(id: preset.id, value: preset, name: preset.displayName,
                           categoryIDs: [preset.category == .llm ? "llm" : "decision"])
    }
    @State private var selection = Self.providers[0]

    var body: some View {
        ExampleColumn(minimumWidth: 500) {
            ProviderPicker(selection: selection, providers: Self.providers, categories: Self.categories) { selection = $0 }
            ProviderPickerContent(selection: selection, categories: Self.categories, providers: Self.providers) {
                selection = $0
            }
            .examplePanel()
            .frame(maxWidth: .infinity)
        }
    }
}
