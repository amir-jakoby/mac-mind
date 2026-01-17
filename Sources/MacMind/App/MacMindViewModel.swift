import Foundation
import SwiftUI

@MainActor
final class MacMindViewModel: ObservableObject {
    @Published var systemCPU: Double = 0.0
    @Published var systemMemory: Double = 0.0
    @Published var topProcesses: [AppProcess] = []
    @Published var currentAlert: AnomalyReport?
    @Published var analysisResult: AnalysisResult?
    @Published var isMonitoring: Bool = false
    @Published var isAnalyzing: Bool = false
    @Published var errorMessage: String?
    @Published var aiConnected: Bool = false
    @Published var lastInsight: String?
    @Published var lastInsightTime: Date?
    @Published var showingSettings: Bool = false
    @Published var systemState: SystemState = .normal
    
    @AppStorage("geminiAPIKey") private var storedAPIKey: String = ""
    
    private let monitor: ProcessMonitor
    private let detector: AnomalyDetector
    private var analyzer: GeminiClient
    private let executor: ActionExecutor
    private var monitorTask: Task<Void, Never>?
    private var connectionCheckTask: Task<Void, Never>?
    private var snapshotHistory: [SystemSnapshot] = []
    
    var apiKey: String {
        get { storedAPIKey }
        set {
            storedAPIKey = newValue
            analyzer = GeminiClient(apiKey: newValue)
            Task { await checkAIConnection() }
        }
    }
    
    var hasAPIKey: Bool {
        !storedAPIKey.isEmpty || ProcessInfo.processInfo.environment["GEMINI_API_KEY"] != nil
    }
    
    var statusText: String {
        let cpuStr = String(format: "%.0f", systemCPU)
        let memStr = String(format: "%.0f", systemMemory)
        
        if isAnalyzing {
            return "..."
        }
        if let alert = currentAlert, alert.isAnomaly {
            return "! \(cpuStr)/\(memStr)"
        }
        return "C:\(cpuStr) M:\(memStr)"
    }
    
    init(
        monitor: ProcessMonitor = ProcessMonitor(),
        detector: AnomalyDetector = AnomalyDetector(),
        executor: ActionExecutor = ActionExecutor()
    ) {
        self.monitor = monitor
        self.detector = detector
        self.executor = executor
        
        let savedKey = UserDefaults.standard.string(forKey: "geminiAPIKey") ?? ""
        self.analyzer = GeminiClient(apiKey: savedKey.isEmpty ? nil : savedKey)
    }
    
    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        
        monitorTask = Task {
            while !Task.isCancelled {
                await pollOnce()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        
        connectionCheckTask = Task {
            while !Task.isCancelled {
                await checkAIConnection()
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }
    
    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
        connectionCheckTask?.cancel()
        connectionCheckTask = nil
        isMonitoring = false
    }
    
    private func checkAIConnection() async {
        aiConnected = await analyzer.checkConnection()
    }
    
    func analyzeNow() async {
        guard !isAnalyzing else { return }
        guard aiConnected else {
            errorMessage = "Gemini API not configured. Set GEMINI_API_KEY environment variable."
            return
        }
        
        isAnalyzing = true
        defer { isAnalyzing = false }
        
        guard let snapshot = snapshotHistory.last else { return }
        
        let report = AnomalyReport(
            isAnomaly: true,
            severity: .medium,
            topOffenders: Array(snapshot.topProcessesByMemory.prefix(15)),
            systemCPU: snapshot.systemCPU,
            systemMemory: snapshot.systemMemoryPercent,
            reason: "Manual analysis requested",
            timestamp: Date(),
            memory: snapshot.memory,
            loadAverages: snapshot.loadAverages
        )
        
        do {
            let result = try await analyzer.analyze(anomaly: report, history: snapshotHistory)
            lastInsight = result.explanation
            lastInsightTime = Date()
            analysisResult = result
        } catch {
            errorMessage = "Analysis failed: \(error.localizedDescription)"
        }
    }
    
    private func pollOnce() async {
        do {
            let snapshot = try await monitor.getSnapshot()
            
            snapshotHistory.append(snapshot)
            if snapshotHistory.count > 100 {
                snapshotHistory.removeFirst()
            }
            
            systemCPU = snapshot.systemCPU
            systemMemory = snapshot.systemMemoryPercent
            topProcesses = Array(snapshot.topProcessesByMemory.prefix(5))
            
            let report = detector.analyze(current: snapshot, history: snapshotHistory)
            if report.isAnomaly && currentAlert == nil {
                currentAlert = report
                await analyzeAnomaly(report)
                sendAnomalyNotification(report)
            } else if !report.isAnomaly && currentAlert != nil {
                currentAlert = nil
                analysisResult = nil
            }
            
            systemState = SystemState.from(anomalyReport: currentAlert, isAnalyzing: isAnalyzing)
        } catch {
            errorMessage = "Monitor error: \(error.localizedDescription)"
        }
    }
    
    private func analyzeAnomaly(_ report: AnomalyReport) async {
        isAnalyzing = true
        defer { isAnalyzing = false }
        
        do {
            let result = try await analyzer.analyze(anomaly: report, history: snapshotHistory)
            analysisResult = result
            lastInsight = result.explanation
            lastInsightTime = Date()
            
            AuditTrailManager.shared.log(
                action: .analyzed,
                details: "Analyzed anomaly: \(report.reason). Recommendation: \(result.recommendation.rawValue)",
                outcome: .success
            )
        } catch GeminiClient.GeminiError.missingAPIKey {
            errorMessage = "Set GEMINI_API_KEY environment variable"
            analysisResult = AnalysisResult.fallback
            AuditTrailManager.shared.log(action: .failed, details: "Missing API key", outcome: .failed)
        } catch GeminiClient.GeminiError.rateLimited {
            errorMessage = "Rate limited - try again in a moment"
            analysisResult = AnalysisResult.fallback
            AuditTrailManager.shared.log(action: .failed, details: "Rate limited", outcome: .failed)
        } catch {
            errorMessage = "Analysis failed: \(error.localizedDescription)"
            analysisResult = AnalysisResult.fallback
            AuditTrailManager.shared.log(action: .failed, details: error.localizedDescription, outcome: .failed)
        }
    }
    
    func dismissAlert() {
        currentAlert = nil
        analysisResult = nil
        errorMessage = nil
    }
    
    func executeRecommendation() async {
        guard let result = analysisResult, let pid = result.targetPID else {
            dismissAlert()
            return
        }
        
        do {
            switch result.recommendation {
            case .kill:
                try await executor.killProcess(pid: pid)
            case .throttle:
                try await executor.throttleProcess(pid: pid)
            case .ignore, .askUser:
                break
            }
        } catch {
            errorMessage = "Action failed: \(error.localizedDescription)"
        }
        
        dismissAlert()
    }
    
    func killProcess(_ pid: pid_t) async {
        do {
            try await executor.killProcess(pid: pid)
            AuditTrailManager.shared.log(
                action: .executed,
                details: "Killed process with PID \(pid)",
                outcome: .success,
                triggeredBy: .user
            )
        } catch {
            errorMessage = "Kill failed: \(error.localizedDescription)"
            AuditTrailManager.shared.log(
                action: .failed,
                details: "Failed to kill PID \(pid): \(error.localizedDescription)",
                outcome: .failed,
                triggeredBy: .user
            )
        }
        dismissAlert()
    }
    
    private func sendAnomalyNotification(_ report: AnomalyReport) {
        guard let topProcess = report.topOffenders.first else { return }
        
        let tier = NotificationTier.from(report.severity)
        let processInfo = NotificationProcessInfo(pid: topProcess.pid, name: topProcess.name)
        
        NotificationManager.shared.notify(
            title: "MacMind: \(report.severity.displayName) Alert",
            body: report.reason,
            tier: tier,
            processInfo: processInfo
        )
    }
}
