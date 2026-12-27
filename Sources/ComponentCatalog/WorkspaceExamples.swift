import Bonsplit
import FritzChatCore
import FritzUI
import SwiftUI

@MainActor @Observable
final class SampleProject: Identifiable {
    let id = UUID()
    var name: String
    private(set) var chats: [SampleChat]
    private(set) var chat: SampleChat

    init(_ name: String, chat: SampleChat, history: [SampleChat] = []) {
        self.name = name
        self.chat = chat
        chats = [chat] + history
    }

    var history: [ChatHistoryItem<UUID>] {
        chats.map { ChatHistoryItem(id: $0.id, title: $0.title, updated: $0.created, archived: $0.archived) }
    }

    func newChat() {
        let next = SampleChat("New Chat", populated: false)
        next.modelID = chat.modelID
        chats.insert(next, at: 0)
        chat = next
    }

    func select(_ id: UUID) {
        if let selected = chats.first(where: { $0.id == id }) { chat = selected }
    }

    func update(_ id: UUID, _ action: ChatHistoryAction) {
        guard let item = chats.first(where: { $0.id == id }) else { return }
        switch action {
        case .archive: item.archived = true
        case .restore: item.archived = false
        case .delete: chats.removeAll { $0.id == id }
        }
        if id == chat.id, action != .restore {
            if let remaining = chats.first(where: { !$0.archived }) {
                chat = remaining
            } else {
                newChat()
            }
        }
    }
}

@MainActor @Observable
final class SampleWorkspace {
    var projects: [SampleProject]
    var project: SampleProject
    var projectItems: [ChatProjectItem<UUID>] { projects.map { ChatProjectItem(id: $0.id, name: $0.name) } }
    var chat: SampleChat { project.chat }
    var creatingProject = false
    var showsThreads = false

    init() {
        let notes = SampleChat("Earlier notes")
        notes.archived = true
        let weekend = SampleProject("Weekend plans", chat: SampleChat(), history: [SampleChat("Packing list"), notes])
        project = weekend
        projects = [weekend, SampleProject("Field journal", chat: SampleChat("New Chat", populated: false))]
    }

    func newChat() { project.newChat() }

    func owner(of chatID: UUID) -> SampleProject? {
        projects.first { project in project.chats.contains { $0.id == chatID } }
    }

    func selectChat(_ id: UUID) {
        guard let owner = owner(of: id) else { return }
        owner.select(id)
        project = owner
    }

    func create(_ name: String, modelID: String) {
        let next = SampleProject(name, chat: SampleChat("New Chat", populated: false))
        next.chat.modelID = modelID
        projects.append(next)
        project = next
        creatingProject = false
    }

    var selection: Binding<UUID?> {
        Binding(get: { self.project.id }, set: { id in
            if let project = self.projects.first(where: { $0.id == id }) { self.project = project }
        })
    }
}

struct WorkspaceDemo: View {
    @Bindable var workspace: SampleWorkspace
    @State private var showsHistory = false
    @State private var editing: SampleProject?

    var body: some View {
        if workspace.creatingProject {
            ProjectSetupExample(create: workspace.create, cancel: { workspace.creatingProject = false })
        } else {
            Group {
                if workspace.showsThreads {
                    NavigationSplitView {
                        SampleThreads(workspace: workspace, editing: $editing)
                            .navigationSplitViewColumnWidth(min: 195, ideal: 255, max: 380)
                    } detail: {
                        conversation
                    }
                } else {
                    ChatProjectsSplitView(
                        projects: workspace.projectItems,
                        selection: workspace.selection, create: { workspace.creatingProject = true },
                        edit: { id in editing = workspace.projects.first { $0.id == id } }
                    ) {
                        conversation
                    }
                }
            }
            .sheet(item: $editing) { EditProject(project: $0) }
        }
    }

    private var conversation: some View {
        ChatSurface(chat: workspace.chat)
            .id(workspace.chat.id)
            .chatDetailSurface()
            .toolbar {
                ChatWorkspaceToolbar(projectName: workspace.project.name, canStart: true, canSwitch: true,
                                     newChat: workspace.newChat, showsHistory: $showsHistory) {
                    SampleHistory(project: workspace.project)
                } actions: {
                    SampleModelButton(selection: Binding(get: { workspace.chat.modelID },
                                                         set: { workspace.chat.modelID = $0 }))
                }
            }
    }
}

private struct SampleHistory: View {
    let project: SampleProject

    var body: some View {
        ChatHistoryPopover(canSwitch: true) {
            project.history
        } select: { id in
            project.select(id)
        } update: { id, action in
            project.update(id, action)
        }
    }
}

private struct EditProject: View {
    let project: SampleProject
    @State private var name: String
    @Environment(\.dismiss) private var dismiss

    init(project: SampleProject) {
        self.project = project
        _name = State(initialValue: project.name)
    }

    var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        ChatProjectSettings(error: nil) {
            ChatProjectDetails(name: $name)
        } actions: {
            FritzButton("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            FritzButton("Save", isPrimary: true) {
                project.name = trimmed
                dismiss()
            }
            .disabled(trimmed.isEmpty)
            .keyboardShortcut(.defaultAction)
        }
    }
}

struct ProjectsExample: View {
    @Bindable var workspace: SampleWorkspace
    @Environment(\.openWindow) private var openWindow
    @State private var editing: SampleProject?
    @State private var showsHistory = false

    var body: some View {
        ExampleColumn(minimumWidth: 485) {
            HStack {
                ChatNewProjectButton {
                    workspace.creatingProject = true
                    openWindow(id: "main")
                }
                Spacer()
                Picker("Sidebar", selection: $workspace.showsThreads) {
                    Text("Projects").tag(false)
                    Text("Chat Threads").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
                FritzButton("Open Workspace", isPrimary: true) { openWindow(id: "main") }
            }
            Divider()
            HStack(alignment: .top, spacing: 16) {
                ChatProjectsSidebar(projects: workspace.projectItems, selection: workspace.selection) { id in
                    editing = workspace.projects.first { $0.id == id }
                }
                .frame(width: ChatLayout.idealSidebarWidth)
                .examplePanel()
                Divider()
                VStack(alignment: .leading, spacing: 14) {
                    Text(workspace.project.name).font(.headline)
                    ExampleValue("Current chat", value: workspace.chat.title)
                    HStack {
                        FritzButton("New Chat", action: workspace.newChat)
                        FritzButton("Previous Chats") { showsHistory = true }
                            .popover(isPresented: $showsHistory) { SampleHistory(project: workspace.project) }
                    }
                }
                .padding(.top, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 220)
        }
        .sheet(item: $editing) { EditProject(project: $0) }
    }
}

struct ProjectSetupExample: View {
    var create: ((String, String) -> Void)?
    var cancel: (() -> Void)?
    @State private var name = "Coastal walks"
    @State private var model: String? = "coast"
    @State private var choosing = false
    @State private var finished = false

    var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if finished {
            ContentUnavailableView {
                Label(trimmed, systemImage: "checkmark.circle")
            } description: {
                Text(SamplePicker.name(model) ?? "")
            } actions: {
                FritzButton("Set Up Another Project") {
                    finished = false
                    choosing = false
                    name = ""
                }
            }
        } else {
            ChatProjectSetup(name: trimmed, firstProject: create == nil, choosingModel: choosing,
                             canContinue: !trimmed.isEmpty, error: nil,
                             next: { choosing = true }, back: { choosing = false }) {
                if choosing {
                    Section {
                        ModelPickerField("Model", models: SamplePicker.models, selectedModelID: model) { model = $0 }
                    }
                } else {
                    ChatProjectDetails(name: $name)
                }
            } actions: {
                FritzButton("Create Project", isPrimary: true) {
                    if let model {
                        if let create { create(trimmed, model) } else { finished = true }
                    }
                }
                .disabled(model == nil)
                .keyboardShortcut(.defaultAction)
            } secondary: {
                if let cancel {
                    FritzButton("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                }
            }
        }
    }
}

@MainActor final class SampleTabs {
    let strip = BonsplitController(configuration: .singlePane)
    let split = BonsplitController()

    init() {
        // Each controller starts with a selected Welcome tab.
        if let first = strip.allTabIds.first { strip.updateTab(first, title: "Field notes", icon: "doc.text") }
        strip.createTab(title: "Trail map", icon: "map")
        strip.createTab(title: "Packing list", icon: "checklist")
        if let first = split.allTabIds.first { split.updateTab(first, title: "Saturday", icon: "sunrise") }
        split.splitPane(orientation: .horizontal, withTab: .init(title: "Sunday", icon: "sun.max"))
    }
}

struct TabsExample: View {
    @State private var tabs = SampleTabs()
    private var strip: BonsplitController { tabs.strip }
    private var split: BonsplitController { tabs.split }
    @State private var serial = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Tab bar").font(.headline)
            BonsplitTabBar(controller: strip, createTab: { add(to: strip) })
                .clipShape(.rect(cornerRadius: 8))
            HStack {
                Text("Split panes").font(.headline)
                Spacer()
                FritzButton("Split Right") { divide(.horizontal) }
                FritzButton("Split Below") { divide(.vertical) }
                BonsplitNewTabButton("New Tab") { add(to: split) }
                    .clipShape(.rect(cornerRadius: 8))
            }
            BonsplitView(controller: split) { tab, _ in
                Label(tab.title, systemImage: tab.icon ?? "doc.text")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).stroke(.separator) }
        }
        .padding(24)
    }

    private func add(to controller: BonsplitController, pane: PaneID? = nil) {
        _ = controller.createTab(title: "Note \(serial)", inPane: pane)
        serial += 1
    }

    private func divide(_ direction: SplitOrientation) {
        if let pane = split.splitPane(orientation: direction) { add(to: split, pane: pane) }
    }
}
