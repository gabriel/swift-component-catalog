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
        XCTAssertEqual(Double(memory.pageableAppBytes) / Double(gib), 7.75)
        XCTAssertEqual(Double(memory.availableBytes) / Double(gib), 19.25)
        XCTAssertEqual(memory.availableFraction, 0.60, accuracy: 0.005)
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
