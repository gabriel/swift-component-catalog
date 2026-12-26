import AppKit
@testable import ComponentCatalog
@testable import FritzChatUI
import FritzUI
import SwiftUI
import XCTest

/// Catch broken compositions (missing environment values, blank pages or invalid
/// resources) at the app boundary. CI can also export these renders for review.
@MainActor final class GalleryRenderingTests: XCTestCase {
    func testAllExamplesRenderInBothAppearances() async throws {
        let samples = Samples()
        for scheme in [ColorScheme.light, .dark] {
            for example in Example.allCases {
                try await render(ExampleView(example: example, samples: samples), name: example.rawValue, scheme: scheme)
            }
            try await render(ListsExample(showTable: true), name: "table", scheme: scheme)
            let providers = SampleModels()
            for state in [SampleModels.Scenario.loading, .empty, .failure] {
                providers.scenario = state
                try await render(ProvidersExample(models: providers), name: "providers-\(state.rawValue.lowercased())", scheme: scheme)
            }
            try await render(SampleSettings(samples: samples), name: "settings", scheme: scheme, width: 600)
            try await render(CatalogBrowser().environment(samples), name: "browser", scheme: scheme, width: 1120)
            try await render(WorkspaceDemo(workspace: samples.workspace), name: "workspace", scheme: scheme, width: 1024)
            let threads = SampleWorkspace()
            threads.showsThreads = true
            try await render(WorkspaceDemo(workspace: threads), name: "threads", scheme: scheme, width: 1024)
            for location in ModelsLocation.allCases {
                try await render(ModelsCatalogView(store: samples.models, runtime: samples.models, location: location),
                           name: "models-\(location.rawValue)", scheme: scheme, width: 1024)
            }
        }
    }

    private func render<V: View>(_ view: V, name: String, scheme: ColorScheme, width: Int = 840) async throws {
        let size = NSSize(width: width, height: 700)
        let bounds = NSRect(origin: .zero, size: size)
        let variant = scheme == .dark ? "dark" : "light"
        let label = "\(name)-\(variant)"
        FileHandle.standardError.write(Data("Rendering \(label)\n".utf8))
        // An AppKit layout loop blocks even XCTest's main-thread timeout handling.
        // Identify the offending example and preserve a backtrace on a stalled render.
        let timeout = DispatchWorkItem { fatalError("Timed out rendering \(label)") }
        DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: timeout)
        defer { timeout.cancel() }
        let appearance = try XCTUnwrap(NSAppearance(named: scheme == .dark ? .darkAqua : .aqua))
        let app = NSApplication.shared
        let prior = app.appearance
        app.appearance = appearance
        defer { app.appearance = prior }
        let window = NSWindow(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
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
        // Allow SwiftUI's first tasks and native layout to finish without a nested run loop.
        try await Task.sleep(for: .milliseconds(200))
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: bounds))
        host.cacheDisplay(in: bounds, to: bitmap)

        if let path = ProcessInfo.processInfo.environment["CATALOG_PREVIEW_DIRECTORY"] {
            let directory = URL(filePath: path, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: directory.appending(path: "\(label).png"))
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
