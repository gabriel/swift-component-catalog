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
                     weights: UInt64? = nil, cache: UInt64? = nil, cacheTokens: UInt32 = 262_144,
                     quantizedCache: UInt64? = nil, context: UInt32? = nil, specs: [String: Any]? = nil,
                     variantGroup: String? = nil, repository: String? = nil,
                     quantization: String? = nil, sha256: String? = nil, speed: ClosedRange<Int>? = nil) throws -> LocalModelRow {
        var properties: [String: Any] = [
            "id": id, "name": id, "family": family ?? id, "size": memory * 1_000_000_000,
            "memory_gb": memory, "category": category.rawValue, "archived": archived,
            "license_url": "https://example.com/license", "capabilities": capabilities,
        ]
        if let repository { properties["repository"] = repository }
        if let specs { properties["model_specs"] = specs }
        if let sha256 { properties["sha256"] = sha256 }
        if let quantization { properties["quantization"] = quantization }
        if let weights { properties["size"] = weights }
        if let cache {
            var estimate: [String: Any] = ["tokens": cacheTokens, "standard_bytes": cache]
            if let quantizedCache { estimate["quantized_bytes"] = quantizedCache }
            properties["kv_cache_estimate"] = estimate
        }
        if let context { properties["limit"] = ["context": context] }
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
        return LocalModelRow(id: id, name: id, variantGroup: variantGroup, help: "", descriptor: pin, status: nil,
                             isRunning: running, installed: installed, isChat: category == .llm, download: state,
                             estimatedTokensPerSecond: speed)
    }

    func testVariantsGroupOnlyMatchingFilesFromTheSamePublisher() throws {
        let light = try row("Mini Q4", family: "Mini", memory: 4, released: "2026-01-01", installed: true,
                            variantGroup: "Mini", repository: "a/mini", quantization: "Q4_K_M")
        let heavy = try row("Mini Q8", family: "Mini", memory: 8, released: "2026-01-03",
                            variantGroup: "Mini", repository: "a/mini", quantization: "Q8_0")
        let other = try row("Second Q6", family: "Mini", memory: 6, variantGroup: "Mini",
                            repository: "b/mini", quantization: "Q6_K")
        let input = [heavy, other, light]
        for layout in LocalModelLayout.allCases {
            let result = LocalModelResults(input, hardware: mac, layout: layout, sort: [.init(column: .download)])
            let section = try XCTUnwrap(result.groups.first)
            let listings = (section.versions.first ?? section).listings
            XCTAssertEqual(listings.count, 2)
            guard case .variants(let group) = listings[0], case .single(let single) = listings[1] else {
                return XCTFail("Expected one grouped model and a separate publisher")
            }
            XCTAssertEqual(group.rows.map(\.id), [light.id, heavy.id])
            XCTAssertEqual(single.id, other.id)
            XCTAssertTrue(group.sharedColumns.isSuperset(of: [.score, .popularity, .family]))
            XCTAssertTrue(group.sharedColumns.isDisjoint(with: [.speed, .download, .memory, .released]))
        }
        let installed = LocalModelResults(input, hardware: mac, download: .downloaded)
        guard case .single(let match) = installed.groups.first?.listings.first else {
            return XCTFail("One remaining match should be directly selectable")
        }
        XCTAssertEqual(match.id, light.id)
    }

    func testRecommendedVariantsChooseAfterFilteringAndBeforeSorting() throws {
        let tiny = try row("Tiny", family: "Mini", memory: 2, variantGroup: "Mini",
                           repository: "a/mini", quantization: "UD-IQ1_M", speed: 30...40)
        let balanced = try row("Balanced", family: "Mini", memory: 8, variantGroup: "Mini",
                               repository: "a/mini", quantization: "UD-Q4_K_M", speed: 25...30)
        let large = try row("Large", family: "Mini", memory: 12, installed: true, variantGroup: "Mini",
                            repository: "a/mini", quantization: "Q8_0", speed: 10...20)
        let other = try row("Other", family: "Mini", variantGroup: "Mini", repository: "b/mini", quantization: "Q4_0")
        let files = [large, other, tiny, balanced]
        for layout in LocalModelLayout.allCases {
            let matches = LocalModelResults(files, hardware: mac, layout: layout, sort: [.init(column: .download)],
                                            download: .notDownloaded, recommendedOnly: true)
            XCTAssertEqual(Set(matches.rows.map(\.id)), ["Balanced", "Other"])
            XCTAssertEqual(matches.recommendations?.variantCounts["Balanced"], 2)
            let searched = LocalModelResults(files, hardware: mac, layout: layout, query: "IQ1_M", recommendedOnly: true)
            XCTAssertEqual(searched.rows.map(\.id), ["Tiny"])
            XCTAssertEqual(searched.randomID(excluding: nil), "Tiny")
            let installed = LocalModelResults(files, hardware: mac, layout: layout, recommendedOnly: true)
            XCTAssertEqual(Set(installed.rows.map(\.id)), ["Large", "Other"])
            XCTAssertEqual(LocalModelResults(files, hardware: mac, layout: layout).rows.count, 4)
        }
    }

    func testRecommendationsUseChatEvidenceAndHeadroomWithoutDependingOnCatalogOrder() throws {
        let gib: UInt64 = 1 << 30
        let busy = LocalModelHardware(memoryGB: 32, appleSilicon: true, chip: "Apple M2 Pro", availableMemoryBytes: 20 * gib)
        func file(_ name: String, _ quant: String, _ weights: UInt64, passed: Int? = nil,
                  tested: Bool = false, speed: ClosedRange<Int>? = nil) throws -> LocalModelRow {
            try row(name, passed: passed, tested: tested, weights: weights, cache: gib / 4,
                    variantGroup: "Mini", repository: "a/mini", quantization: quant, speed: speed)
        }
        let tight = try file("Tight", "Q4_0", 17 * gib)
        let light = try file("Light", "UD-IQ3_XXS", 16 * gib)
        let measured = try file("Measured", "Q3_K_M", 16 * gib, passed: 3, tested: true)
        let passed = try file("Passed", "Q4_0", 15 * gib, passed: 3)
        let faster = try file("Faster", "Q4_K_M", 15 * gib, speed: 20...25)
        let slower = try file("Slower", "Q8_0", 14 * gib, speed: 12...16)
        for (input, expected) in [([tight, light], light), ([light, faster, slower], faster),
                                  ([passed, faster], passed), ([measured, passed], measured)] {
            for files in [input, Array(input.reversed())] {
                let result = LocalModelResults(files, hardware: busy, sort: [], recommendedOnly: true)
                XCTAssertEqual(result.rows.map(\.id), [expected.id])
            }
        }
    }

    func testRecommendationsDoNotFallBackToUnlikelyOrFailedFiles() throws {
        let files = try [
            row("Too large", memory: 48), row("Runtime failure", verified: false),
            row("Chat failures", passed: 1), row("May fit", weights: 16 << 30),
            row("Less context", weights: 10 << 30, cache: 12 << 30),
        ]
        let busy = LocalModelHardware(memoryGB: 32, appleSilicon: true, availableMemoryBytes: 16 << 30)
        let results = LocalModelResults(files, hardware: busy, recommendedOnly: true)
        XCTAssertTrue(results.hasMatches)
        XCTAssertTrue(results.groups.isEmpty)
        XCTAssertNil(results.randomID(excluding: nil))
        XCTAssertFalse(LocalModelResults(files, hardware: busy, query: "missing", recommendedOnly: true).hasMatches)
        XCTAssertEqual(LocalModelResults(files, hardware: busy).rows.count, files.count)
    }

    func testScoreBelongsToTheBaseModelEvenWhenFilteringLeavesOneFile() throws {
        func build(_ quant: String, _ configuration: String) throws -> LocalModelRow {
            let score: [String: Any] = ["points": 24, "source": "Index", "configuration": configuration,
                                        "as_of": "2026-12-29", "source_url": "https://example.org/result"]
            return try row("Mini " + quant, family: "Mini", specs: ["catalog_score": score],
                           variantGroup: "Mini", repository: "a/mini", quantization: quant)
        }
        let first = try build("IQ1_M", "Mini")
        let second = try build("IQ3_XXS", "Mini")
        for layout in LocalModelLayout.allCases {
            func listing(_ rows: [LocalModelRow], query: String = "") throws -> LocalModelResults.Listing {
                let results = LocalModelResults(rows, hardware: mac, layout: layout, query: query)
                let section = try XCTUnwrap(results.groups.first)
                return try XCTUnwrap((section.versions.first ?? section).listings.first)
            }
            guard case .variants(let group) = try listing([first, second]),
                  case .single(let single) = try listing([first, second], query: "IQ1_M"),
                  case .variants(let conflicting) = try listing([first, build("Q4_K_M", "Other")])
            else { return XCTFail("Unexpected model groups") }
            XCTAssertEqual(group.score?.points, 24)
            XCTAssertTrue(group.rows.allSatisfy { $0.score == nil })
            XCTAssertNil(single.score)
            XCTAssertNil(conflicting.score)
        }
    }

    func testRecommendationsKeepSiblingsTogetherAndIdentifyTheExactPick() throws {
        let pick = try row("A Q4", family: "A", passed: 3, variantGroup: "A", repository: "a/a", quantization: "Q4_K_M")
        let sibling = try row("A Q8", family: "A", passed: 0, variantGroup: "A", repository: "a/a", quantization: "Q8_0")
        let result = LocalModelResults([sibling, pick], hardware: mac, sort: [])
        XCTAssertEqual(result.groups.map(\.id), [.picks])
        guard case .variants(let group) = result.groups.first?.listings.first else { return XCTFail("Missing group") }
        XCTAssertEqual(group.pickID, pick.id)
        XCTAssertEqual(group.rows.map(\.id), [pick.id, sibling.id])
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
        XCTAssertEqual(columns(.score, tree: false), [.context, .memory])
    }

    @MainActor func testListKeepsEstimatedRAMAlongsideSpeedAndSelectedColumns() {
        func columns(_ width: CGFloat, sort: LocalModelSort.Column = .score,
                     grouped: Bool = false) -> Set<LocalModelSort.Column> {
            LocalModelLine(hardware: mac, sortedBy: LocalModelSort(column: sort),
                           width: width, showsTree: false, showsEstimatedSpeed: true,
                           groupsVariants: grouped).secondaryColumns
        }
        for width: CGFloat in [800, 960, 1120] {
            XCTAssertEqual(columns(width), [.memory])
            XCTAssertEqual(columns(width, sort: .memory), [.memory])
            XCTAssertEqual(columns(width, sort: .context), [.memory, .context])
        }
        XCTAssertEqual(columns(1200), [.memory, .context])
        XCTAssertEqual(columns(1200, sort: .released), [.memory, .released])
        XCTAssertEqual(columns(1400, sort: .family), [.memory, .context, .released])
        XCTAssertEqual(columns(800, grouped: true), [.memory])
        XCTAssertEqual(columns(1100, sort: .family, grouped: true), [.memory, .context])
        XCTAssertEqual(columns(1400, grouped: true), [.memory, .context, .released])
    }

    func testOnlyPublishedScoresRankModelsAndMissingScoresStayLast() throws {
        func specs(_ points: Double?) -> [String: Any] {
            var values: [String: Any] = [
                "version": "4", "parameters_b": 35, "active_parameters_b": 3,
                "base_eci": ["model": "Sample", "score": 150.88, "as_of": "2026-12-27"] as [String: Any],
                "artificial_analysis": ["model": "Sample", "slug": "sample", "score": 24,
                                        "as_of": "2026-12-29"] as [String: Any],
            ]
            if let points {
                values["catalog_score"] = ["points": points, "source": "Catalog index", "configuration": "Sample (Xhigh)",
                                           "as_of": "2026-12-29", "source_url": "https://example.org/result"] as [String: Any]
            }
            return values
        }
        let passed = try row("First", memory: 64, passed: 3, specs: specs(12.5), quantization: "IQ3_XXS")
        let failed = try row("Second", passed: 0, specs: specs(12.5))
        let zero = try row("Zero", specs: specs(0))
        let removed = try row("Evidence only", passed: 3, specs: specs(nil))
        let imported = try row("Imported 8B")
        let input = [zero, removed, imported, failed, passed]
        for layout in LocalModelLayout.allCases {
            let result = LocalModelResults(input, hardware: mac, layout: layout)
            XCTAssertEqual(result.rows.map(\.id), [passed.id, failed.id, zero.id, removed.id, imported.id])
            XCTAssertEqual(result.rows.compactMap { $0.baseScore?.points }, [12.5, 12.5, 0])
            let lowest = LocalModelResults(input, hardware: mac, layout: layout, sort: [.init(column: .score)])
            XCTAssertEqual(lowest.rows.map(\.id), [zero.id, passed.id, failed.id, removed.id, imported.id])
        }
        XCTAssertNil(imported.score)
        XCTAssertNil(removed.score)
        XCTAssertNil(passed.score)
        let score = try XCTUnwrap(failed.score)
        XCTAssertTrue(score.explanation.contains("Catalog index"))
        XCTAssertTrue(score.explanation.contains("Sample (Xhigh) before quantization"))
        XCTAssertEqual(passed.comparison.version, "4")
        XCTAssertEqual(passed.comparison.parametersB, 35)
        XCTAssertEqual(passed.comparison.activeParametersB, 3)
        XCTAssertEqual(passed.comparison.quantization?.format, "IQ3")
        XCTAssertEqual(passed.comparison.quantization?.variant, "XXS")
        XCTAssertEqual(LocalModelResults(input, hardware: mac, runnable: true).rows.first?.id, failed.id)
    }

    func testThroughputRequiresMatchingEvidenceAndNeverSuppliesAScore() throws {
        let digest = String(repeating: "a", count: 64)
        func evidence(exact: Bool = true, speed: Double = 35,
                      edition: String = "v2-js0.3-2026-12-27-r2") -> [String: Any] {
            let run: [String: Any] = ["file": "sample.gguf", "hardware": "Mac mini", "tested": "2026-12-23",
                                      "score": 69.8, "tokens_per_second": speed]
            var source: [String: Any] = ["edition": edition, "measurements": [run]]
            if exact { source["file_sha256"] = digest }
            return ["kingy": source]
        }
        let direct = try row("Direct", passed: 3, specs: evidence(), sha256: digest)
        let other = try row("Other", specs: evidence(exact: false))
        XCTAssertNil(direct.score)
        XCTAssertNil(other.score)
        XCTAssertEqual(direct.comparison.throughput?.fileSHA256, digest)
        XCTAssertEqual(other.comparison.throughput?.measurements.first?.tokensPerSecond, 35)
        for hash in [nil, String(repeating: "b", count: 64)] {
            XCTAssertNil(try row("Stale", specs: evidence(), sha256: hash).comparison.throughput)
        }
        for invalid in [evidence(speed: 0), evidence(edition: "future")] {
            XCTAssertNil(try row("Unsupported", specs: invalid, sha256: digest).comparison.throughput)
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
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(unknown.popularityLabel(locale: locale), "—")
        XCTAssertEqual(zero.popularityLabel(locale: locale), "0")
        XCTAssertEqual(fewer.popularityLabel(locale: locale), "92")
        XCTAssertEqual(try listing("Thousands", 10_275, bytes: 10).popularityLabel(locale: locale), "10.3K")
        XCTAssertEqual(try listing("Millions", 3_699_999, bytes: 10).popularityLabel(locale: locale), "3.7M")
        XCTAssertEqual(popular.popularityLabel(locale: locale), "5.0B")
        XCTAssertTrue(popular.popularityDetails.contains(5_000_000_000.formatted()))
        XCTAssertNil(unknown.popularity)
        XCTAssertEqual(zero.popularity, 0)
        XCTAssertTrue(popular.popularityDetails.contains("2026-12-27"))
        XCTAssertTrue(models.allSatisfy { $0.score == nil })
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
        XCTAssertNil(partial.score)
    }

    func testImportedCatalogLabelsRetainActiveSizeAndGradeWithoutBorrowingEvidence() {
        let qwen = LocalModelComparison(name: "Qwen 4 35B (3B-IQ3-XXS)")
        XCTAssertEqual(qwen.parametersB, 35)
        XCTAssertEqual(qwen.activeParametersB, 3)
        XCTAssertEqual(qwen.quantization?.name, "IQ3_XXS")
        XCTAssertNil(qwen.score)
        XCTAssertNil(qwen.throughput)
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

    func testRunnableAllowsShorterChatsWhilePicksRequireTheReferenceWindow() throws {
        // This 31.8 GiB estimate rounds to 32G. The recommended Mac size is
        // the same as the smaller model's, but its cache is much larger.
        let rows = try [
            row("Large cache", memory: 32, passed: 3, weights: 16_810_000_000, cache: 17_336_762_368),
            row("Small cache", memory: 32, passed: 3, weights: 16_810_000_000, cache: 275_873_792),
        ]
        let mac = LocalModelHardware(memoryGB: 32, appleSilicon: true, recommendedWorkingSetBytes: 25 << 30)
        let list = LocalModelResults(rows, hardware: mac, sort: [])
        XCTAssertEqual(list.groups.map(\.id), [.picks, .models])
        XCTAssertEqual(list.groups.first?.rows.map(\.id), ["Small cache"])
        XCTAssertEqual(list.groups.last?.rows.map(\.id), ["Large cache"])
        for layout in LocalModelLayout.allCases {
            let filtered = LocalModelResults(rows, hardware: mac, layout: layout, runnable: true)
            XCTAssertEqual(filtered.rows.map(\.id), ["Large cache", "Small cache"])
        }
    }

    func testRunnableRequiresRoomForWeightsAndTheSmallestChatCache() throws {
        let gib: UInt64 = 1 << 30
        // Both configurations leave 18 GiB for the model, including 1 GiB for cache.
        let system = LocalModelHardware(memoryGB: 32, appleSilicon: true, availableMemoryBytes: 20 * gib)
        let metal = LocalModelHardware(memoryGB: 32, appleSilicon: true, recommendedWorkingSetBytes: 24 * gib)
        let rows = try [
            row("8-bit", weights: 17 * gib, cache: 2 * gib, cacheTokens: 4_096, quantizedCache: gib / 2),
            row("Both", weights: 17 * gib, cache: 3 * gib, cacheTokens: 8_192, quantizedCache: gib),
            row("Model limit", weights: 17 * gib, cache: gib, cacheTokens: 4_096, context: 2_048),
            row("Exact budget", weights: 17 * gib, cache: 2 * gib, cacheTokens: 8_192),
            row("Too large", weights: 17 * gib, cache: 4 * gib, cacheTokens: 8_192, quantizedCache: 3 * gib),
            row("Too little RAM", memory: 48, weights: 17 * gib, cache: 2 * gib),
            // CPU-only decisions have up to 24 GiB even when Metal limits chat to 18 GiB.
            row("Decision", category: .decision, weights: 17 * gib, cache: 8 * gib),
        ]
        for hardware in [system, metal] {
            for layout in LocalModelLayout.allCases {
                let filtered = LocalModelResults(rows, hardware: hardware, layout: layout, runnable: true)
                XCTAssertEqual(filtered.rows.map(\.id), ["8-bit", "Both", "Model limit"])
            }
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
