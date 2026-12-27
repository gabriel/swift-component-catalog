import FritzModelCore
import SwiftUI

public struct ConnectionFeedback: View {
    let appName: String
    let issue: ConnectedAppIssue

    public init(appName: String, issue: ConnectedAppIssue) {
        self.appName = appName
        self.issue = issue
    }

    private var details: String {
        switch issue {
        case .denied(let pane):
            "Access denied. Allow \(appName) in System Settings → Privacy & Security → \(pane)."
        case .failure(let message):
            message
        }
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            if case .denied = issue {
                Text(details).fixedSize()
                Text("Access denied. Allow \(appName) in Privacy & Security.").fixedSize()
            }
            Text(details).lineLimit(1)
        }
        .font(.footnote)
        .foregroundStyle(FritzStatusColor.failure)
        .textSelection(.enabled)
        .accessibilityLabel(details)
        .help(details)
    }
}

public struct ConnectedAppRow<Accessory: View>: View {
    let appName: String
    let title: String
    @Binding var isOn: Bool
    let issue: ConnectedAppIssue?
    let accessory: Accessory

    public init(_ title: String, appName: String, isOn: Binding<Bool>, issue: ConnectedAppIssue?,
                @ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.appName = appName
        self.title = title
        _isOn = isOn
        self.issue = issue
        self.accessory = accessory()
    }

    public var body: some View {
        HStack(spacing: 10) {
            Text(title).fixedSize().accessibilityHidden(true)
            Spacer(minLength: 0)
            if let issue { ConnectionFeedback(appName: appName, issue: issue) }
            accessory
            Toggle(title, isOn: $isOn).labelsHidden().fixedSize()
        }
    }
}
