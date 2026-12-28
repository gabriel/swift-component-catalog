import FritzUI
import SwiftUI

struct CatalogSceneContent: View {
    @SceneStorage("catalog.selection") private var selection = Example.conversation

    var body: some View {
        CatalogBrowser(selection: $selection)
    }
}

struct CatalogBrowser: View {
    @Environment(Samples.self) private var samples
    @Binding private var selection: Example
    @State private var search: String
    @State private var showInspector: Bool
    @State private var revision = 0

    init(selection: Binding<Example>, search: String = "", showInspector: Bool = false) {
        _selection = selection
        _search = State(initialValue: search)
        _showInspector = State(initialValue: showInspector)
    }

    private var results: [Example] { search.isEmpty ? Example.allCases : Example.allCases.filter { $0.info.matches(search) } }
    private var selected: Example? {
        results.contains(selection) ? selection : results.first
    }

    var body: some View {
        @Bindable var samples = samples
        NavigationSplitView {
            List(selection: Binding(get: { selected }, set: { if let value = $0 { selection = value } })) {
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
                    .navigationSplitViewColumnWidth(min: selected == .projectSetup ? ChatLayout.minimumWindowWidth : 420,
                                                    ideal: 800)
                    .toolbar {
                        ToolbarItem(placement: .principal) {
                            Text(selected.info.title)
                                .font(.headline)
                                .padding(.horizontal, 8)
                                .accessibilityAddTraits(.isHeader)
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
                            Button("Copy import \(module.rawValue)", systemImage: "doc.on.doc") {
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
        case .lists: ListsExample()
        case .modelPicker: ModelPickerExample()
        case .providerPicker: ProviderPickerExample()
        case .providerConnection: ProviderConnectionExample()
        case .providers: ProvidersExample(models: samples.models)
        case .catalogs: CatalogsExample(models: samples.models)
        case .downloads: DownloadsExample(models: samples.models)
        case .storage: StorageExample(models: samples.models)
        case .sessions: SessionsExample(models: samples.models)
        case .ollama: OllamaExample(models: samples.models)
        case .connections: ConnectionsExample()
        case .service, .mcp, .remote, .whatsApp: IntegrationExample(example: example)
        case .updates: UpdatesExample(updater: samples.updater)
        }
    }
}

/// Use the same readable column for small examples. Tables and windows get the entire detail area.
struct ExampleColumn<Content: View>: View {
    var minimumWidth: CGFloat = 360
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            // The real provider picker and Ollama panel have fixed widths. Keep all
            // controls reachable when an inspector narrows the detail column.
            let overflows = proxy.size.width < minimumWidth + 56
            ScrollView(overflows ? [.horizontal, .vertical] : .vertical) {
                VStack(alignment: .leading, spacing: 24, content: content)
                    .frame(width: max(minimumWidth, min(660, proxy.size.width - 56)), alignment: .leading)
                    .padding(28)
                    .frame(minWidth: overflows ? proxy.size.width : nil, maxWidth: .infinity,
                           minHeight: proxy.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// A label and its current value on one line. LabeledContent only separates them inside a Form.
struct ExampleValue: View {
    let title: String
    let value: String

    init(_ title: String, value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title)
            Spacer(minLength: 0)
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Outline a popover or sheet that an example shows inline.
    func examplePanel(_ background: Color = .clear) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return self.background(background)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.separator).allowsHitTesting(false) }
    }
}

@MainActor func copySample(_ text: String) -> Bool {
    NSPasteboard.general.clearContents()
    return NSPasteboard.general.setString(text, forType: .string)
}
