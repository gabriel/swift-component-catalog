import FritzUI
import SwiftUI

struct CatalogBrowser: View {
    @Environment(Samples.self) private var samples
    @SceneStorage("catalog.selection") private var savedSelection = Example.conversation.rawValue
    @State private var search = ""
    @State private var showInspector = false
    @State private var revision = 0

    private var results: [Example] { search.isEmpty ? Example.allCases : Example.allCases.filter { $0.info.matches(search) } }
    private var selected: Example? {
        if let selection = Example(rawValue: savedSelection), results.contains(selection) { return selection }
        return results.first
    }

    var body: some View {
        @Bindable var samples = samples
        NavigationSplitView {
            List(selection: Binding(get: { selected }, set: { if let value = $0 { savedSelection = value.rawValue } })) {
                ForEach(ExampleGroup.allCases, id: \.self) { group in
                    let entries = results.filter { $0.info.group == group }
                    if !entries.isEmpty {
                        Section(group.rawValue) {
                            ForEach(entries) { entry in
                                Label(entry.info.title, systemImage: entry.info.icon).tag(entry)
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .searchable(text: $search, placement: .sidebar, prompt: "Search components")
            .navigationSplitViewColumnWidth(min: 205, ideal: 238, max: 340)
        } detail: {
            if let selected {
                ExampleView(example: selected, samples: samples)
                    .id("\(selected.rawValue)-\(revision)")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(FritzWindowStyle.contentBackground)
                    .chatDetailSurface()
                    .toolbar {
                        ToolbarItem(placement: .principal) {
                            Text(selected.info.title).font(.headline).accessibilityAddTraits(.isHeader)
                        }
                        ToolbarItemGroup(placement: .primaryAction) {
                            Picker("Appearance", selection: $samples.appearance) {
                                ForEach(AppAppearance.allCases, id: \.self) { option in
                                    Text(option.title).tag(option)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .fixedSize()

                            Button("Reset Example", systemImage: "arrow.counterclockwise") {
                                samples.reset(selected)
                                revision += 1
                            }
                            .help("Reset example data")
                            .keyboardShortcut("r")

                            Toggle("Component Inspector", systemImage: "sidebar.right", isOn: $showInspector)
                                .help("Show Swift modules and types")
                                .keyboardShortcut("i", modifiers: [.command, .option])
                        }
                    }
                    .inspector(isPresented: $showInspector) {
                        ComponentInspector(info: selected.info)
                            .inspectorColumnWidth(min: 230, ideal: 270, max: 380)
                    }
            } else {
                ContentUnavailableView.search(text: search)
            }
        }
        .frame(minWidth: 820, minHeight: 560)
    }
}

private struct ComponentInspector: View {
    let info: ExampleInfo

    var body: some View {
        List {
            ForEach(Library.allCases, id: \.self) { module in
                if let names = info.symbols[module] {
                    Section {
                        ForEach(names, id: \.self) { symbol in
                            Text(symbol).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        }
                    } header: {
                        HStack {
                            Text(module.rawValue)
                            Spacer()
                            Button("Copy import", systemImage: "doc.on.doc") {
                                _ = copySample("import \(module.rawValue)")
                            }
                            .buttonStyle(.borderless)
                            .labelStyle(.iconOnly)
                            .help("Copy import \(module.rawValue)")
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .navigationTitle("Components")
    }
}

struct ExampleView: View {
    let example: Example
    let samples: Samples

    var body: some View {
        switch example {
        case .conversation: ConversationExample()
        case .composer: ComposerExample()
        case .messages: MessagesExample()
        case .activity: ActivityExample()
        case .markdown: MarkdownExample()
        case .projects: ProjectsExample(workspace: samples.workspace)
        case .projectSetup: ProjectSetupExample()
        case .tabs: TabsExample()
        case .buttons: ButtonsExample()
        case .dialogs: DialogsExample()
        case .search: SearchExample()
        case .modelPicker: ModelPickerExample()
        case .providerPicker: ProviderPickerExample()
        case .providers: ProvidersExample(models: samples.models)
        case .catalogs: CatalogsExample(models: samples.models)
        case .downloads: DownloadsExample(models: samples.models)
        case .storage: StorageExample(models: samples.models)
        case .sessions: SessionsExample(models: samples.models)
        case .ollama: OllamaExample(models: samples.models)
        case .service, .mcp, .remote, .whatsApp: IntegrationExample(example: example)
        case .updates: UpdatesExample(updater: samples.updater)
        }
    }
}

/// Use the same readable column for small examples. Tables and windows get the entire detail area.
struct ExampleColumn<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24, content: content)
                .frame(maxWidth: 660, alignment: .leading)
                .padding(28)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

@MainActor func copySample(_ text: String) -> Bool {
    NSPasteboard.general.clearContents()
    return NSPasteboard.general.setString(text, forType: .string)
}
