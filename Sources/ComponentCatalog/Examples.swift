import Foundation

enum Library: String, CaseIterable {
    case chat = "FritzChatUI"
    case ui = "FritzUI"
    case markdown = "FritzChatMarkdown"
    case tabs = "Bonsplit"
    case updates = "FritzUpdateUI"
    case chatCore = "FritzChatCore"
    case modelCore = "FritzModelCore"
}

enum ExampleGroup: String, CaseIterable {
    case chat = "Chat"
    case workspace = "Workspace"
    case controls = "Controls"
    case models = "Models"
    case settings = "Settings"
}

/// Search and the inspector share the same index, including components nested in a larger example.
struct ExampleInfo {
    let group: ExampleGroup
    let title: String
    let icon: String
    let symbols: [Library: [String]]

    init(_ group: ExampleGroup, _ title: String, _ icon: String, _ symbols: [Library: [String]]) {
        self.group = group
        self.title = title
        self.icon = icon
        self.symbols = symbols
    }

    func matches(_ query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        let fields = [title, group.rawValue] + symbols.flatMap { [$0.key.rawValue] + $0.value }
        return words.allSatisfy { word in fields.contains { $0.localizedStandardContains(String(word)) } }
    }
}

enum Example: String, Identifiable, CaseIterable {
    case conversation, composer, messages, activity, markdown
    case projects, projectSetup, tabs
    case buttons, dialogs, search, lists
    case modelPicker, providerPicker, providerConnection, providers, catalogs, downloads, storage, sessions, ollama
    case connections, service, mcp, remote, whatsApp, updates

    var id: Self { self }

    var info: ExampleInfo {
        switch self {
        case .conversation:
            .init(.chat, "Conversation", "bubble.left.and.bubble.right", [
                .chat: ["ChatConversation", "ChatTranscript", "ChatScrollState", "ChatComposer", "ChatUserMessage"],
                .ui: ["ChatAssistantMessage", "ChatStartScreenLayout", "ChatResponseUsageButton"],
                .markdown: ["ChatMarkdown"],
            ])
        case .composer:
            .init(.chat, "Composer & Mentions", "text.cursor", [
                .chat: ["ChatComposer", "ChatModelPickerButton", "ModelPickerLabel"],
                .chatCore: ["ChatMentionDraft", "ChatMentionRegistry", "ChatMentionItem"],
                .ui: ["ChatProviderSetupButton"],
            ])
        case .messages:
            .init(.chat, "Messages & Usage", "text.bubble", [
                .chat: ["ChatUserMessage", "ChatReply", "ChatErrorMessage", "ChatStatusMessage", "chatTextSelection"],
                .ui: ["ChatAssistantMessage", "ChatResponseUsageFooter", "ChatResponseUsageButton", "fritzPreviewPopover"],
                .modelCore: ["ChatUsage", "ChatResponseUsageSummary"],
            ])
        case .activity:
            .init(.chat, "Activity & Tools", "wrench.and.screwdriver", [
                .chat: ["ChatActivityIndicator"],
                .ui: ["ChatActivity", "ChatActivityRow", "ChatCompletedWorkDisclosure", "ChatToolDetails"],
            ])
        case .markdown:
            .init(.chat, "Markdown", "text.alignleft", [.markdown: ["ChatMarkdown"]])
        case .projects:
            .init(.workspace, "Projects & History", "sidebar.left", [
                .chat: ["ChatProjectsSidebar", "ChatProjectsSplitView", "ChatProjectItem", "ChatLayout",
                        "ChatWorkspaceToolbar", "ChatWorkspaceCommands", "ChatHistoryPopover",
                        "ChatNewProjectButton", "ChatProjectSettings", "ProjectChatThreads",
                        "ChatThreadItem", "ChatThreadProject", "FritzWindowStyle", "AppAppearance",
                        "fritzWindowStyle", "fritzWindowBackground", "chatDetailSurface"],
                .chatCore: ["ChatHistoryItem", "ChatHistoryAction"],
            ])
        case .projectSetup:
            .init(.workspace, "Project Setup", "folder.badge.plus", [
                .chat: ["ChatProjectSetup", "ChatProjectDetails"],
            ])
        case .tabs:
            .init(.workspace, "Tabs & Split Panes", "rectangle.split.2x1", [
                .tabs: ["BonsplitView", "BonsplitController", "BonsplitTabBar", "BonsplitNewTabButton",
                        "BonsplitTabStyle", "DefaultEmptyPaneView"],
            ])
        case .buttons:
            .init(.controls, "Buttons & Menus", "button.horizontal", [
                .chat: ["FritzButton", "FritzButtonStyle", "FritzIconButton", "FritzIconMenu", "FritzFormActions",
                        "FritzGlassControlGroup", "FritzPanelIconControl", "FritzStatusColor", "fritzButtonSize"],
            ])
        case .dialogs:
            .init(.controls, "Dialogs", "macwindow", [
                .chat: ["FritzDialog", "fritzFittedSheet", "FritzSheetTermination"],
            ])
        case .search:
            .init(.controls, "Search & Wrapping", "magnifyingglass", [
                .ui: ["FritzSearchField", "WrappingHStackLayout", "SettingsInfo", "settingsInfo"],
            ])
        case .lists:
            .init(.controls, "Lists & Tables", "tablecells", [
                .chat: ["fritzListSurface"], .ui: ["ModelManagementHeader"],
            ])
        case .modelPicker:
            .init(.models, "Model Picker", "checklist", [
                .chat: ["ChatModelConfiguration", "ChatModelPickerButton", "ChatModelPickerField", "ModelPickerLabel",
                        "ModelPickerContent", "PickerStyle", "fritzPickerStyle"],
                .ui: ["ModelPickerField", "ModelPickerPopover", "OrchestrationButton"],
            ])
        case .providerPicker:
            .init(.models, "Provider Picker", "list.bullet.rectangle", [
                .ui: ["ProviderPicker", "ProviderPickerContent", "ProviderPickerItem", "PickerCategory"],
            ])
        case .providerConnection:
            .init(.models, "Connection Fields", "key", [
                .ui: ["ProviderConnectionSection", "ProviderConnectionPresentation", "ConnectionFeedback"],
            ])
        case .providers:
            .init(.models, "Provider Setup", "point.3.connected.trianglepath.dotted", [
                .ui: ["ModelsConfigurationScreen", "ModelsConfigurationView", "ModelsView", "ModelManagementHeader",
                      "ModelProvidersTable", "ModelsProviderEditor", "ModelProviderEditor"],
                .modelCore: ["AIProviderPreset", "ProviderConnection"],
            ])
        case .catalogs:
            .init(.models, "Model Catalogs", "square.grid.2x2", [
                .chat: ["LocalModelsWindow", "LocalModelsCatalog", "LocalModelRow"],
                .chatCore: ["LocalModelHardware", "LocalModelMetadata", "LocalModelMemory"],
                .ui: ["ModelsCatalogView", "ModelsCatalogStore", "ModelsCatalogRuntime"],
                .modelCore: ["NativeModelDescriptor", "RemoteModelIndex"],
            ])
        case .downloads:
            .init(.models, "Setup & Downloads", "arrow.down.circle", [
                .chat: ["LocalModelSetupDialog", "LocalModelInstallState"],
                .ui: ["ModelsDownloadSheet", "LocalModelInstallSection", "LocalModelInstallItem", "ModelDownloads"],
            ])
        case .storage:
            .init(.models, "Import & Storage", "externaldrive", [
                .chat: ["HuggingFaceImportDialog", "HuggingFaceImport", "ModelDirectoryLabel"],
                .ui: ["ModelStorageLocation", "ModelStorageDestination", "ModelStorage"],
            ])
        case .sessions:
            .init(.models, "Sessions & Status", "cpu", [
                .chat: ["ModelStatusButton", "ChatLocalModelButton", "ModelStatusDialog", "LocalModelStatus"],
                .ui: ["LocalModelSessionsView", "LocalModelSessionsList", "LocalModelStatusSheet"],
            ])
        case .ollama:
            .init(.models, "Ollama", "desktopcomputer", [.ui: ["OllamaModelsView", "OllamaModelItem"]])
        case .connections:
            .init(.settings, "Connected Apps", "link", [
                .ui: ["ConnectedAppRow", "ConnectionFeedback"], .modelCore: ["ConnectedAppIssue"],
            ])
        case .service:
            .init(.settings, "Service", "gearshape.2", [.ui: ["ServiceSettingsView", "ServiceSettingsConfiguration", "fritzSettingsTitleStyle"]])
        case .mcp:
            .init(.settings, "MCP", "puzzlepiece.extension", [
                .ui: ["MCPSettingsView"], .modelCore: ["MCPSettingsConnection"],
            ])
        case .remote:
            .init(.settings, "Remote Access", "network", [
                .ui: ["RemoteAccessSettingsView"], .modelCore: ["RemoteAccessStatus", "IntegrationClient"],
            ])
        case .whatsApp:
            .init(.settings, "WhatsApp", "message", [
                .ui: ["WhatsAppSettingsView"], .modelCore: ["WhatsAppConnection", "IntegrationTransport"],
            ])
        case .updates:
            .init(.settings, "Updates", "arrow.triangle.2.circlepath", [
                .updates: ["AppUpdateChannelPicker", "AppUpdateChecksToggle", "CheckForUpdatesCommand", "AppUpdateControlling"],
            ])
        }
    }
}
