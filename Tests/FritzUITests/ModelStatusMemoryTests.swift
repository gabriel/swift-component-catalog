import Darwin
@testable import FritzChatCore
import XCTest

final class ModelStatusMemoryTests: XCTestCase {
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
