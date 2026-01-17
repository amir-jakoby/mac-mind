import Foundation

struct AppProcess: Identifiable, Sendable, Equatable {
    let pid: pid_t
    let name: String
    let cpuUsage: Double
    let memoryBytes: UInt64
    let memoryPercent: Double
    let startTime: Date?
    
    var id: pid_t { pid }
    
    var runtime: TimeInterval? {
        guard let start = startTime else { return nil }
        return Date().timeIntervalSince(start)
    }
    
    var runtimeFormatted: String {
        guard let runtime = runtime else { return "unknown" }
        if runtime < 60 { return "\(Int(runtime))s" }
        if runtime < 3600 { return "\(Int(runtime / 60))m" }
        if runtime < 86400 { return "\(Int(runtime / 3600))h" }
        return "\(Int(runtime / 86400))d"
    }
}

struct MemoryInfo: Sendable, Equatable {
    let total: UInt64
    let used: UInt64
    let free: UInt64
    let active: UInt64
    let inactive: UInt64
    let wired: UInt64
    let compressed: UInt64
    let swapUsed: UInt64
    
    var usedPercent: Double {
        total > 0 ? Double(used) / Double(total) * 100.0 : 0
    }
}

struct LoadAverages: Sendable, Equatable {
    let oneMinute: Double
    let fiveMinute: Double
    let fifteenMinute: Double
}

struct SystemSnapshot: Sendable, Equatable {
    let timestamp: Date
    let systemCPU: Double
    let memory: MemoryInfo
    let loadAverages: LoadAverages
    let processes: [AppProcess]
    
    var systemMemoryUsed: UInt64 { memory.used }
    var systemMemoryTotal: UInt64 { memory.total }
    var systemMemoryPercent: Double { memory.usedPercent }
    
    var topProcessesByCPU: [AppProcess] {
        processes.sorted { $0.cpuUsage > $1.cpuUsage }
    }
    
    var topProcessesByMemory: [AppProcess] {
        processes.sorted { $0.memoryBytes > $1.memoryBytes }
    }
}
