import SwiftUI

public struct ChatToolDetails<Code: View>: View {
    private let title: String
    private let detail: String?
    private let status: String
    private let arguments: String
    private let result: String?
    private let outputTruncated: Bool
    private let code: (String) -> Code

    public init(title: String, detail: String? = nil, status: String,
                arguments: String, result: String? = nil, outputTruncated: Bool = false,
                @ViewBuilder code: @escaping (String) -> Code) {
        self.title = title
        self.detail = detail
        self.status = status
        self.arguments = arguments
        self.result = result
        self.outputTruncated = outputTruncated
        self.code = code
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Text(status).font(.caption).foregroundStyle(.secondary).fixedSize()
                }
                if let detail = detail {
                    Text(detail).foregroundStyle(.secondary).chatTextSelection()
                }
                section("Arguments", arguments)
                if let result = result {
                    section("Result", result)
                }
                if outputTruncated {
                    Label("Some output was omitted or truncated.", systemImage: "scissors")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .frame(width: 480)
        .frame(maxHeight: 560)
    }

    private func section(_ heading: LocalizedStringKey, _ source: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(heading).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            code(source)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 8))
        }
    }
}
