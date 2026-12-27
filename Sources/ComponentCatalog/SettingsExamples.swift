import FritzModelCore
import FritzUI
import FritzUpdateUI
import SettingsUI
import SwiftUI

@MainActor final class SampleUpdater: AppUpdateControlling {
    @Published var isConfigured = true
    @Published var automaticallyChecksForUpdates = false
    @Published var selection = AppUpdateChannel.release.rawValue
    @Published var status = "No sample checks yet"
    var canCheckForUpdates: Bool { isConfigured }
    var canConfigureAutomaticChecks: Bool { isConfigured }

    func checkForUpdates() { status = "Up to date · \(selection.capitalized)" }
    func setAutomaticallyChecksForUpdates(_ enabled: Bool) { automaticallyChecksForUpdates = enabled }
    func setUpdateChannel(_ updateChannel: AppUpdateChannel) { status = "Channel set to \(updateChannel.title)" }
}

struct UpdatesExample: View {
    @ObservedObject var updater: SampleUpdater

    var body: some View {
        SettingsForm {
            Section("Sample updater") {
                SettingsToggle("Configured", isOn: $updater.isConfigured)
            }
            UpdateSection(updater: updater)
        }
    }
}

private struct UpdateSection: View {
    @ObservedObject var updater: SampleUpdater

    var body: some View {
        Section {
            AppUpdateChannelPicker(selection: $updater.selection, updater: updater)
            AppUpdateChecksToggle(updater: updater)
            CheckForUpdatesCommand(updater: updater)
        } header: {
            Text("Updates")
        } footer: {
            Text(updater.isConfigured ? updater.status : "The sample update service is disabled.")
        }
    }
}

struct SampleSettings: View {
    let samples: Samples

    var body: some View {
        SettingsForm {
            Section("General") {
                ModelStorageLocation(storage: samples.models.modelStorage, refreshID: samples.models.modelStorage.settingsRequestID)
            }
            UpdateSection(updater: samples.updater)
        }
        .frame(width: 560, height: 360)
    }
}

private struct SampleMCP: MCPSettingsConnection {
    let isAvailable = true
    let executableURL = URL(filePath: "/Sample/ComponentCatalog")
    func configuration() throws -> String { #"{"mcpServers":{"sample":{"command":"/Sample/ComponentCatalog"}}}"# }
    func test() async throws { try await Task.sleep(for: .milliseconds(300)) }
}

struct IntegrationExample: View {
    let example: Example
    @State private var client = IntegrationClient(transport: SampleIntegration())
    @State private var connected = true
    @State private var licenses = false
    private let docs = URL(string: "https://github.com/gabriel/swift-component-catalog")!

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Offline sample").foregroundStyle(.secondary)
                Spacer()
                Toggle("Connected", isOn: $connected).toggleStyle(.switch)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            Divider()
            panel.id(connected)
                .fritzSettingsTitleStyle(font: .title3.bold(), bottomPadding: 4)
        }
        .onChange(of: connected) { _, value in client = IntegrationClient(transport: SampleIntegration(connected: value)) }
        .sheet(isPresented: $licenses) {
            FritzDialog("Licenses") {
                VStack(alignment: .leading, spacing: 12) {
                    Link("Swift Component Catalog · AGPL-3.0", destination: docs.appending(path: "blob/main/LICENSE"))
                    Text("Bonsplit · MIT")
                }
                .padding(.horizontal, 24)
            } actions: {
                FritzButton("Done", isPrimary: true) { licenses = false }.keyboardShortcut(.defaultAction)
            }
            .padding(.vertical)
            .frame(width: 420)
            .fritzFittedSheet()
        }
    }

    @ViewBuilder private var panel: some View {
        switch example {
        case .service:
            ServiceSettingsView(configuration: .init(
                appName: "Catalog", status: connected ? "Running" : "Stopped", connected: connected,
                starting: false, workerStatus: connected ? "Ready" : "Unavailable", endpoint: "localhost",
                agentPort: 17443, version: "1.0", processID: connected ? "1024" : "—", documentationURL: docs
            )) { licenses = true }
        case .mcp:
            MCPSettingsView(appName: "Catalog", agentConnected: connected,
                            agentStatus: connected ? "Ready" : "Offline", connection: connected ? SampleMCP() : nil,
                            toolCount: connected ? 4 : 0, documentationURL: docs)
        case .remote:
            RemoteAccessSettingsView(
                preferencesPrefix: "CatalogSample", client: client, appName: "Catalog", capabilities: "Sample chats",
                status: .init(enabled: connected, origin: "https://localhost:17443",
                              devices: connected ? [.init(id: "sample", name: "Example Mac")] : []),
                refreshesOnAppear: false
            )
        case .whatsApp:
            WhatsAppSettingsView(
                client: client, appName: "Catalog", capabilities: "Sample messages",
                connection: .init(phase: connected ? "connected" : "disconnected", saved: connected,
                                  groupAccess: connected ? [.init(id: "field", name: "Field notes", read: true, write: false)] : [],
                                  remoteEnabled: false, remoteEpoch: "demo"),
                groups: connected ? [.init(id: "field", name: "Field notes")] : [],
                refreshesOnAppear: false, testNotification: "Sample notification"
            )
        default: EmptyView()
        }
    }
}

/// Respond to the same typed client used by the settings controls without contacting any service.
private actor SampleIntegration: IntegrationTransport {
    private var connected: Bool
    private var enabled = true
    private var remote = false
    private var read = true
    private var write = false
    private var paired = true

    init(connected: Bool = true) { self.connected = connected }

    func integrationRequest(path: String, method: String, body: Data?) async throws -> Data {
        let parameters = try body.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        switch path {
        case "remote-access/pair": return Data(#"{"code":"DEMO-0000"}"#.utf8)
        case "remote-access/enable": connected = true
        case "remote-access/disable": connected = false
        case "remote-access/revoke": paired = false
        case "whatsapp/groups": return Data(#"{"groups":[{"id":"field","name":"Field notes"}]}"#.utf8)
        case "whatsapp/groups/messages": return Data(#"{"messages":[]}"#.utf8)
        case "whatsapp/connect": connected = true
        case "whatsapp/connection": connected = false
        case "whatsapp/enabled": enabled = parameters["enabled"] as? Bool ?? false
        case "whatsapp/remote/enabled": remote = parameters["enabled"] as? Bool ?? false
        case "whatsapp/groups/access":
            read = parameters["read"] as? Bool ?? false
            write = parameters["write"] as? Bool ?? false
        case "whatsapp/send": return Data("{}".utf8)
        case "remote-access", "whatsapp": break
        default: throw DemoError.service
        }
        if path.hasPrefix("remote-access") {
            let devices = paired && connected ? [["id": "sample", "name": "Example Mac"]] : []
            return try JSONSerialization.data(withJSONObject: [
                "enabled": connected, "origin": "https://localhost:17443", "devices": devices,
            ])
        }
        let group: [String: Any] = ["id": "field", "name": "Field notes", "read": read, "write": write]
        let connection: [String: Any] = [
            "phase": connected ? "connected" : "disconnected", "saved": connected, "enabled": enabled,
            "group_access": connected ? [group] : [], "remote_enabled": remote, "remote_epoch": "demo",
        ]
        return try JSONSerialization.data(withJSONObject: ["connection": connection])
    }
}

struct ConnectionsExample: View {
    enum Feedback: String, CaseIterable {
        case none = "None", denied = "Access Denied", error = "Error"

        var issue: ConnectedAppIssue? {
            switch self {
            case .none: nil
            case .denied: .denied("Contacts")
            case .error: .failure("The sample account is offline.")
            }
        }
    }

    @State private var contacts = false
    @State private var calendar = true
    @State private var source = "Personal"
    @State private var feedback = Feedback.denied

    var body: some View {
        SettingsForm {
            Section("Sample account") {
                Picker("Contacts feedback", selection: $feedback) {
                    ForEach(Feedback.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }
            Section {
                ConnectedAppRow("Contacts", appName: "Catalog", isOn: $contacts, issue: feedback.issue)
                ConnectedAppRow("Calendar", appName: "Catalog", isOn: $calendar, issue: nil) {
                    if calendar {
                        Picker("Source", selection: $source) {
                            Text("Personal").tag("Personal")
                            Text("Work").tag("Work")
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            } header: {
                Text("Sample connections")
            } footer: {
                Text("Simulated permissions · No account access")
            }
        }
        .toggleStyle(.switch)
    }
}
