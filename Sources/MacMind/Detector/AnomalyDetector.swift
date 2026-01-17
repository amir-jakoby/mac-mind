import Foundation

protocol AnomalyDetecting: Sendable {
    func analyze(current: SystemSnapshot, history: [SystemSnapshot]) -> AnomalyReport
}

final class AnomalyDetector: AnomalyDetecting, @unchecked Sendable {
    
    struct Thresholds {
        var cpuCritical: Double = 95.0
        var cpuHigh: Double = 85.0
        var cpuMedium: Double = 75.0
        var memoryCritical: Double = 90.0
        var memoryHigh: Double = 80.0
        var madMultiplier: Double = 3.0
        var minHistoryForMAD: Int = 10
    }
    
    private let thresholds: Thresholds
    private var lastAlertTime: Date?
    private let cooldownInterval: TimeInterval = 60.0
    
    init(thresholds: Thresholds = Thresholds()) {
        self.thresholds = thresholds
    }
    
    func analyze(current: SystemSnapshot, history: [SystemSnapshot]) -> AnomalyReport {
        if let lastAlert = lastAlertTime, Date().timeIntervalSince(lastAlert) < cooldownInterval {
            return AnomalyReport.none
        }
        
        let staticResult = checkStaticThresholds(current: current)
        if staticResult.isAnomaly && staticResult.severity >= .high {
            lastAlertTime = Date()
            return staticResult
        }
        
        if history.count >= thresholds.minHistoryForMAD {
            let dynamicResult = checkDynamicThresholds(current: current, history: history)
            if dynamicResult.isAnomaly {
                lastAlertTime = Date()
                return dynamicResult
            }
        }
        
        if staticResult.isAnomaly {
            lastAlertTime = Date()
            return staticResult
        }
        
        return AnomalyReport.none
    }
    
    private func checkStaticThresholds(current: SystemSnapshot) -> AnomalyReport {
        let cpu = current.systemCPU
        let mem = current.systemMemoryPercent
        let topOffenders = Array(current.topProcessesByCPU.prefix(3))
        
        if cpu >= thresholds.cpuCritical || mem >= thresholds.memoryCritical {
            return AnomalyReport(
                isAnomaly: true,
                severity: .critical,
                topOffenders: topOffenders,
                systemCPU: cpu,
                systemMemory: mem,
                reason: cpu >= thresholds.cpuCritical ? "CPU usage critical at \(Int(cpu))%" : "Memory usage critical at \(Int(mem))%",
                timestamp: current.timestamp
            )
        }
        
        if cpu >= thresholds.cpuHigh || mem >= thresholds.memoryHigh {
            return AnomalyReport(
                isAnomaly: true,
                severity: .high,
                topOffenders: topOffenders,
                systemCPU: cpu,
                systemMemory: mem,
                reason: cpu >= thresholds.cpuHigh ? "CPU usage high at \(Int(cpu))%" : "Memory usage high at \(Int(mem))%",
                timestamp: current.timestamp
            )
        }
        
        if cpu >= thresholds.cpuMedium {
            return AnomalyReport(
                isAnomaly: true,
                severity: .medium,
                topOffenders: topOffenders,
                systemCPU: cpu,
                systemMemory: mem,
                reason: "CPU usage elevated at \(Int(cpu))%",
                timestamp: current.timestamp
            )
        }
        
        return AnomalyReport.none
    }
    
    private func checkDynamicThresholds(current: SystemSnapshot, history: [SystemSnapshot]) -> AnomalyReport {
        let cpuValues = history.map { $0.systemCPU }
        let memValues = history.map { $0.systemMemoryPercent }
        
        let cpuMedian = median(cpuValues)
        let cpuMAD = medianAbsoluteDeviation(cpuValues)
        let memMedian = median(memValues)
        let memMAD = medianAbsoluteDeviation(memValues)
        
        let cpuThreshold = cpuMedian + (thresholds.madMultiplier * cpuMAD)
        let memThreshold = memMedian + (thresholds.madMultiplier * memMAD)
        
        let cpuAnomaly = current.systemCPU > cpuThreshold && cpuMAD > 5.0
        let memAnomaly = current.systemMemoryPercent > memThreshold && memMAD > 5.0
        
        if cpuAnomaly || memAnomaly {
            let topOffenders = Array(current.topProcessesByCPU.prefix(3))
            let reason: String
            if cpuAnomaly && memAnomaly {
                reason = "CPU and Memory above normal baseline"
            } else if cpuAnomaly {
                reason = "CPU \(Int(current.systemCPU))% exceeds baseline of \(Int(cpuMedian))%"
            } else {
                reason = "Memory \(Int(current.systemMemoryPercent))% exceeds baseline of \(Int(memMedian))%"
            }
            
            return AnomalyReport(
                isAnomaly: true,
                severity: .medium,
                topOffenders: topOffenders,
                systemCPU: current.systemCPU,
                systemMemory: current.systemMemoryPercent,
                reason: reason,
                timestamp: current.timestamp
            )
        }
        
        return AnomalyReport.none
    }
    
    private func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[mid - 1] + sorted[mid]) / 2.0
        }
        return sorted[mid]
    }
    
    private func medianAbsoluteDeviation(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let med = median(values)
        let deviations = values.map { abs($0 - med) }
        return median(deviations)
    }
}
