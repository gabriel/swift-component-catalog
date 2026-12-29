import SwiftUI

public extension View {
    func memoryUsageCard() -> some View {
        background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.primary.opacity(0.065), lineWidth: 0.7).allowsHitTesting(false)
            }
    }
}

/// A menu bar symbol followed by one or more compact readings.
public struct MemoryUsageGroup<Content: View>: View {
    private let symbol: String
    private let content: Content

    public init(symbol: String, @ViewBuilder content: () -> Content) {
        self.symbol = symbol
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
            content
        }
        .font(.system(size: 12, weight: .semibold).monospacedDigit())
        .lineLimit(1)
    }
}

public struct MemoryUsageBar: View {
    private let fraction: Double
    private let tint: Color
    private let peak: Double?

    public init(fraction: Double, tint: Color, peak: Double? = nil) {
        self.fraction = max(0, min(1, fraction))
        self.tint = tint
        self.peak = peak
    }

    public var body: some View {
        GeometryReader { geo in
            Capsule()
                .fill(.primary.opacity(0.08))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint)
                        .frame(width: geo.size.width * fraction)
                }
                .overlay(alignment: .leading) {
                    if let peak {
                        Rectangle().fill(.primary.opacity(0.75))
                            .frame(width: 1.5, height: 10)
                            .offset(x: min(1, peak) * (geo.size.width - 1.5))
                    }
                }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

public struct MemoryUsageTabs<Tab: Hashable>: View {
    @Environment(\.colorScheme) private var theme
    private let tabs: [Tab]
    private let selection: Tab
    private let title: KeyPath<Tab, String>
    private let select: (Tab) -> Void

    public init(_ tabs: [Tab], selected: Tab, title: KeyPath<Tab, String>, select: @escaping (Tab) -> Void) {
        self.tabs = tabs
        self.selection = selected
        self.title = title
        self.select = select
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                let selected = selection == tab
                Button {
                    select(tab)
                } label: {
                    Text(tab[keyPath: title])
                        .fontWeight(selected ? .semibold : .regular)
                        .foregroundStyle(selected ? .primary : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 25)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(theme == .dark ? Color(white: 0.35) : .white)
                                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                            }
                        }
                        .contentShape(Capsule())
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.primary.opacity(0.07), in: Capsule())
        .buttonStyle(.plain)
    }
}
