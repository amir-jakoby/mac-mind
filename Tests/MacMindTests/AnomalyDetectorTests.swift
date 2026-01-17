import XCTest
@testable import MacMind

final class AnomalyDetectorTests: XCTestCase {
    
    var detector: AnomalyDetector!
    
    override func setUp() {
        super.setUp()
        detector = AnomalyDetector()
    }
    
    override func tearDown() {
        detector = nil
        super.tearDown()
    }
    
    func testNoAnomalyForNormalValues() {
        let snapshot = makeSnapshot(cpu: 30, memory: 50)
        let history = makeHistory(count: 20, cpuRange: 25...35, memRange: 45...55)
        
        let report = detector.analyze(current: snapshot, history: history)
        
        XCTAssertFalse(report.isAnomaly, "Normal values should not trigger anomaly")
    }
    
    func testCriticalCPUTriggersAnomaly() {
        let snapshot = makeSnapshot(cpu: 96, memory: 50)
        let history: [SystemSnapshot] = []
        
        let report = detector.analyze(current: snapshot, history: history)
        
        XCTAssertTrue(report.isAnomaly, "Critical CPU should trigger anomaly")
        XCTAssertEqual(report.severity, .critical)
        XCTAssertTrue(report.reason.contains("CPU"), "Reason should mention CPU")
    }
    
    func testCriticalMemoryTriggersAnomaly() {
        let snapshot = makeSnapshot(cpu: 30, memory: 92)
        let history: [SystemSnapshot] = []
        
        let report = detector.analyze(current: snapshot, history: history)
        
        XCTAssertTrue(report.isAnomaly, "Critical memory should trigger anomaly")
        XCTAssertEqual(report.severity, .critical)
        XCTAssertTrue(report.reason.contains("Memory"), "Reason should mention Memory")
    }
    
    func testHighCPUTriggersHighSeverity() {
        let snapshot = makeSnapshot(cpu: 87, memory: 50)
        let history: [SystemSnapshot] = []
        
        let report = detector.analyze(current: snapshot, history: history)
        
        XCTAssertTrue(report.isAnomaly)
        XCTAssertEqual(report.severity, .high)
    }
    
    func testMediumCPUTriggersMediumSeverity() {
        let snapshot = makeSnapshot(cpu: 78, memory: 50)
        let history: [SystemSnapshot] = []
        
        let report = detector.analyze(current: snapshot, history: history)
        
        XCTAssertTrue(report.isAnomaly)
        XCTAssertEqual(report.severity, .medium)
    }
    
    func testMADBasedDetection() {
        let history = makeHistory(count: 20, cpuRange: 10...50, memRange: 40...50)
        let snapshot = makeSnapshot(cpu: 74, memory: 50)
        
        let report = detector.analyze(current: snapshot, history: history)
        
        XCTAssertTrue(report.isAnomaly, "CPU significantly above baseline should trigger")
        XCTAssertTrue(report.reason.contains("baseline") || report.reason.contains("elevated"), "Reason should mention baseline or elevated")
    }
    
    func testCooldownPreventsRepeatedAlerts() {
        let snapshot = makeSnapshot(cpu: 96, memory: 50)
        
        let first = detector.analyze(current: snapshot, history: [])
        XCTAssertTrue(first.isAnomaly, "First alert should trigger")
        
        let second = detector.analyze(current: snapshot, history: [])
        XCTAssertFalse(second.isAnomaly, "Second alert within cooldown should be suppressed")
    }
    
    func testTopOffendersIncluded() {
        let processes = [
            AppProcess(pid: 1, name: "high_cpu", cpuUsage: 80, memoryBytes: 1000, memoryPercent: 1, startTime: nil),
            AppProcess(pid: 2, name: "medium_cpu", cpuUsage: 40, memoryBytes: 500, memoryPercent: 0.5, startTime: nil),
            AppProcess(pid: 3, name: "low_cpu", cpuUsage: 10, memoryBytes: 100, memoryPercent: 0.1, startTime: nil)
        ]
        let snapshot = makeSnapshot(cpu: 96, memory: 50, processes: processes)
        
        let report = detector.analyze(current: snapshot, history: [])
        
        XCTAssertFalse(report.topOffenders.isEmpty, "Should include top offenders")
        XCTAssertEqual(report.topOffenders.first?.name, "high_cpu", "Highest CPU process should be first")
    }
    
    func testSeverityComparable() {
        XCTAssertLessThan(Severity.low, Severity.medium)
        XCTAssertLessThan(Severity.medium, Severity.high)
        XCTAssertLessThan(Severity.high, Severity.critical)
    }
    
    private func makeSnapshot(
        cpu: Double,
        memory: Double,
        processes: [AppProcess] = []
    ) -> SystemSnapshot {
        let totalMemory: UInt64 = 16_000_000_000
        let usedMemory = UInt64(Double(totalMemory) * memory / 100.0)
        let freeMemory = totalMemory - usedMemory
        
        let memoryInfo = MemoryInfo(
            total: totalMemory,
            used: usedMemory,
            free: freeMemory,
            active: usedMemory / 2,
            inactive: usedMemory / 4,
            wired: usedMemory / 4,
            compressed: 0,
            swapUsed: 0
        )
        
        let loadAverages = LoadAverages(
            oneMinute: cpu / 100.0 * 4.0,
            fiveMinute: cpu / 100.0 * 3.5,
            fifteenMinute: cpu / 100.0 * 3.0
        )
        
        return SystemSnapshot(
            timestamp: Date(),
            systemCPU: cpu,
            memory: memoryInfo,
            loadAverages: loadAverages,
            processes: processes
        )
    }
    
    private func makeHistory(
        count: Int,
        cpuRange: ClosedRange<Double>,
        memRange: ClosedRange<Double>
    ) -> [SystemSnapshot] {
        (0..<count).map { i in
            let cpu = Double.random(in: cpuRange)
            let mem = Double.random(in: memRange)
            return makeSnapshot(cpu: cpu, memory: mem)
        }
    }
}
