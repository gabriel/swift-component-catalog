import SwiftUI

/// A standalone action. Emphasis is independent of keyboard shortcuts and button roles.
public struct FritzButton<Label: View>: View {
    private let button: Button<FritzActionLabel<Label>>
    private let isPrimary: Bool
    private let isDestructive: Bool

    public init(_ title: LocalizedStringKey, isPrimary: Bool = false, role: ButtonRole? = nil,
                action: @escaping () -> Void) where Label == Text {
        self.init(isPrimary: isPrimary, role: role, action: action) { Text(title) }
    }

    public init(isPrimary: Bool = false, role: ButtonRole? = nil,
                action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.isPrimary = isPrimary
        isDestructive = role == .destructive
        button = Button(role: role, action: action) {
            FritzActionLabel(isDestructive: role == .destructive && !isPrimary, content: label())
        }
    }

    public var body: some View {
        button.modifier(FritzActionStyle(isPrimary: isPrimary, shape: .capsule, isDestructive: isDestructive))
    }
}

/// Trailing actions outside grouped rows, independent of the footer’s caption style.
public struct FritzFormActions<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        HStack(spacing: 8) { content }
            .modifier(FritzGlassControlGroup())
            .font(.body)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// A circular action with a required accessible name and a matching default tooltip.
public struct FritzIconButton<Icon: View>: View {
    private let title: LocalizedStringKey
    private let help: LocalizedStringKey
    private let isPrimary: Bool
    private let isDestructive: Bool
    private let button: Button<FritzActionLabel<Icon>>

    public init(_ title: LocalizedStringKey, systemImage: String, isPrimary: Bool = false,
                role: ButtonRole? = nil, action: @escaping () -> Void) where Icon == Image {
        self.init(title, isPrimary: isPrimary, role: role, action: action) {
            Image(systemName: systemImage)
        }
    }

    public init(_ title: LocalizedStringKey, help: LocalizedStringKey? = nil, isPrimary: Bool = false,
                role: ButtonRole? = nil, action: @escaping () -> Void, @ViewBuilder icon: () -> Icon) {
        self.title = title
        self.help = help ?? title
        self.isPrimary = isPrimary
        isDestructive = role == .destructive
        button = Button(role: role, action: action) {
            FritzActionLabel(isDestructive: role == .destructive && !isPrimary, content: icon())
        }
    }

    public var body: some View {
        button
            .modifier(FritzActionStyle(isPrimary: isPrimary, shape: .circle, isDestructive: isDestructive))
            .accessibilityLabel(title)
            .help(help)
    }
}

/// A standalone menu that sits alongside circular actions. Menu items stay native.
public struct FritzIconMenu<Content: View>: View {
    @Environment(\.fritzAllowsGlass) private var allowsGlass
    private let title: LocalizedStringKey
    private let systemImage: String
    private let content: Content

    public init(_ title: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    public var body: some View {
        let menu = Menu(title, systemImage: systemImage) { content }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .help(title)
        if #available(macOS 26.0, *), allowsGlass {
            // A native macOS menu draws its own bezel even with a glass button style.
            menu.menuStyle(.borderlessButton)
                .frame(minWidth: 24, minHeight: 24)
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            menu.buttonStyle(.bordered)
        }
    }
}

extension EnvironmentValues {
    /// A host can require opaque controls for its entire subtree, including glass groups.
    @Entry var fritzAllowsGlass = true
}

/// Bordered and glass buttons ignore the destructive role on macOS. Color the label
/// so these actions stand apart, and let the button dim it when disabled.
private struct FritzActionLabel<Content: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    let isDestructive: Bool
    let content: Content

    var body: some View {
        if isDestructive && isEnabled {
            content.foregroundStyle(FritzStatusColor.failure)
        } else {
            content
        }
    }
}

package struct FritzActionStyle: ViewModifier {
    @Environment(\.fritzAllowsGlass) private var allowsGlass
    let isPrimary: Bool
    let shape: ButtonBorderShape
    let isDestructive: Bool

    package init(isPrimary: Bool, shape: ButtonBorderShape, isDestructive: Bool = false) {
        self.isPrimary = isPrimary
        self.shape = shape
        self.isDestructive = isDestructive
    }

    @ViewBuilder package func body(content: Content) -> some View {
        if isPrimary && isDestructive {
            styled(content).tint(.red)
        } else {
            styled(content)
        }
    }

    @ViewBuilder private func styled(_ content: Content) -> some View {
        if #available(macOS 26.0, *), allowsGlass {
            if isPrimary {
                content.buttonStyle(.glassProminent).buttonBorderShape(shape)
            } else {
                content.buttonStyle(.glass).buttonBorderShape(shape)
            }
        } else if isPrimary {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}
