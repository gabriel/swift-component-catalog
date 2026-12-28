// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "SwiftComponentCatalog",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "ComponentCatalog", targets: ["ComponentCatalog"]),
        .library(name: "Bonsplit", targets: ["Bonsplit"]),
        .library(name: "FritzChatCore", targets: ["FritzChatCore"]),
        .library(name: "FritzChatMarkdown", targets: ["FritzChatMarkdown"]),
        .library(name: "FritzChatUI", targets: ["FritzChatUI"]),
        .library(name: "FritzModelCore", targets: ["FritzModelCore"]),
        .library(name: "FritzUI", targets: ["FritzUI"]),
        .library(name: "FritzUpdateUI", targets: ["FritzUpdateUI"]),
    ],
    dependencies: [
        .package(url: "https://github.com/gabriel/model-catalog.git", revision: "4bfa8230571ede12bb682f9ae92845ca391d1261"),
        .package(url: "https://github.com/gonzalezreal/textual", exact: "0.5.0"),
        .package(url: "https://github.com/gabriel/swift-forms-ui.git", revision: "5e31d464141e9e1037fb8adc91d1a4c541dd707a"),
        .package(url: "https://github.com/gabriel/swift-settings-ui.git", exact: "0.1.8"),
    ],
    targets: [
        .executableTarget(name: "ComponentCatalog", dependencies: [
            "Bonsplit", "FritzChatCore", "FritzChatMarkdown", "FritzChatUI", "FritzModelCore", "FritzUI", "FritzUpdateUI",
            .product(name: "FormsUI", package: "swift-forms-ui"),
            .product(name: "SettingsUI", package: "swift-settings-ui"),
        ]),
        .target(name: "BonsplitPalette", path: "Packages/Bonsplit/Sources/BonsplitPalette", swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "Bonsplit", dependencies: ["BonsplitPalette"], path: "Packages/Bonsplit/Sources/Bonsplit", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "BonsplitTests", dependencies: ["Bonsplit"], path: "Packages/Bonsplit/Tests/BonsplitTests", swiftSettings: [.swiftLanguageMode(.v5)]),
        .target(name: "FritzChatCore", dependencies: [
            .product(name: "ModelCatalogTypes", package: "model-catalog"),
            .product(name: "ModelCatalogUpdates", package: "model-catalog"),
        ]),
        .target(name: "FritzChatMarkdown", dependencies: [.product(name: "Textual", package: "textual")]),
        .target(name: "FritzChatUI", dependencies: [
            "FritzChatCore", "BonsplitPalette", .product(name: "FormsUI", package: "swift-forms-ui"),
        ]),
        .target(name: "FritzModelCore", dependencies: [
            "FritzChatCore", .product(name: "ModelCatalog", package: "model-catalog"),
        ]),
        .target(name: "FritzUI", dependencies: [
            "FritzChatUI", "FritzModelCore", .product(name: "FormsUI", package: "swift-forms-ui"),
            .product(name: "SettingsUI", package: "swift-settings-ui"),
        ]),
        .target(name: "FritzUpdateUI", dependencies: [.product(name: "SettingsUI", package: "swift-settings-ui")]),
        .testTarget(name: "CatalogTests", dependencies: ["ComponentCatalog", "FritzUI", "FritzChatCore", "FritzChatUI", "FritzModelCore"]),
        .testTarget(name: "FritzUITests", dependencies: ["FritzChatCore", "FritzChatUI", "FritzModelCore", "FritzUI"]),
    ]
)
