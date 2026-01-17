import Foundation

enum Severity: Int, Comparable, Sendable {
    case low = 1
    case medium = 2
    case high = 3
    case critical = 4
    
    static func < (lhs: Severity, rhs: Severity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
    
    var displayName: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        case .critical: return "Critical"
        }
    }
}

struct AnomalyReport: Sendable, Equatable {
    let isAnomaly: Bool
    let severity: Severity
    let topOffenders: [AppProcess]
    let systemCPU: Double
    let systemMemory: Double
    let reason: String
    let timestamp: Date
    let memory: MemoryInfo?
    let loadAverages: LoadAverages?
    
    init(isAnomaly: Bool, severity: Severity, topOffenders: [AppProcess], systemCPU: Double, systemMemory: Double, reason: String, timestamp: Date, memory: MemoryInfo? = nil, loadAverages: LoadAverages? = nil) {
        self.isAnomaly = isAnomaly
        self.severity = severity
        self.topOffenders = topOffenders
        self.systemCPU = systemCPU
        self.systemMemory = systemMemory
        self.reason = reason
        self.timestamp = timestamp
        self.memory = memory
        self.loadAverages = loadAverages
    }
    
    static let none = AnomalyReport(
        isAnomaly: false,
        severity: .low,
        topOffenders: [],
        systemCPU: 0,
        systemMemory: 0,
        reason: "",
        timestamp: Date()
    )
}
