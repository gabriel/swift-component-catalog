/// Account or permission feedback shown alongside an integration's switch.
public enum ConnectedAppIssue: Equatable, Sendable {
    case denied(String)
    case failure(String)
}
