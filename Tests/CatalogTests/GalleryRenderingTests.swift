import AppKit
@testable import ComponentCatalog
import FritzUI
import ScreenCaptureKit
import SwiftUI
import XCTest

/// Render actual AppKit windows so scroll views, text selection, toolbars and
/// glass are laid out and composited the way they are in the catalog.
@MainActor final class GalleryRenderingTests: XCTestCase {
    func testAllExamplesRenderInBothAppearances() async throws {
        let samples = Samples()
        for scheme in [ColorScheme.light, .dark] {
            for example in Example.allCases.filter({ $0 != .conversation }) + [.conversation] {
                try await render(ExampleView(example: example, samples: samples),
                                 name: example.rawValue, title: example.info.title, scheme: scheme)
            }
            try await render(ListsExample(showTable: true), name: "table", title: "Lists & Tables", scheme: scheme)
            let providers = SampleModels()
            for state in [SampleModels.Scenario.loading, .empty, .failure] {
                providers.scenario = state
                try await render(ProvidersExample(models: providers), name: "providers-\(state.rawValue.lowercased())",
                                 title: "Provider Setup", scheme: scheme)
            }
            try await render(SampleSettings(samples: samples).fritzWindowBackground(),
                             name: "settings", title: "Settings", scheme: scheme, width: 560, height: 360)
            try await render(CatalogBrowser().environment(samples).fritzWindowBackground(resizable: true),
                             name: "browser", title: nil, scheme: scheme, width: 1120, height: 780)
            let workspace = SampleWorkspace()
            for inline in [false, true] {
                workspace.showsThreads = inline
                try await render(WorkspaceDemo(workspace: workspace).fritzWindowBackground(resizable: true),
                                 name: inline ? "threads" : "workspace", title: nil, scheme: scheme, width: 1024)
            }
            for location in ModelsLocation.allCases {
                try await render(ModelsCatalogView(store: samples.models, runtime: samples.models, location: location),
                                 name: "models-\(location.rawValue)", title: location.title, scheme: scheme, width: 1024)
            }
        }
    }

    private func render<V: View>(_ view: V, name: String, title: String?, scheme: ColorScheme,
                                 width: Int = 840, height: Int = 700) async throws {
        let label = "\(name)-\(scheme == .dark ? "dark" : "light")"
        FileHandle.standardError.write(Data("Rendering \(label)\n".utf8))
        // A stuck AppKit layout can block even XCTest's main-thread timeout handling.
        let timeout = DispatchWorkItem {
            FileHandle.standardError.write(Data("Timed out rendering \(label)\n".utf8))
            fatalError("Timed out rendering \(label)")
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: timeout)
        defer { timeout.cancel() }

        _ = NSApplication.shared
        let rect = NSRect(x: 0, y: 0, width: width, height: height)
        let host = NSHostingController(rootView: view
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(FritzWindowStyle.contentBackground)
            .environment(\.colorScheme, scheme)
            .environment(\.controlActiveState, .key)
            .environment(\.locale, Locale(identifier: "en_US")))
        // The fixture owns the window size. Never ask a transcript or split view
        // to recompute the window's ideal size as it changes its scroll position.
        host.sizingOptions = []
        let window = NSPanel(contentRect: rect,
                             styleMask: [.titled, .resizable, .closable, .miniaturizable, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.toolbarStyle = .unified
        window.title = title ?? ""
        window.titleVisibility = title == nil ? .hidden : .visible
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.colorSpace = .sRGB
        host.view.frame = rect
        window.contentViewController = host
        window.setContentSize(rect.size)
        window.center()
        window.orderBack(nil)
        defer {
            window.makeFirstResponder(nil)
            window.toolbar = nil
            window.contentViewController = nil
            window.close()
        }
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        window.layoutIfNeeded()
        let bitmap = try await capture(window)

        if let path = ProcessInfo.processInfo.environment["CATALOG_PREVIEW_DIRECTORY"] {
            let directory = URL(filePath: path, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: directory.appending(path: "\(label).png"))
        }

        // Exclude native chrome and rounded corners. A blank content region
        // should still fail when the title and traffic lights rendered correctly.
        let pixels = try XCTUnwrap(bitmap.bitmapData)
        let stride = bitmap.bitsPerPixel / 8
        XCTAssertEqual(bitmap.bitsPerSample, 8)
        let scale = CGFloat(bitmap.pixelsWide) / window.frame.width
        let top = Int((window.frame.height - window.contentLayoutRect.maxY + 4) * scale)
        let inset = Int(15 * scale)
        var darkest = 255
        var lightest = 0
        for row in top..<(bitmap.pixelsHigh - inset) {
            let line = pixels.advanced(by: row * bitmap.bytesPerRow)
            for col in inset..<(bitmap.pixelsWide - inset) {
                let value = Int(line[col * stride + 1])
                darkest = min(darkest, value)
                lightest = max(lightest, value)
            }
            if lightest - darkest > 64 { return }
        }
        XCTFail("No legible content on \(label)")
    }

    /// Limit WindowServer capture to this process and this exact sample window.
    private func capture(_ window: NSWindow) async throws -> NSBitmapImageRep {
        let content = try await SCShareableContent.currentProcess
        let fixture = try XCTUnwrap(content.windows.first {
            $0.windowID == CGWindowID(window.windowNumber) &&
            $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
        })
        let filter = SCContentFilter(desktopIndependentWindow: fixture)
        let configuration = SCStreamConfiguration()
        configuration.width = Int(fixture.frame.width * CGFloat(filter.pointPixelScale))
        configuration.height = Int(fixture.frame.height * CGFloat(filter.pointPixelScale))
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        configuration.includeChildWindows = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return NSBitmapImageRep(cgImage: image)
    }
}
