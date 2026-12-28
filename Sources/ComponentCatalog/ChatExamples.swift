import FritzChatCore
import FritzChatMarkdown
import FritzModelCore
import FritzUI
import SwiftUI

@MainActor @Observable
final class SampleChat: Identifiable {
    struct Turn: Identifiable {
        let id = UUID()
        let prompt: String
        var reply: String
        var interrupted = false
    }

    static let question = "Can you turn the field notes into a short plan for Saturday?"
    static let answer = """
        **Saturday · Point Reyes**

        Leave by **8 AM** to reach the trailhead before the parking lot fills.

        1. Start at Bear Valley and walk to the coast.
        2. Stop for lunch at the overlook.
        3. Take the return trail by 2 PM.

        Pack a windbreaker, water, and the paper map.
        """

    let id = UUID()
    let created = Date()
    var title: String
    var archived = false
    var modelID: String? = "coast"
    var turns: [Turn]
    var draft = ChatMentionDraft()
    var request: UUID?
    var responding: Bool { request != nil }
    let mentions = ChatMentionRegistry()
    var mentionError: String?

    init(_ title: String = "Saturday on the coast", populated: Bool = true) {
        self.title = title
        turns = populated ? [Turn(prompt: Self.question, reply: Self.answer)] : []
        do {
            try mentions.register(source: "catalog", items: [
                .init(id: .init(source: "catalog", value: "notes"), name: "Field notes", kind: .artifact, detail: "Notes.md"),
                .init(id: .init(source: "catalog", value: "trail"), name: "Trail map", kind: .webPage, detail: "Point Reyes"),
            ])
        } catch {
            mentionError = error.localizedDescription
        }
    }

    var canSend: Bool { !responding && !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func send() {
        guard canSend else { return }
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if turns.isEmpty { title = String(text.prefix(42)) }
        turns.append(Turn(prompt: text, reply: ""))
        request = turns.last?.id
        draft = ChatMentionDraft()
    }

    func respond(to id: UUID) async {
        let parts = ["This is a sample response. ", "The conversation stays in this window. ",
                     "You can edit the next message, switch models, or start another chat."]
        for part in parts {
            do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
            guard request == id, let index = turns.firstIndex(where: { $0.id == id }) else { return }
            turns[index].reply += part
        }
        request = nil
    }

    func stop() {
        guard let id = request else { return }
        request = nil
        if let index = turns.firstIndex(where: { $0.id == id }) { turns[index].interrupted = true }
    }

    static let usage = ChatResponseUsageSummary(
        usage: .init(calls: [.init(reported: true, inputTokens: 1_204, outputTokens: 132,
                                  totalTokens: 1_336, cachedInputTokens: 768)]),
        modelName: "Sample model", costUSD: 0.0032, costSource: "provider"
    )
}

struct ConversationExample: View {
    @State private var chat = SampleChat()
    var body: some View {
        ChatSurface(chat: chat)
    }
}

struct ChatSurface: View {
    @Bindable var chat: SampleChat
    @State private var transcript = ChatTranscript(idType: UUID.self)
    @FocusState private var focused: Bool

    var body: some View {
        ChatConversation(transcript: transcript, isResponding: chat.responding) {
            ForEach(chat.turns) { turn in
                VStack(alignment: .leading, spacing: 18) {
                    ChatUserMessage(content: turn.prompt)
                    if !turn.reply.isEmpty {
                        ChatAssistantMessage(copy: { copySample(turn.reply) }, usage: SampleChat.usage) {
                            ChatMarkdown(turn.reply, allowsAttachments: false)
                        }
                    }
                    if turn.interrupted { ChatStatusMessage(content: "Response interrupted") }
                }
                .id(turn.id)
            }
            if chat.responding { ChatActivityIndicator(label: "Writing sample reply") }
        } composer: {
            ChatComposer(
                mentions: $chat.draft, registry: chat.mentions, placeholder: "Message · @ to mention a sample",
                canSend: chat.canSend, isResponding: chat.responding, isFocused: $focused,
                background: FritzWindowStyle.chatInputBackground, cornerRadius: FritzWindowStyle.cornerRadius,
                send: chat.send, stop: chat.stop
            ) {
                SampleModelButton(selection: $chat.modelID)
            }
        }
        .overlay {
            if chat.turns.isEmpty {
                ChatStartScreenLayout(composerHeight: 110) {
                    ContentUnavailableView("New Chat", systemImage: "bubble.left.and.text.bubble.right",
                                           description: Text("Sample replies · Offline"))
                }
                .allowsHitTesting(false)
            }
        }
        .task(id: chat.request) {
            if let request = chat.request { await chat.respond(to: request) }
        }
        .onDisappear { chat.stop() }
    }
}

struct ComposerExample: View {
    @State private var chat = SampleChat(populated: false)
    @State private var chooseModel = false
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var chat = chat
        ExampleColumn {
            Text("Draft").font(.headline)
            ChatComposer(
                mentions: $chat.draft, registry: chat.mentions, placeholder: "Try @Field notes",
                canSend: chat.canSend, isResponding: chat.responding, isFocused: $focused,
                background: FritzWindowStyle.chatInputBackground, cornerRadius: FritzWindowStyle.cornerRadius,
                send: chat.send, stop: chat.stop,
                attach: {
                    guard let item = chat.mentions.items.first else { return }
                    _ = chat.draft.insert(item, replacing: NSRange(location: chat.draft.text.utf16.count, length: 0))
                    focused = true
                }
            ) {
                SampleModelButton(selection: $chat.modelID)
            }
            if let error = chat.mentionError { ChatErrorMessage(content: error) }
            ExampleValue("References", value: chat.draft.references.map(\.item.name).joined(separator: ", ").nonEmpty ?? "None")
            Divider()
            Text("Before model selection").font(.headline)
            ChatProviderSetupButton { chooseModel = true }
                .popover(isPresented: $chooseModel) {
                    SampleModelPicker(selection: $selectedModel) { chooseModel = false }
                }
            if let model = SamplePicker.name(selectedModel) { Text(model).foregroundStyle(.secondary) }
            if let last = chat.turns.last {
                ChatUserMessage(content: last.prompt)
                if chat.responding { ChatActivityIndicator(label: "Responding") }
                if last.interrupted { ChatStatusMessage(content: "Response interrupted") }
                if !last.reply.isEmpty { Text(last.reply).chatTextSelection() }
            }
        }
        .task(id: chat.request) {
            if let request = chat.request { await chat.respond(to: request) }
        }
    }

    @State private var selectedModel: String?
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

struct MessagesExample: View {
    @State private var showError = true
    @State private var partial = false

    var body: some View {
        ExampleColumn {
            ChatUserMessage(content: "How far is the overlook?")
            ChatAssistantMessage(copy: { copySample("About 2 miles from the trailhead.") }, usage: SampleChat.usage) {
                Text("About **2 miles** from the trailhead.").chatTextSelection()
            }
            ChatReply(copy: { copySample("Allow an hour each way.") }) {
                Text("Allow an hour each way.").chatTextSelection()
            }
            ChatStatusMessage(content: "Earlier messages summarized")
            if showError {
                ChatErrorMessage(content: "The sample provider is offline.", onDismiss: { showError = false })
            } else {
                FritzButton("Show Error") { showError = true }
            }
            Divider()
            Toggle("Missing usage data", isOn: $partial)
            ChatResponseUsageFooter(summary: partial
                ? .init(usage: .init(), modelName: "Offline", costUSD: nil, costSource: nil)
                : SampleChat.usage)
        }
    }
}

struct ActivityExample: View {
    @State private var running = true
    private var tasks: [ChatActivity] {
        [
            .init(id: "notes", title: "Read field notes", detail: "Notes.md", status: .completed,
                  hasDetails: true, systemImage: "doc.text"),
            .init(id: "map", title: "Check trail map", status: running ? .running : .completed,
                  hasDetails: true, systemImage: "map"),
            .init(id: "weather", title: "Check weather", detail: "Offline", status: .failed,
                  hasDetails: true, systemImage: "cloud"),
            .init(id: "write", title: "Update itinerary", status: .interrupted, systemImage: "square.and.pencil"),
        ]
    }

    var body: some View {
        ExampleColumn {
            Toggle("In progress", isOn: $running).toggleStyle(.switch)
            ChatActivityRow(activities: tasks, showsHeading: running, details: details)
            Divider()
            ChatCompletedWorkDisclosure(summary: "Worked for 8 seconds", hasActivities: true) {
                ChatActivityRow(activities: [tasks[0]], showsHeading: false, details: details)
            }
            Divider()
            Text("Tool details").font(.headline)
            details(tasks[0]).frame(height: 226).examplePanel(FritzWindowStyle.workspaceBackground)
        }
    }

    private func details(_ activity: ChatActivity) -> some View {
        ChatToolDetails(title: activity.title, detail: activity.detail, status: activity.status.rawValue.capitalized,
                        arguments: "{ \"item\": \"\(activity.id)\" }",
                        result: activity.status == .completed ? "Found a morning departure and a lunch stop." : nil) {
            Text($0).font(.system(.body, design: .monospaced)).textSelection(.enabled)
        }
    }
}

struct MarkdownExample: View {
    @State private var source = """
        ## Trail notes
        Bring **water**, a *windbreaker*, and a map.

        - Leave before 8 AM
        - Meet at the trailhead

        > The last mile follows the coast.

        ~~~swift
        let departure = "08:00"
        ~~~
        """
    @State private var selectable = true

    var body: some View {
        ExampleColumn {
            Text("Source").font(.headline)
            TextEditor(text: $source)
                .font(.system(.body, design: .monospaced))
                .frame(height: 172)
                .examplePanel()
                .accessibilityLabel("Markdown source")
            Toggle("Selectable text", isOn: $selectable)
            Divider()
            ChatMarkdown(source, selectable: selectable, allowsAttachments: false)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .examplePanel(FritzWindowStyle.workspaceBackground)
        }
    }
}
