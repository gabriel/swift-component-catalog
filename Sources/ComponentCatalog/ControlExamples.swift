import FritzUI
import SwiftUI

struct ButtonsExample: View {
    @State private var enabled = true
    @State private var size: ControlSize = .regular
    @State private var lastAction = "None"

    var body: some View {
        ExampleColumn {
            HStack {
                Picker("Size", selection: $size) {
                    Text("Small").tag(ControlSize.small)
                    Text("Regular").tag(ControlSize.regular)
                    Text("Large").tag(ControlSize.large)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                Spacer()
                Toggle("Enabled", isOn: $enabled).toggleStyle(.switch)
            }
            Divider()
            VStack(alignment: .leading, spacing: 20) {
                Text("Standalone actions").font(.headline)
                HStack {
                    FritzButton("Save", isPrimary: true) { lastAction = "Save" }
                    FritzButton("Cancel") { lastAction = "Cancel" }
                    FritzButton("Delete", role: .destructive) { lastAction = "Delete" }
                }
                HStack {
                    FritzIconButton("Add", systemImage: "plus", isPrimary: true) { lastAction = "Add" }
                    FritzIconButton("Archive", systemImage: "archivebox") { lastAction = "Archive" }
                    FritzIconMenu("More", systemImage: "ellipsis") {
                        Button("Rename") { lastAction = "Rename" }
                        Button("Duplicate") { lastAction = "Duplicate" }
                    }
                }
                .modifier(FritzGlassControlGroup())
                Divider()
                Text("Embedded controls").font(.headline)
                WrappingHStackLayout(spacing: 10) {
                    Button("Content") { lastAction = "Content" }.buttonStyle(FritzButtonStyle(.content))
                    Button("Primary") { lastAction = "Primary" }.buttonStyle(FritzButtonStyle(.primary))
                    Button("Inline") { lastAction = "Inline" }.buttonStyle(FritzButtonStyle(.inline))
                    Button("Link") { lastAction = "Link" }.buttonStyle(FritzButtonStyle(.link))
                    Button("Toolbar") { lastAction = "Toolbar" }.buttonStyle(FritzButtonStyle(.toolbar))
                    Button("Panel") { lastAction = "Panel" }.buttonStyle(FritzButtonStyle(.panel))
                    Button("Favorite", systemImage: "star") { lastAction = "Favorite" }
                        .modifier(FritzPanelIconControl(isEmphasized: lastAction == "Favorite"))
                }
                Divider()
                Text("Form actions").font(.headline)
                FritzFormActions {
                    FritzButton("Revert") { lastAction = "Revert" }
                    FritzButton("Apply", isPrimary: true) { lastAction = "Apply" }
                }
            }
            .disabled(!enabled)
            .fritzButtonSize(size)
            .controlSize(size)
            ExampleValue("Last action", value: lastAction)
        }
    }
}

struct DialogsExample: View {
    @State private var presented = false
    @State private var separated = true
    @State private var title = true
    @State private var value = "Coastal walks"
    @State private var draft = ""

    var body: some View {
        ExampleColumn {
            Toggle("Title", isOn: $title)
            Toggle("Separate actions", isOn: $separated)
            Divider()
            ExampleValue("Project", value: value)
            FritzButton("Rename Project…", isPrimary: true) {
                draft = value
                presented = true
            }
        }
        .sheet(isPresented: $presented) {
            let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            FritzDialog(title ? "Rename Project" : nil, separatesActions: separated) {
                VStack(alignment: .leading) {
                    TextField("Project name", text: $draft).textFieldStyle(.roundedBorder)
                    if trimmed.isEmpty { Text("A project name is required.").foregroundStyle(FritzStatusColor.failure) }
                }
                .padding(.horizontal, 24)
            } actions: {
                FritzButton("Cancel") { presented = false }.keyboardShortcut(.cancelAction)
                FritzButton("Rename", isPrimary: true) {
                    value = trimmed
                    presented = false
                }
                .disabled(trimmed.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
            .frame(width: 420)
            .padding(.vertical, 16)
            .fritzFittedSheet()
        }
    }
}

struct SearchExample: View {
    @State private var query = ""
    @State private var spacing: CGFloat = 8
    @State private var selected = Set<String>()
    private let labels = ["Trail map", "Itinerary", "Field notes", "Packing list", "Wildlife", "Route options",
                          "Weekend", "Weather", "Trail conditions", "Travel times", "Coast", "National parks"]

    var body: some View {
        let matches = labels.filter { query.isEmpty || $0.localizedStandardContains(query) }
        ExampleColumn {
            FritzSearchField("Search tags", text: $query)
            HStack {
                Text("Spacing").settingsInfo("Distance between adjacent tags in points.")
                Slider(value: $spacing, in: 0...22, step: 1).labelsHidden().accessibilityLabel("Tag spacing")
                Text("\(Int(spacing)) pt").monospacedDigit().frame(width: 42)
            }
            Divider()
            if matches.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                WrappingHStackLayout(spacing: spacing) {
                    ForEach(matches, id: \.self) { label in
                        FritzButton(isPrimary: selected.contains(label)) {
                            if !selected.insert(label).inserted { selected.remove(label) }
                        } label: {
                            Text(label)
                        }
                        .accessibilityAddTraits(selected.contains(label) ? .isSelected : [])
                    }
                }
            }
            ExampleValue("Selected tags", value: "\(selected.count)")
        }
    }
}

struct ListsExample: View {
    @State private var selected: String? = SamplePicker.models.first?.id
    @State private var showTable: Bool
    @State private var useCustomBackground = false

    init(showTable: Bool = false) {
        _showTable = State(initialValue: showTable)
    }

    var body: some View {
        VStack(spacing: 0) {
            ModelManagementHeader("Models", description: SamplePicker.name(selected)) {
                Picker("Layout", selection: $showTable) {
                    Text("List").tag(false)
                    Text("Table").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
            Group {
                if showTable {
                    Table(SamplePicker.models, selection: $selected) {
                        TableColumn("Model", value: \.displayName)
                        TableColumn("Identifier", value: \.modelID)
                    }
                } else {
                    List(SamplePicker.models, selection: $selected) { model in
                        LabeledContent(model.displayName, value: model.modelID)
                    }
                    .listStyle(.inset)
                }
            }
            .fritzListSurface(background: useCustomBackground ? FritzWindowStyle.contentBackground : nil)
            Toggle("Use window background", isOn: $useCustomBackground)
                .padding()
        }
    }
}
