import Foundation

struct TrendData: Sendable {
    let cpuDelta: Double
    let memoryDelta: Double
    let cpuTrend: Trend
    let memoryTrend: Trend
    let duration: TimeInterval
    
    enum Trend: String, Sendable {
        case stable
        case rising
        case spiking
        case falling
    }
}

struct HeuristicResult: Sendable {
    let canHandleLocally: Bool
    let explanation: String?
    let recommendation: RecommendedAction
    let confidence: Double
    let knownProcessInfo: [(process: AppProcess, info: ProcessMetadata?)]
}

struct LocalHeuristics: Sendable {
    private let knowledge = ProcessKnowledge.shared
    
    func analyze(
        current: SystemSnapshot,
        history: [SystemSnapshot],
        report: AnomalyReport
    ) -> HeuristicResult {
        let trend = calculateTrend(current: current, history: history)
        let enrichedProcesses = enrichProcesses(report.topOffenders)
        
        if let spotlightResult = checkSpotlightIndexing(enrichedProcesses, trend: trend) {
            return spotlightResult
        }
        
        if let backupResult = checkBackupInProgress(enrichedProcesses, trend: trend) {
            return backupResult
        }
        
        if let buildResult = checkDeveloperBuild(enrichedProcesses, trend: trend) {
            return buildResult
        }
        
        if let thermalResult = checkThermalThrottling(enrichedProcesses, current: current) {
            return thermalResult
        }
        
        if let browserResult = checkBrowserMemoryHog(enrichedProcesses, current: current) {
            return browserResult
        }
        
        return HeuristicResult(
            canHandleLocally: false,
            explanation: nil,
            recommendation: .askUser,
            confidence: 0.0,
            knownProcessInfo: enrichedProcesses
        )
    }
    
    func calculateTrend(current: SystemSnapshot, history: [SystemSnapshot]) -> TrendData {
        guard history.count >= 3 else {
            return TrendData(cpuDelta: 0, memoryDelta: 0, cpuTrend: .stable, memoryTrend: .stable, duration: 0)
        }
        
        let recentHistory = history.suffix(10)
        guard let oldest = recentHistory.first else {
            return TrendData(cpuDelta: 0, memoryDelta: 0, cpuTrend: .stable, memoryTrend: .stable, duration: 0)
        }
        
        let duration = current.timestamp.timeIntervalSince(oldest.timestamp)
        let cpuDelta = current.systemCPU - oldest.systemCPU
        let memoryDelta = current.systemMemoryPercent - oldest.systemMemoryPercent
        
        let cpuTrend = classifyTrend(delta: cpuDelta, duration: duration)
        let memoryTrend = classifyTrend(delta: memoryDelta, duration: duration)
        
        return TrendData(
            cpuDelta: cpuDelta,
            memoryDelta: memoryDelta,
            cpuTrend: cpuTrend,
            memoryTrend: memoryTrend,
            duration: duration
        )
    }
    
    private func classifyTrend(delta: Double, duration: TimeInterval) -> TrendData.Trend {
        let ratePerMinute = duration > 0 ? (delta / duration) * 60 : 0
        
        if abs(delta) < 5 { return .stable }
        if delta < -10 { return .falling }
        if ratePerMinute > 20 { return .spiking }
        if delta > 10 { return .rising }
        return .stable
    }
    
    private func enrichProcesses(_ processes: [AppProcess]) -> [(process: AppProcess, info: ProcessMetadata?)] {
        return processes.map { ($0, knowledge.lookup($0.name)) }
    }
    
    private func checkSpotlightIndexing(
        _ processes: [(process: AppProcess, info: ProcessMetadata?)],
        trend: TrendData
    ) -> HeuristicResult? {
        let spotlightProcesses = ["mds", "mds_stores", "mdworker", "mdworker_shared"]
        let activeSpotlight = processes.filter { p in
            spotlightProcesses.contains(where: { p.process.name.contains($0) }) &&
            (p.process.cpuUsage > 30 || p.process.memoryBytes > 500_000_000)
        }
        
        guard !activeSpotlight.isEmpty else { return nil }
        
        let totalCPU = activeSpotlight.reduce(0.0) { $0 + $1.process.cpuUsage }
        
        var explanation = "Spotlight is indexing files"
        if let first = activeSpotlight.first?.process {
            if let runtime = first.runtime, runtime < 300 {
                explanation += " (started \(first.runtimeFormatted) ago)"
            }
        }
        explanation += ". This is temporary and will complete automatically. "
        
        if totalCPU > 100 {
            explanation += "High CPU is expected during indexing."
        }
        
        return HeuristicResult(
            canHandleLocally: true,
            explanation: explanation,
            recommendation: .ignore,
            confidence: 0.95,
            knownProcessInfo: processes
        )
    }
    
    private func checkBackupInProgress(
        _ processes: [(process: AppProcess, info: ProcessMetadata?)],
        trend: TrendData
    ) -> HeuristicResult? {
        let backupProcesses = ["backupd", "Time Machine", "tmutil"]
        let activeBackup = processes.filter { p in
            backupProcesses.contains(where: { p.process.name.contains($0) }) &&
            p.process.cpuUsage > 10
        }
        
        guard !activeBackup.isEmpty else { return nil }
        
        return HeuristicResult(
            canHandleLocally: true,
            explanation: "Time Machine backup is in progress. High disk and CPU activity is expected. Let it complete to ensure your data is backed up.",
            recommendation: .ignore,
            confidence: 0.9,
            knownProcessInfo: processes
        )
    }
    
    private func checkDeveloperBuild(
        _ processes: [(process: AppProcess, info: ProcessMetadata?)],
        trend: TrendData
    ) -> HeuristicResult? {
        let buildProcesses = ["swift-frontend", "clang", "SourceKitService", "xcodebuild"]
        let activeBuild = processes.filter { p in
            buildProcesses.contains(where: { p.process.name.contains($0) }) &&
            p.process.cpuUsage > 50
        }
        
        guard !activeBuild.isEmpty else { return nil }
        
        let xcodeActive = processes.contains { $0.process.name == "Xcode" }
        
        var explanation = "Code compilation in progress"
        if xcodeActive {
            explanation += " (Xcode build)"
        }
        explanation += ". High CPU usage is normal during compilation."
        
        return HeuristicResult(
            canHandleLocally: true,
            explanation: explanation,
            recommendation: .ignore,
            confidence: 0.9,
            knownProcessInfo: processes
        )
    }
    
    private func checkThermalThrottling(
        _ processes: [(process: AppProcess, info: ProcessMetadata?)],
        current: SystemSnapshot
    ) -> HeuristicResult? {
        let kernelTask = processes.first { $0.process.name == "kernel_task" }
        
        guard let kernel = kernelTask, kernel.process.cpuUsage > 50 else { return nil }
        
        return HeuristicResult(
            canHandleLocally: true,
            explanation: "kernel_task is using \(Int(kernel.process.cpuUsage))% CPU for thermal management. Your Mac is running hot. Consider: closing intensive apps, improving ventilation, or using a cooling pad. This is protective behavior, not a bug.",
            recommendation: .ignore,
            confidence: 0.95,
            knownProcessInfo: processes
        )
    }
    
    private func checkBrowserMemoryHog(
        _ processes: [(process: AppProcess, info: ProcessMetadata?)],
        current: SystemSnapshot
    ) -> HeuristicResult? {
        let browserNames = ["Safari", "Google Chrome", "Firefox", "Arc", "com.apple.WebKit"]
        let browserProcesses = processes.filter { p in
            browserNames.contains(where: { p.process.name.contains($0) })
        }
        
        let totalBrowserMemory = browserProcesses.reduce(UInt64(0)) { $0 + $1.process.memoryBytes }
        let browserMemoryGB = Double(totalBrowserMemory) / 1_073_741_824
        
        guard browserMemoryGB > 4.0 else { return nil }
        
        let browserCount = browserProcesses.filter { p in
            ["Safari", "Google Chrome", "Firefox", "Arc"].contains(where: { p.process.name == $0 })
        }.count
        
        let tabProcesses = browserProcesses.filter { p in
            p.process.name.contains("Helper") || p.process.name.contains("WebContent")
        }.count
        
        var explanation = String(format: "Browsers are using %.1f GB of memory", browserMemoryGB)
        if tabProcesses > 0 {
            explanation += " across ~\(tabProcesses) tabs/extensions"
        }
        explanation += ". Consider closing unused tabs"
        if browserCount > 1 {
            explanation += " or consolidating to one browser"
        }
        explanation += "."
        
        return HeuristicResult(
            canHandleLocally: true,
            explanation: explanation,
            recommendation: .askUser,
            confidence: 0.85,
            knownProcessInfo: processes
        )
    }
    
    func formatTrendForPrompt(trend: TrendData) -> String {
        var parts: [String] = []
        
        if trend.cpuTrend != .stable {
            let direction = trend.cpuDelta > 0 ? "+" : ""
            parts.append("CPU \(trend.cpuTrend.rawValue) (\(direction)\(Int(trend.cpuDelta))% over \(Int(trend.duration))s)")
        }
        
        if trend.memoryTrend != .stable {
            let direction = trend.memoryDelta > 0 ? "+" : ""
            parts.append("Memory \(trend.memoryTrend.rawValue) (\(direction)\(Int(trend.memoryDelta))% over \(Int(trend.duration))s)")
        }
        
        return parts.isEmpty ? "Stable" : parts.joined(separator: ", ")
    }
    
    func formatProcessWithContext(_ process: AppProcess, info: ProcessMetadata?) -> String {
        var line = "\(process.name) (PID: \(process.pid))"
        line += " - CPU: \(String(format: "%.1f", process.cpuUsage))%"
        line += ", Memory: \(formatBytes(process.memoryBytes))"
        line += ", Running: \(process.runtimeFormatted)"
        
        if let info = info {
            line += "\n   → \(info.description)"
            if let reason = info.highUsageReason, process.cpuUsage > 30 || process.memoryBytes > 1_000_000_000 {
                line += " [Likely: \(reason)]"
            }
            line += " [Action: \(info.safeAction.rawValue)]"
        }
        
        return line
    }
    
    private func formatBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 1.0 { return String(format: "%.1f GB", gb) }
        let mb = Double(bytes) / 1_048_576
        return String(format: "%.0f MB", mb)
    }
}
