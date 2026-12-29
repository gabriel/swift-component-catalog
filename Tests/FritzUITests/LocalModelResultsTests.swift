import FritzChatCore
import FritzModelCore
@testable import FritzChatUI
import SwiftUI
import XCTest

final class LocalModelResultsTests: XCTestCase {
    private let mac = LocalModelHardware(memoryGB: 32, appleSilicon: true, chip: "Apple M2 Pro")

    // Synthetic pins keep the ranking independent of future catalog releases.
    private func row(_ id: String, family: String? = nil, memory: Int = 8, released: String? = nil,
                     passed: Int? = nil, archived: Bool = false, verified: Bool? = nil, tested: Bool = false,
                     installed: Bool = false, running: Bool = false, capabilities: [String] = [],
                     category: AIModelCategory = .llm, state: LocalModelInstallState? = nil,
                     weights: UInt64? = nil, cache: UInt64? = nil, specs: [String: Any]? = nil,
                     quantization: String? = nil, sha256: String? = nil, speed: ClosedRange<Int>? = nil) throws -> LocalModelRow {
        var properties: [String: Any] = [
            "id": id, "name": id, "family": family ?? id, "size": memory * 1_000_000_000,
            "memory_gb": memory, "category": category.rawValue, "archived": archived,
            "license_url": "https://example.com/license", "capabilities": capabilities,
        ]
        if let specs { properties["model_specs"] = specs }
        if let sha256 { properties["sha256"] = sha256 }
        if let quantization { properties["quantization"] = quantization }
        if let weights { properties["size"] = weights }
        if let cache {
            properties["kv_cache_estimate"] = ["tokens": 262_144, "standard_bytes": cache] as [String: Any]
        }
        if let verified { properties["runtime_verified"] = verified }
        if let released { properties["release_date"] = released }
        if let passed {
            let tasks = ["handoff", "revision", "departure"]
            properties["local_evaluation"] = ["suite": "2026-12-14", "passed": Array(tasks.prefix(passed))] as [String: Any]
        }
        if tested {
            properties["hardware_verifications"] = [[
                "chip": "Apple M2 Pro", "memory_gb": 32, "verified_at": "2026-12-01", "context_tokens": 32768,
                "measurements": [["app": "Hancho", "kv_cache": "standard",
                                  "start_available_gib": 20, "minimum_available_gib": 4]],
            ]] as [[String: Any]]
        }
        let data = try JSONSerialization.data(withJSONObject: properties)
        let pin = try JSONDecoder().decode(NativeModelDescriptor.self, from: data)
        return LocalModelRow(id: id, name: id, help: "", descriptor: pin, status: nil,
                             isRunning: running, installed: installed, isChat: category == .llm, download: state,
                             estimatedTokensPerSecond: speed)
    }

    @MainActor func testFamilyColumnsShowOneComparisonAlongsideRankings() {
        func columns(_ sort: LocalModelSort.Column, width: CGFloat = 1100, tree: Bool = true) -> Set<LocalModelSort.Column> {
            LocalModelLine(hardware: mac, sortedBy: LocalModelSort(column: sort),
                           width: width, showsTree: tree).secondaryColumns
        }
        XCTAssertEqual(columns(.score), [.memory])
        XCTAssertEqual(columns(.family), [.memory])
        for field in [LocalModelSort.Column.size, .active, .quantization, .variant, .context, .released] {
            XCTAssertEqual(columns(field, width: 760), [field])
        }
        XCTAssertEqual(columns(.score, tree: false), [.family, .memory])
    }

    func testDefaultScoreUsesTheBaseReferenceAndOnlyThisFilesChatChecks() throws {
        let specs: [String: Any] = [
            "version": "4", "parameters_b": 35, "active_parameters_b": 3,
            "base_eci": ["model": "Qwen4-35B-A3B", "score": 150.88, "as_of": "2026-12-27"] as [String: Any],
        ]
        let passed = try row("Qwen4 IQ3", family: "Qwen", memory: 64, passed: 3,
                             specs: specs, quantization: "IQ3_XXS")
        let failed = try row("Qwen4 IQ1", family: "Qwen", passed: 0, installed: true,
                             specs: specs, quantization: "IQ1_M")
        let untested = try row("Untested", specs: specs)
        let unknown = try row("Imported")
        let small = try row("Tiny 0.8B", passed: 3)
        let input = [failed, small, unknown, passed, untested]
        let result = LocalModelResults(input, hardware: mac)
        XCTAssertEqual(result.groups.map(\.id), [.models])
        XCTAssertEqual(result.rows.map(\.id), [passed.id, untested.id, failed.id, small.id, unknown.id])
        XCTAssertEqual(result.rows.compactMap { $0.score?.points }, [94, 91, 64, 57, 50])
        XCTAssertNil(unknown.score?.reference)
        XCTAssertNil(unknown.score?.checks)
        XCTAssertEqual(passed.comparison.version, "4")
        XCTAssertEqual(passed.comparison.parametersB, 35)
        XCTAssertEqual(passed.comparison.activeParametersB, 3)
        XCTAssertEqual(passed.comparison.quantization?.format, "IQ3")
        XCTAssertEqual(passed.comparison.quantization?.variant, "XXS")
        let lowest = LocalModelResults(input, hardware: mac, sort: [.init(column: .score)])
        XCTAssertEqual(lowest.rows.map(\.id), result.rows.reversed().map(\.id))
        XCTAssertEqual(LocalModelResults(input, hardware: mac, runnable: true).rows.first?.id, untested.id)
    }

    func testConsumerResultsUseFileIdentityAndQualityIndependentlyOfThroughput() throws {
        let digest = String(repeating: "a", count: 64)
        func evidence(_ scores: [Double], exact: Bool = true, speed: Double = 35,
                      edition: String = "v2-js0.3-2026-12-27-r2") -> [String: Any] {
            let runs = scores.map { score in
                ["file": "sample.gguf", "hardware": "Mac mini", "tested": "2026-12-23",
                 "score": score, "tokens_per_second": speed] as [String: Any]
            }
            var source: [String: Any] = ["edition": edition, "measurements": runs]
            if exact { source["file_sha256"] = digest }
            return ["kingy": source, "base_eci": ["model": "Sample", "score": 140, "as_of": "2026-12-27"] as [String: Any]]
        }

        let measured = evidence([69.8, 73.8, 66.1])
        let direct = try row("Direct", passed: 0, specs: measured, sha256: digest)
        let fast = try row("Faster", passed: 3, specs: evidence([69.7], speed: 100), sha256: digest)
        let same = try row("Same", specs: evidence([69.8], speed: 2), sha256: digest)
        XCTAssertEqual(direct.score?.points, 69.8)
        XCTAssertEqual(direct.score?.points, same.score?.points)
        XCTAssertEqual(direct.score?.isEstimate, false)
        XCTAssertFalse(try XCTUnwrap(direct.score).label.hasPrefix("≈"))
        XCTAssertTrue(try XCTUnwrap(direct.score).explanation.contains("this file"))
        XCTAssertEqual(LocalModelResults([fast, direct], hardware: mac).rows.first?.id, direct.id)

        let proxy = evidence([96.5, 95.7], exact: false)
        let good = try row("Three", passed: 3, specs: proxy)
        let poor = try row("Zero", passed: 0, specs: proxy)
        let untested = try row("None", specs: proxy)
        XCTAssertEqual(good.score?.points, 97.3)
        XCTAssertEqual(poor.score?.points, 67.3)
        XCTAssertEqual(untested.score?.points, 96.1)
        XCTAssertEqual(try XCTUnwrap(good.score).label, 97.3.formatted())
        XCTAssertTrue(try XCTUnwrap(good.score).explanation.hasPrefix("Estimated score"))
        XCTAssertTrue(try XCTUnwrap(good.score).explanation.contains("other builds"))

        var indexed = proxy
        indexed["artificial_analysis"] = ["model": "Sample (Xhigh)", "slug": "sample",
                                          "score": 24, "as_of": "2026-12-29"] as [String: Any]
        for count in [0, 3] {
            let score = try XCTUnwrap(row("Indexed", passed: count, specs: indexed).score)
            XCTAssertEqual(score.points, 24)
            XCTAssertTrue(score.isEstimate)
            XCTAssertTrue(score.explanation.contains("Artificial Analysis Intelligence Index"))
            XCTAssertTrue(score.explanation.contains("Sample (Xhigh) before quantization"))
            XCTAssertEqual(score.benchmark?.median, 96.1)
        }

        let stale = try row("Stale", specs: measured, sha256: String(repeating: "b", count: 64))
        XCTAssertNil(stale.score?.benchmark)
        XCTAssertEqual(stale.score?.points, 80)
        XCTAssertNil(try row("Missing hash", specs: measured).score?.benchmark)
        for invalid in [evidence([]), evidence([101]), evidence([50], edition: "future")] {
            let score = try XCTUnwrap(row("Unsupported", specs: invalid, sha256: digest).score)
            XCTAssertNil(score.benchmark)
            XCTAssertTrue(score.isEstimate)
            XCTAssertEqual(score.points, 80)
        }
    }

    func testSpeedSortUsesNumericMidpointsAndKeepsMissingEstimatesLast() throws {
        let models = try [
            row("Unknown", family: "Demo"),
            row("Wide", family: "Demo", speed: 7...30),
            row("Fast", family: "Demo", speed: 100...160),
            row("Narrow", family: "Demo", speed: 16...20),
            row("Another", family: "Demo", speed: 15...22),
        ]
        XCTAssertEqual(LocalModelSort.Column.speed.initialOrder, .reverse)
        XCTAssertEqual(models[1].speedMidpoint, 18.5)
        for layout in LocalModelLayout.allCases {
            func names(_ order: SortOrder) throws -> [String] {
                let data = try JSONEncoder().encode([LocalModelSort(column: .speed, order: order)])
                let saved = try JSONDecoder().decode([LocalModelSort].self, from: data)
                return LocalModelResults(models, hardware: mac, layout: layout, sort: saved).rows.map(\.name)
            }
            XCTAssertEqual(try names(.reverse), ["Fast", "Another", "Wide", "Narrow", "Unknown"])
            XCTAssertEqual(try names(.forward), ["Narrow", "Another", "Wide", "Fast", "Unknown"])
        }
    }

    func testPopularitySortsRepositoryTotalsWithoutChangingScoresOrDownloadSize() throws {
        func listing(_ name: String, _ downloads: UInt64, bytes: UInt64) throws -> LocalModelRow {
            let stats: [String: Any] = ["all_time": downloads, "as_of": "2026-12-27"]
            return try row(name, weights: bytes, specs: ["hugging_face_downloads": stats])
        }
        let popular = try listing("Popular", 5_000_000_000, bytes: 10)
        let second = try listing("Another variant", 5_000_000_000, bytes: 30)
        let fewer = try listing("Fewer", 92, bytes: 20)
        let zero = try listing("Zero", 0, bytes: 40)
        let unknown = try row("Unknown", weights: 50)
        let models = [unknown, popular, zero, second, fewer]
        XCTAssertNil(unknown.popularity)
        XCTAssertEqual(zero.popularity, 0)
        XCTAssertTrue(popular.popularityDetails.contains("2026-12-27"))
        XCTAssertEqual(Set(models.compactMap { $0.score?.points }).count, 1)
        XCTAssertEqual(LocalModelSort.Column.popularity.initialOrder, .reverse)
        func names(_ column: LocalModelSort.Column, _ order: SortOrder) throws -> [String] {
            let data = try JSONEncoder().encode([LocalModelSort(column: column, order: order)])
            let sort = try JSONDecoder().decode([LocalModelSort].self, from: data)
            return LocalModelResults(models, hardware: mac, sort: sort).rows.map(\.name)
        }
        XCTAssertEqual(try names(.popularity, .reverse), ["Another variant", "Popular", "Fewer", "Zero", "Unknown"])
        XCTAssertEqual(try names(.popularity, .forward), ["Zero", "Fewer", "Another variant", "Popular", "Unknown"])
        XCTAssertEqual(try names(.download, .reverse), ["Unknown", "Zero", "Another variant", "Fewer", "Popular"])
    }

    func testMissingMetadataAndQuantizationLabelsSortNaturally() throws {
        let small = try row("Qwen3.9 800M (IQ_1_M)", memory: 20)
        let medium = try row("Qwen3.10 9B-A5B (Q4_K_S)", memory: 16)
        let large = try row("Qwen4 35B-A3B (IQ3_XXS)", memory: 8)
        let unknown = try row("Plain")
        let rows = [unknown, large, medium, small]
        let cases: [(LocalModelSort.Column, [LocalModelRow])] = [
            (.version, [small, medium, large]), (.size, [small, medium, large]),
            (.active, [large, medium]), (.quantization, [small, large, medium]),
            (.variant, [large, medium, small]),
        ]
        for (column, expected) in cases {
            for order in [SortOrder.forward, .reverse] {
                let sort = LocalModelSort(column: column, order: order)
                let result = LocalModelResults(rows, hardware: mac, sort: [sort])
                let ids = (order == .forward ? expected : Array(expected.reversed())).map(\.id)
                XCTAssertEqual(Array(result.rows.prefix(ids.count)).map(\.id), ids, "\(column) \(order)")
                XCTAssertTrue(result.rows.suffix(rows.count - ids.count).contains { $0.id == unknown.id })
            }
        }
        let file = LocalModelComparison(name: "Imported", file: "Inkling-2-Mini-UD-IQ3_XXS.gguf")
        XCTAssertEqual(file.version, "2")
        XCTAssertNil(file.parametersB)
        XCTAssertEqual(file.quantization?.format, "UD-IQ3")
        XCTAssertEqual(file.quantization?.variant, "XXS")
        XCTAssertEqual(LocalModelComparison(name: "Small (Q4_0)").quantization?.name, "Q4_0")
        XCTAssertEqual(LocalModelComparison(name: "Small (BF16)").quantization?.format, "BF16")
        XCTAssertNil(LocalModelComparison(name: "Mystery-Q4_K_M").version)
        XCTAssertNil(LocalModelComparison(name: "Qwen-7B-v2507").version)
        XCTAssertEqual(LocalModelComparison.importedFamily(name: "My File", file: "Qwen-7B.gguf",
                                                           repository: "org/repo"), "Qwen")
        XCTAssertEqual(LocalModelComparison.importedFamily(name: "My File", file: "My-Model-IQ1_M.gguf",
                                                           repository: nil), "GGUF")
        let partial = try row("Qwen4 35B-A3B", specs: ["parameters_b": 35])
        XCTAssertEqual(partial.comparison.version, "4")
        XCTAssertEqual(partial.comparison.activeParametersB, 3)
        XCTAssertNil(partial.score?.reference)
    }

    func testImportedCatalogLabelsRetainActiveSizeAndGradeWithoutBorrowingEvidence() {
        let qwen = LocalModelComparison(name: "Qwen 4 35B (3B-IQ3-XXS)")
        XCTAssertEqual(qwen.parametersB, 35)
        XCTAssertEqual(qwen.activeParametersB, 3)
        XCTAssertEqual(qwen.quantization?.name, "IQ3_XXS")
        XCTAssertNil(qwen.score.benchmark)
        let muse = LocalModelComparison(name: "Muse Glimmer 1.5 30B (30B-Q4_K-M)")
        XCTAssertEqual(muse.activeParametersB, 30)
        XCTAssertEqual(muse.quantization?.name, "Q4_K_M")
    }

    func testFamilyVersionsGroupMajorReleasesAndOnlyShuffleVisibleModels() throws {
        let rows = try [
            row("Qwen4 7B", family: "Qwen"), row("Qwen 4.1 9B", family: "Qwen"),
            row("Qwen3.8 4B", family: "Qwen"), row("QwQ", family: "Qwen"),
            row("Gemma 4 8B", family: "Gemma"), row("Minico", family: "Minico", specs: ["version": "M2"]),
        ]
        let results = LocalModelResults(rows, hardware: mac, layout: .families,
            sort: [.init(column: .version, order: .reverse)],
            collapsedVersions: [.init(family: "qwen", title: "4.x")])
        let qwen = try XCTUnwrap(results.groups.first { $0.id == .family("qwen") })
        XCTAssertEqual(qwen.versions.map(\.title), ["4.x", "3.x", "Unversioned"])
        XCTAssertEqual(qwen.versions[0].rows.map(\.name), ["Qwen 4.1 9B", "Qwen4 7B"])
        XCTAssertEqual(Set(results.rows.map(\.name)), ["Qwen3.8 4B", "QwQ", "Gemma 4 8B", "Minico"])
        XCTAssertEqual(results.groups.first { $0.id == .family("minico") }?.versions.first?.title, "M2")
        let filtered = LocalModelResults(rows, hardware: mac, layout: .families, query: "9B")
        XCTAssertEqual(filtered.groups.flatMap(\.versions).map(\.title), ["4.x"])
        XCTAssertEqual(filtered.rows.map(\.name), ["Qwen 4.1 9B"])
    }

    func testCollapsedFamiliesStayOutOfShuffleAndFocusIsExact() throws {
        let input = try [
            row("First", family: "Qwen", installed: true), row("Second", family: " qWEN "),
            row("Related Qwen", family: "Qwen derivative"), row("Archived", family: "Qwen", archived: true),
        ]
        let hidden: Set<String> = ["qwen"]
        let grouped = LocalModelResults(input, hardware: mac, layout: .families, collapsedFamilies: hidden)
        XCTAssertEqual(grouped.groups.first?.rows.count, 2)
        XCTAssertEqual(grouped.rows.map(\.id), ["Related Qwen"])
        XCTAssertNil(grouped.randomID(excluding: "Related Qwen"))
        let closed = LocalModelResults(input, hardware: mac, layout: .families, query: "First", collapsedFamilies: hidden)
        XCTAssertEqual(closed.groups.count, 1)
        XCTAssertTrue(closed.rows.isEmpty)
        for layout in LocalModelLayout.allCases {
            let focused = LocalModelResults(input, hardware: mac, layout: layout,
                                            family: "QWEN", collapsedFamilies: hidden)
            XCTAssertEqual(focused.rows.map(\.id), ["First", "Second"])
            XCTAssertNil(focused.groups.first?.title)
            XCTAssertEqual(focused.randomID(excluding: "First"), "Second")
            let filtered = LocalModelResults(input, hardware: mac, layout: layout, query: "s",
                                             family: "Qwen", download: .downloaded)
            XCTAssertEqual(filtered.rows.map(\.id), ["First"])
            let archived = LocalModelResults(input, hardware: mac, layout: layout, archive: true, family: "Qwen")
            XCTAssertEqual(archived.rows.map(\.id), ["Archived"])
        }
    }

    @MainActor func testInlineDetailsUseFewerLinesWhenGroupsFitSideBySide() throws {
        let model = try XCTUnwrap(row("Sample", passed: 3).descriptor)
        let details = LocalModelSetupDialog(
            model: model, guidance: .init(description: nil, efforts: [.low, .high], defaultEffort: .high),
            state: .available, memoryGB: 24, installedDirectory: nil, inline: true,
            primaryActionTitle: "Download", canSubmit: true, isDownloading: false,
            close: {}, stopDownload: {}, submit: {}
        ) { EmptyView() }

        // Each individual label fits at both widths. Only the number of
        // groups sharing a line should change the height.
        func height(at width: CGFloat) -> CGFloat {
            NSHostingView(rootView: details.frame(width: width)).fittingSize.height
        }
        let wide = height(at: 800)
        XCTAssertGreaterThan(wide, 0)
        XCTAssertLessThan(wide, height(at: 400))
    }

    @MainActor func testInlineDownloadReservesBothProgressLinesWhilePreparing() throws {
        let model = try XCTUnwrap(row("Sample").descriptor)
        func height(_ state: LocalModelInstallState) -> CGFloat {
            let details = LocalModelSetupDialog(
                model: model, guidance: .init(description: nil),
                state: state, installedDirectory: nil, inline: true,
                primaryActionTitle: "Download", canSubmit: false, isDownloading: state.isBusy,
                close: {}, stopDownload: {}, submit: {}
            ) { EmptyView() }
            return NSHostingView(rootView: details.frame(width: 800)).fittingSize.height
        }

        let preparing = height(.checking)
        XCTAssertGreaterThan(preparing, height(.available))
        XCTAssertEqual(height(.downloading(downloaded: 0, total: 0)), preparing)
        XCTAssertEqual(height(.downloading(downloaded: 100, total: model.size)), preparing)
        XCTAssertEqual(height(.downloading(downloaded: 100, total: model.size, bytesPerSecond: 32_000_000)), preparing)
        XCTAssertEqual(height(.downloading(downloaded: model.size, total: model.size, bytesPerSecond: 0)), preparing)
    }

    func testCompatiblePinsWithChatEvidenceRankAheadOfRecency() throws {
        let rows = try [
            row("Too large", memory: 48, released: "2026-12-25", passed: 3),
            row("New", released: "2026-12-24"),
            row("One", passed: 1), row("Zero", passed: 0),
            row("Two", passed: 2), row("Recent", released: "2026-12-20", passed: 3),
            row("Measured", released: "2026-01-01", passed: 3, tested: true),
        ]
        let list = LocalModelResults(rows, hardware: mac, sort: [])
        XCTAssertEqual(list.groups.map(\.id), [.picks, .models])
        XCTAssertEqual(list.groups.first?.rows.map(\.id), ["Measured", "Recent"])
        XCTAssertEqual(list.groups.last?.rows.map(\.id), ["Two", "New", "One", "Zero", "Too large"])

        // Neither a similar chip nor a different memory configuration earns a match.
        for other in [LocalModelHardware(memoryGB: 32, appleSilicon: true, chip: "Apple M2"),
                      LocalModelHardware(memoryGB: 64, appleSilicon: true, chip: "Apple M2 Pro"),
                      LocalModelHardware(memoryGB: 32, appleSilicon: true)] {
            let result = LocalModelResults(Array(rows.suffix(2)), hardware: other, sort: [])
            XCTAssertEqual(result.rows.map(\.id), ["Recent", "Measured"])
        }
    }

    func testReferenceWindowMustFitTheBudgetForPicksAndRunnable() throws {
        // This 31.8 GiB estimate rounds to 32G. The recommended Mac size is
        // the same as the smaller model's, but its cache is much larger.
        let rows = try [
            row("Large cache", memory: 32, passed: 3, weights: 16_810_000_000, cache: 17_336_762_368),
            row("Small cache", memory: 32, passed: 3, weights: 16_810_000_000, cache: 275_873_792),
        ]
        let list = LocalModelResults(rows, hardware: mac, sort: [])
        XCTAssertEqual(list.groups.map(\.id), [.picks, .models])
        XCTAssertEqual(list.groups.first?.rows.map(\.id), ["Small cache"])
        XCTAssertEqual(list.groups.last?.rows.map(\.id), ["Large cache"])
        for layout in LocalModelLayout.allCases {
            let filtered = LocalModelResults(rows, hardware: mac, layout: layout, runnable: true)
            XCTAssertEqual(filtered.rows.map(\.id), ["Small cache"])
        }
    }

    func testFitChecksSystemAndMetalHeadroomBeforeShowingHardwareResults() throws {
        let gib: UInt64 = 1 << 30
        let model = try XCTUnwrap(row("Measured", memory: 32, tested: true, weights: 15 * gib, cache: 3 * gib).descriptor)
        func fit(available: UInt64, workingSet: UInt64 = 25, allocated: UInt64 = 0) -> LocalModelHardware.Fit {
            let hardware = LocalModelHardware(memoryGB: 32, appleSilicon: true, chip: "Apple M2 Pro",
                availableMemoryBytes: available * gib, recommendedWorkingSetBytes: workingSet * gib,
                allocatedMetalBytes: allocated * gib)
            return hardware.fit(for: model)
        }
        // 18 GiB fits each budget independently, even though their reserves
        // would leave too little memory if subtracted from a single pool.
        XCTAssertEqual(fit(available: 21), .likely)
        XCTAssertEqual(fit(available: 20), .reducedContext)
        XCTAssertEqual(fit(available: 17), .mayFit)
        XCTAssertEqual(fit(available: 32, workingSet: 24), .reducedContext)
        XCTAssertEqual(fit(available: 32, allocated: 4), .mayFit)
        XCTAssertEqual(fit(available: 1), .insufficientMemory)
        XCTAssertEqual(fit(available: 32, allocated: 30), .insufficientMemory)

        let weightsOnly = try XCTUnwrap(row("Imported", weights: 24 * gib).descriptor)
        XCTAssertEqual(mac.fit(for: weightsOnly), .insufficientMemory)
        let smallMac = LocalModelHardware(memoryGB: 16, appleSilicon: true, recommendedWorkingSetBytes: 12 * gib)
        let smallModel = try XCTUnwrap(row("Small", weights: 8 * gib).descriptor)
        XCTAssertEqual(smallMac.fit(for: smallModel), .insufficientMemory)
    }

    func testTemporaryMemoryShortageDoesNotPromoteAModelToRunnable() throws {
        let gib: UInt64 = 1 << 30
        let glimmer = try row("Muse Glimmer", memory: 20, passed: 3, weights: 12 * gib, cache: gib / 2)
        let model = try XCTUnwrap(glimmer.descriptor)
        func hardware(available: UInt64) -> LocalModelHardware {
            LocalModelHardware(memoryGB: 32, appleSilicon: true,
                               availableMemoryBytes: available, recommendedWorkingSetBytes: 24 * gib)
        }
        let busy = hardware(available: 96 * gib / 10)
        XCTAssertEqual(busy.fit(for: model), .mayFit)
        XCTAssertTrue(LocalModelResults([glimmer], hardware: busy, runnable: true).rows.isEmpty)
        XCTAssertEqual(LocalModelResults([glimmer], hardware: busy, sort: []).groups.first?.id, .models)
        XCTAssertEqual(hardware(available: 2 * gib).fit(for: model), .insufficientMemory)
        XCTAssertEqual(hardware(available: 14 * gib + 1).fit(for: model), .reducedContext)
        XCTAssertEqual(hardware(available: 16 * gib).fit(for: model), .likely)
        let tooLarge = try XCTUnwrap(row("At Metal limit", weights: 18 * gib).descriptor)
        XCTAssertEqual(busy.fit(for: tooLarge), .insufficientMemory)
    }

    func testPicksAreDiverseAndFamiliesPreserveEveryVariant() throws {
        let rows = try [
            row("A1", family: "Alpha", passed: 3), row("A2", family: " alpha ", passed: 3),
            row("B", passed: 3), row("C", passed: 3), row("D", passed: 3),
        ]
        let list = LocalModelResults(rows, hardware: mac, sort: [])
        XCTAssertEqual(list.groups.first?.rows.map(\.id), ["A1", "B", "C"])
        XCTAssertEqual(list.groups.last?.rows.map(\.id), ["A2", "D"])
        let families = LocalModelResults(rows, hardware: mac, layout: .families)
        XCTAssertEqual(families.groups.map(\.title), ["Alpha", "B", "C", "D"])
        XCTAssertEqual(families.groups.first?.rows.map(\.id), ["A1", "A2"])
        XCTAssertEqual(families.rows.map(\.id).sorted(), list.rows.map(\.id).sorted())
        XCTAssertEqual(families.rows.count, rows.count)
    }

    func testMissingTestsAndNonChatEntriesNeverCreatePicks() throws {
        let rows = try [row("Unscored"), row("Failed runtime", passed: 3, verified: false),
                        row("Decision", passed: 3, category: .decision), row("Oversized", memory: 64, passed: 3)]
        let list = LocalModelResults(rows, hardware: mac, sort: [])
        XCTAssertEqual(list.groups.map(\.id), [.models])
        XCTAssertEqual(list.rows.count, rows.count)
        let noMetal = LocalModelHardware(memoryGB: 32, appleSilicon: false, metalAvailable: false)
        let filtered = LocalModelResults(rows, hardware: noMetal, runnable: true)
        XCTAssertEqual(filtered.rows.map(\.id), ["Decision"])
        XCTAssertNil(filtered.randomID(excluding: "Decision"))
    }

    func testFilteringAndShuffleUseOnlyVisibleRows() throws {
        let rows = try [
            row("A", family: "Example", installed: true, capabilities: ["Reasoning", "Vision"]),
            row("B", family: "Example", capabilities: ["Reasoning", "Vision"]),
            row("C", family: "Example", memory: 64, capabilities: ["Reasoning", "Vision"]),
            row("D", family: "Example", capabilities: ["Reasoning"]),
            row("E", capabilities: ["Reasoning", "Vision"]),
        ]
        for layout in LocalModelLayout.allCases {
            let result = LocalModelResults(rows, hardware: mac, layout: layout, query: " example \n",
                                           capabilities: ["Reasoning", "Vision"], runnable: true)
            XCTAssertEqual(result.rows.map(\.id), ["A", "B"])
            XCTAssertEqual(result.randomID(excluding: "A"), "B")
            XCTAssertEqual(result.randomID(excluding: "B"), "A")
            let installed = LocalModelResults(rows, hardware: mac, layout: layout, download: .downloaded)
            XCTAssertEqual(installed.rows.map(\.id), ["A"])
            XCTAssertNil(installed.randomID(excluding: "A"))
            let empty = LocalModelResults(rows, hardware: mac, layout: layout, query: "Missing")
            XCTAssertTrue(empty.groups.isEmpty)
            XCTAssertNil(empty.randomID(excluding: nil))
        }
    }

    func testArchivedPinsStayInTheMainListIfInstalledOrRunning() throws {
        let rows = try [row("Archived", passed: 3, archived: true),
                        row("Installed", passed: 3, archived: true, installed: true),
                        row("Running", passed: 3, archived: true, running: true)]
        let list = LocalModelResults(rows, hardware: mac, sort: [])
        XCTAssertEqual(list.groups.map(\.id), [.models])
        XCTAssertEqual(list.rows.map(\.id), ["Installed", "Running"])
        let archive = LocalModelResults(rows, hardware: mac, archive: true, download: .downloaded)
        XCTAssertEqual(archive.rows.map(\.id), ["Archived"])
    }

    func testExplicitSortBypassesPicksAndKeepsUnknownValuesLast() throws {
        let rows = try [row("Z", memory: 16, released: "2026-01-01", passed: 3),
                        row("A", memory: 24), row("B", memory: 8, released: "2026-02-01")]
        for direction in [SortOrder.forward, .reverse] {
            let sort = [LocalModelSort(column: .released, order: direction)]
            let saved = try JSONEncoder().encode(sort)
            let restored = try JSONDecoder().decode([LocalModelSort].self, from: saved)
            let list = LocalModelResults(rows, hardware: mac, sort: restored)
            XCTAssertEqual(list.groups.map(\.id), [.models])
            XCTAssertEqual(list.rows.map(\.id), direction == .forward ? ["Z", "B", "A"] : ["B", "Z", "A"])
        }
        for column in [LocalModelSort.Column.memory, .download] {
            let list = LocalModelResults(rows, hardware: mac, sort: [.init(column: column)])
            XCTAssertEqual(list.rows.map(\.id), ["B", "Z", "A"])
        }
    }

    func testTransferProgressDoesNotChangeRankOrFabricateUnknownTotals() throws {
        XCTAssertNil(LocalModelInstallState.checking.fraction)
        XCTAssertNil(LocalModelInstallState.downloading(downloaded: 7, total: 0).fraction)
        XCTAssertEqual(LocalModelInstallState.downloading(downloaded: 12, total: 10).fraction, 1)
        let first = try row("A", passed: 3)
        for bytes in [UInt64(1), 50, 99] {
            let second = try row("B", state: .downloading(downloaded: bytes, total: 100))
            let list = LocalModelResults([second, first], hardware: mac)
            XCTAssertEqual(list.rows.map(\.id), ["A", "B"])
            XCTAssertEqual(list.rows.last?.download?.fraction, Double(bytes) / 100)
            XCTAssertEqual(list.rows.last?.status, "Downloading")
        }
        XCTAssertEqual(try row("B", state: .failed("Offline")).status, "Failed")
        XCTAssertEqual(try row("B", installed: true, state: .installed).status, "Downloaded")
    }
}
