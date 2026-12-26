import FritzChatCore
import FritzChatUI
import SwiftUI

/// The inline sidebar and the history popover work on the same sample conversations.
struct SampleThreads: View {
    private struct Project: ChatThreadProject {
        let id: UUID
        let name: String
        let chats: [ChatHistoryItem<UUID>]
    }

    let workspace: SampleWorkspace
    @Binding var editing: SampleProject?
    @State private var target: ChatHistoryItem<UUID>?
    @State private var title = ""
    @State private var renaming = false
    @State private var deleting = false

    var body: some View {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        ProjectChatThreads(
            projects: workspace.projects.map { Project(id: $0.id, name: $0.name, chats: $0.history) },
            selectedProject: workspace.project.id, selectedChat: workspace.chat.id,
            respondingChat: workspace.chat.responding ? workspace.chat.id : nil, action: perform
        )
        .alert("Rename Chat", isPresented: $renaming, presenting: target) { chat in
            TextField("Chat name", text: $title)
            Button("Save") {
                let project = workspace.owner(of: chat.id)
                project?.chats.first { $0.id == chat.id }?.title = trimmed
            }
            .disabled(trimmed.isEmpty)
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete Chat?", isPresented: $deleting, presenting: target) { chat in
            Button("Delete", role: .destructive) {
                workspace.owner(of: chat.id)?.update(chat.id, .delete)
            }
            Button("Cancel", role: .cancel) {}
        } message: { chat in
            Text("“\(chat.title)” will be removed from the sample workspace.")
        }
    }

    private func perform(_ action: ProjectChatThreads<Project>.Action) {
        switch action {
        case .newProject:
            workspace.creatingProject = true
        case .selectProject(let id):
            workspace.selection.wrappedValue = id
        case .editProject(let id):
            editing = workspace.projects.first { $0.id == id }
        case .newChat(let id):
            workspace.selection.wrappedValue = id
            workspace.newChat()
        case .selectChat(let id):
            workspace.selectChat(id)
        case .rename(let item):
            target = item
            title = item.title
            renaming = true
        case .archive(let id):
            workspace.owner(of: id)?.update(id, .archive)
        case .restore(let id):
            workspace.owner(of: id)?.update(id, .restore)
        case .delete(let item):
            target = item
            deleting = true
        }
    }
}
