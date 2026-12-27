import Foundation

public enum ProviderConfigurationFormat: String, CaseIterable, Sendable {
    public static let maximumBytes = 1_048_576

    case curl = "cURL"
    case json = "JSON"
    case text = "Plain Text"

    public static func detect(in text: String) -> Self? {
        let start = text.drop(while: \.isWhitespace)
        if start.first == "{" || start.first == "[" { return .json }
        if start.hasPrefix("curl") || start.first == "#" { return .curl }
        if start.prefix(while: { !$0.isNewline }).contains("=") { return .text }
        return nil
    }
}
