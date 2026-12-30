import Darwin
@testable import FritzChatCore
@testable import FritzChatUI
import Metal
import XCTest

final class ModelStatusMemoryTests: XCTestCase {
    func testCustomSummaryPreservesUnavailableReadings() {
        let summary = ModelStatusButton.UnifiedMemory(memory: nil, pressure: nil, expanded: false)
        XCTAssertEqual(summary.totalBytes, ProcessInfo.processInfo.physicalMemory)
        XCTAssertNil(summary.unusedBytes)
        XCTAssertNil(summary.freeAndCachedBytes)
        XCTAssertNil(summary.pageableBytes)
        XCTAssertNil(summary.pressure)
        XCTAssertFalse(summary.expanded)
    }

    @MainActor
    func testGPUMemoryRequiresAnActiveInProcessModel() {
        func showsGPU(_ phases: [LocalModelStatus.Phase], inProcess: Bool = true) -> Bool {
            let models = phases.map { LocalModelStatus(id: $0.title, name: $0.title, phase: $0) }
            return ModelStatusButton(models: models, chatModel: nil, inProcess: inProcess,
                                     selectModel: { _ in }).showsGPUMemory
        }

        XCTAssertFalse(showsGPU([]))
        XCTAssertFalse(showsGPU([.starting]))
        XCTAssertFalse(showsGPU([.stopping]))
        XCTAssertTrue(showsGPU([.loaded]))
        XCTAssertTrue(showsGPU([.starting, .running]))
        XCTAssertFalse(showsGPU([.loaded], inProcess: false))
    }

    func testMetalReadingDoesNotRequireALoadedModel() {
        XCTAssertNil(MemoryReadings.read(inProcess: false).metal)
        let reading = MemoryReadings.read(inProcess: true)
        XCTAssertEqual(reading.metal != nil, MTLCreateSystemDefaultDevice()?.hasUnifiedMemory == true)
    }

    func testDetailsExplainCurrentPressureIndependentlyOfSwap() {
        let swap: UInt64 = 2 << 30
        let normal = MemoryReadings(pressure: .normal, swap: swap).explanation
        XCTAssertTrue(normal.contains("pageable"))
        XCTAssertEqual(normal, MemoryReadings(pressure: .normal, swap: 0).explanation)
        XCTAssertTrue(MemoryReadings(pressure: .warning, swap: 0).explanation.contains("low"))
        XCTAssertTrue(MemoryReadings(pressure: .critical, swap: nil).explanation.contains("critically"))
        XCTAssertTrue(MemoryReadings(pressure: nil, swap: swap).explanation.contains("couldn’t report"))
    }

    func testAvailabilityIncludesPageableMemoryAndCountsCachesOnce() {
        let gib: UInt64 = 1 << 30
        let pageSize: UInt64 = 16_384
        func pages(_ gibibytes: Double) -> UInt32 { UInt32(gibibytes * Double(gib / pageSize)) }
        var stats = vm_statistics64()
        stats.free_count = pages(2)
        stats.speculative_count = pages(0.5) // Already in free_count.
        stats.active_count = pages(9.25)
        stats.inactive_count = pages(8)
        stats.external_page_count = pages(9)
        stats.internal_page_count = pages(8.75)
        stats.purgeable_count = pages(1) // Discardable part of anonymous memory.
        stats.wire_count = pages(6)
        stats.compressor_page_count = pages(6.75)

        let memory = LocalModelHardware.MemoryStatus(stats: stats, pageSize: pageSize, totalBytes: 32 * gib)
        XCTAssertEqual(Double(memory.freeAndCachedBytes) / Double(gib), 11.5)
        XCTAssertEqual(Double(memory.hostEstimateBytes) / Double(gib), 11.5)
        XCTAssertEqual(Double(memory.pageableAppBytes) / Double(gib), 7.75)
        XCTAssertEqual(Double(memory.availableBytes) / Double(gib), 19.25)
        XCTAssertEqual(memory.availableFraction, 0.60, accuracy: 0.005)
        XCTAssertEqual(memory.unusedBytes, 3 * gib / 2)
        XCTAssertEqual(memory.wiredBytes, 6 * gib)
        XCTAssertEqual(memory.compressedBytes, 27 * gib / 4)

        let summary = ModelStatusButton.UnifiedMemory(memory: memory, pressure: .warning, expanded: true)
        XCTAssertEqual(summary.totalBytes, 32 * gib)
        XCTAssertEqual(summary.unusedBytes, memory.unusedBytes)
        XCTAssertEqual(summary.freeAndCachedBytes, memory.freeAndCachedBytes)
        XCTAssertEqual(summary.pageableBytes, memory.pageableAppBytes)
        XCTAssertEqual(summary.pressure, .warning)
        XCTAssertTrue(summary.expanded)
    }

    func testToolbarExcludesPageableAppMemoryOnLoadedMac() {
        let pageSize: UInt64 = 16_384
        func pages(_ gib: Double) -> UInt32 { UInt32(gib * 65_536) }
        var stats = vm_statistics64()
        stats.free_count = pages(0.5)
        stats.speculative_count = pages(0.25)
        stats.external_page_count = pages(3.91)
        stats.internal_page_count = pages(3.5)
        stats.active_count = pages(4)
        stats.inactive_count = pages(3.16)
        stats.wire_count = pages(17)
        stats.compressor_page_count = pages(7.34)
        let memory = LocalModelHardware.MemoryStatus(stats: stats, pageSize: pageSize, totalBytes: 32 << 30)
        XCTAssertEqual(memory.freeAndCachedFraction, 0.13, accuracy: 0.001)
        XCTAssertEqual(memory.availableFraction, 0.24, accuracy: 0.001)
        XCTAssertEqual(memory.pageableAppBytes, UInt64(pages(3.5)) * pageSize)
    }

    func testLargerContextIsSeparateFromAllocatedPadding() throws {
        let data = Data("""
        {"weightBytes":13111281664,"contextBytes":931201024,"computeBytes":164279296,"mappedBytes":0,
         "contextTokens":32768,"allocatedTokens":32768,"quantized":true,"fit":{
         "systemBytes":14206761984,"systemLimitBytes":18253611008,"metalBytes":13419878400,
         "metalLimitBytes":19327352832,"transferBytes":0,"contextTokens":32768,"microbatchTokens":128,
         "quantized":true,"pageable":true,"expandedMetal":false,"checkedAfterLoad":true,
         "minimumContextTokens":4096,"targetContextTokens":32768,
         "contextSystemLimitBytes":2319282339,"contextMetalLimitBytes":6972538880}}
        """.utf8)
        let memory = try JSONDecoder().decode(LocalModelMemory.self, from: data)
        let fit = try XCTUnwrap(memory.fit)
        XCTAssertTrue(fit.expandedAfterLoad)
        XCTAssertEqual(fit.targetContextTokens, memory.contextTokens)
        XCTAssertEqual(memory.extraContextTokens, 0)
        XCTAssertNil(memory.previousContextTokens)
        XCTAssertEqual(fit.contextSystemLimitBytes, 2_319_282_339)
        XCTAssertEqual(fit.contextMetalLimitBytes, 6_972_538_880)
    }

    func testIdleShrinkReportsTheActualChangeWithoutCountingMappedWeightsOrRequiringAFit() throws {
        let data = Data("""
        {"weightBytes":1200000000,"mappedBytes":400000000,"contextBytes":120000000,
         "computeBytes":100000000,"contextTokens":4096,"quantized":true,
         "previousContextTokens":32768,"previousBufferBytes":2240000000}
        """.utf8)
        let memory = try JSONDecoder().decode(LocalModelMemory.self, from: data)
        XCTAssertEqual(memory.previousContextTokens, 32_768)
        XCTAssertEqual(try XCTUnwrap(memory.previousBufferBytes) - memory.bufferBytes, 820_000_000)
        XCTAssertNil(memory.fit)
    }

    func testShortfallUsesTheRejectedBudgetAndNeverInventsAPressureDeficit() throws {
        let fit = """
        {"systemBytes":13300,"systemLimitBytes":12900,"metalBytes":11900,"metalLimitBytes":11840,
         "transferBytes":0,"contextTokens":4664,"microbatchTokens":128,"quantized":true,
         "pageable":true,"expandedMetal":false}
        """
        for (reason, expected) in [("system", UInt64(400)), ("metal", 60), ("pressure", nil)] {
            let data = Data(#"{"reason":"\#(reason)","fit":\#(fit)}"#.utf8)
            let failure = try JSONDecoder().decode(LocalMemoryFailure.self, from: data)
            XCTAssertEqual(failure.shortfallBytes, expected)
            XCTAssertEqual(failure.systemShortfallBytes, reason == "pressure" ? nil : 400)
            XCTAssertEqual(failure.metalShortfallBytes, reason == "pressure" ? nil : 60)
        }
        let memory = """
        {"weightBytes":10,"contextBytes":3,"computeBytes":2,"mappedBytes":4,
         "contextTokens":4700,"allocatedTokens":4864,"quantized":true,"fit":\(fit)}
        """
        let loaded = try JSONDecoder().decode(LocalModelMemory.self, from: Data(memory.utf8))
        XCTAssertEqual(loaded.fit?.expandedAfterLoad, false)
        XCTAssertNil(loaded.fit?.targetContextTokens)
        XCTAssertEqual(loaded.extraContextTokens, 36, "The model limit can hide some allocated padding")
    }

    func testBudgetAtItsLimitDoesNotShowASecondShortfall() throws {
        let data = Data("""
        {"reason":"metal","fit":{"systemBytes":16168300608,"systemLimitBytes":16168300608,
        "metalBytes":15622354720,"metalLimitBytes":14301773824,"transferBytes":0,
        "contextTokens":4096,"microbatchTokens":128,"quantized":true,"pageable":true,"expandedMetal":false}}
        """.utf8)
        let failure = try JSONDecoder().decode(LocalMemoryFailure.self, from: data)
        XCTAssertNil(failure.systemShortfallBytes)
        XCTAssertEqual(failure.metalShortfallBytes, 1_320_580_896)
        XCTAssertEqual(failure.shortfallBytes, failure.metalShortfallBytes)
    }

    func testOverlappingCountersStayWithinPhysicalMemory() {
        var stats = vm_statistics64()
        stats.active_count = 101
        stats.internal_page_count = 102
        let total: UInt64 = 100 * 4096
        let memory = LocalModelHardware.MemoryStatus(stats: stats, pageSize: 4096, totalBytes: total)
        XCTAssertEqual(memory.availableBytes, total)
        XCTAssertEqual(memory.freeAndCachedBytes, 0)

        stats.purgeable_count = 103
        let discardable = LocalModelHardware.MemoryStatus(stats: stats, pageSize: 4096, totalBytes: total)
        XCTAssertEqual(discardable.freeAndCachedBytes, total)
        XCTAssertEqual(discardable.pageableAppBytes, 0)
    }
}
