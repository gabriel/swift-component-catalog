import AppKit
@testable import ComponentCatalog
@testable import FritzChatUI
import FritzUI
import SwiftUI
import XCTest

/// Catch broken compositions (missing environment values, blank pages or invalid
/// resources) at the app boundary. CI can also export these renders for review.
@MainActor final class GalleryRenderingTests: XCTestCase {
    func testAllExamplesRenderInBothAppearances() throws {
        let samples = Samples()
        for scheme in [ColorScheme.light, .dark] {
            for example in Example.allCases {
                try autoreleasepool {
                    try render(ExampleView(example: example, samples: samples),
                               name: example.rawValue, scheme: scheme)
                }
            }
            try render(CatalogBrowser().environment(samples), name: "browser", scheme: scheme, width: 1120)
            try render(WorkspaceDemo(workspace: samples.workspace), name: "workspace", scheme: scheme, width: 1024)
            for location in ModelsLocation.allCases {
                try render(ModelsCatalogView(store: samples.models, runtime: samples.models, location: location),
                           name: "models-\(location.rawValue)", scheme: scheme, width: 1024)
            }
        }
    }

    private func render<V: View>(_ view: V, name: String, scheme: ColorScheme, width: Int = 840) throws {
        let size = NSSize(width: width, height: 700)
        let bounds = NSRect(origin: .zero, size: size)
        let variant = scheme == .dark ? "dark" : "light"
        let appearance = try XCTUnwrap(NSAppearance(named: scheme == .dark ? .darkAqua : .aqua))
        let app = NSApplication.shared
        let prior = app.appearance
        app.appearance = appearance
        defer { app.appearance = prior }
        let window = NSWindow(contentRect: bounds, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.setFrameOrigin(.init(x: -10000, y: -10000))
        window.appearance = appearance
        window.colorSpace = .sRGB
        let host = NSHostingView(rootView: view
            .frame(width: size.width, height: size.height)
            .background(FritzWindowStyle.contentBackground)
            .environment(\.colorScheme, scheme)
            .environment(\.controlActiveState, .key)
            .environment(\.fritzAllowsGlass, false)
            .environment(\.locale, Locale(identifier: "en_US")))
        host.frame = bounds
        host.wantsLayer = true
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.16))
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: bounds))
        host.cacheDisplay(in: bounds, to: bitmap)

        if let path = ProcessInfo.processInfo.environment["CATALOG_PREVIEW_DIRECTORY"] {
            let directory = URL(filePath: path, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: directory.appending(path: "\(name)-\(variant).png"))
        }

        // Test for visible content against the page background without a platform-specific golden.
        let pixels = try XCTUnwrap(bitmap.bitmapData)
        let stride = bitmap.bitsPerPixel / 8
        XCTAssertEqual(bitmap.bitsPerSample, 8)
        var darkest = 255
        var lightest = 0
        for row in 0..<bitmap.pixelsHigh {
            let line = pixels.advanced(by: row * bitmap.bytesPerRow)
            for col in 0..<bitmap.pixelsWide {
                let value = Int(line[col * stride + 1])
                darkest = min(darkest, value)
                lightest = max(lightest, value)
            }
            if lightest - darkest > 64 { return }
        }
        XCTFail("No legible content on \(name) in \(variant) appearance")
    }
}
