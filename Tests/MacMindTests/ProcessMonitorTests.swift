import XCTest
@testable import MacMind

final class ProcessMonitorTests: XCTestCase {
    
    var monitor: ProcessMonitor!
    
    override func setUp() {
        super.setUp()
        monitor = ProcessMonitor()
    }
    
    override func tearDown() {
        monitor = nil
        super.tearDown()
    }
    
    func testGetSnapshotReturnsData() async throws {
        let snapshot = try await monitor.getSnapshot()
        
        XCTAssertGreaterThan(snapshot.processes.count, 0, "Should have at least one process")
        XCTAssertGreaterThan(snapshot.systemMemoryTotal, 0, "Should have total memory")
        XCTAssertGreaterThanOrEqual(snapshot.systemMemoryPercent, 0, "Memory percent should be non-negative")
        XCTAssertLessThanOrEqual(snapshot.systemMemoryPercent, 100, "Memory percent should be <= 100")
    }
    
    func testGetSnapshotContainsMultipleProcesses() async throws {
        let snapshot = try await monitor.getSnapshot()
        
        XCTAssertGreaterThan(snapshot.processes.count, 10, "Should have many processes running")
        
        let uniqueNames = Set(snapshot.processes.map { $0.name })
        XCTAssertGreaterThan(uniqueNames.count, 5, "Should have multiple unique process names")
    }
    
    func testSystemCPURequiresTwoSamples() async throws {
        let first = try await monitor.getSnapshot()
        XCTAssertEqual(first.systemCPU, 0.0, "First sample should return 0 (no delta yet)")
        
        try await Task.sleep(for: .milliseconds(100))
        
        let second = try await monitor.getSnapshot()
        XCTAssertGreaterThanOrEqual(second.systemCPU, 0.0, "Second sample should have real CPU value")
        XCTAssertLessThanOrEqual(second.systemCPU, 100.0, "CPU should be <= 100%")
    }
    
    func testProcessInfoHasValidPID() async throws {
        let snapshot = try await monitor.getSnapshot()
        
        for process in snapshot.processes {
            XCTAssertGreaterThan(process.pid, 0, "PID should be positive")
            XCTAssertFalse(process.name.isEmpty, "Process name should not be empty")
        }
    }
    
    func testTopProcessesByCPUSorted() async throws {
        let snapshot = try await monitor.getSnapshot()
        let top = snapshot.topProcessesByCPU
        
        for i in 1..<top.count {
            XCTAssertGreaterThanOrEqual(top[i-1].cpuUsage, top[i].cpuUsage, "Should be sorted descending by CPU")
        }
    }
    
    func testTopProcessesByMemorySorted() async throws {
        let snapshot = try await monitor.getSnapshot()
        let top = snapshot.topProcessesByMemory
        
        for i in 1..<top.count {
            XCTAssertGreaterThanOrEqual(top[i-1].memoryBytes, top[i].memoryBytes, "Should be sorted descending by memory")
        }
    }
}
