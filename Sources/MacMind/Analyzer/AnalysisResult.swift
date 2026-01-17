import Foundation

enum RecommendedAction: String, Codable, Sendable {
    case kill
    case throttle
    case ignore
    case askUser
}

enum HealthStatus: String, Sendable {
    case critical
    case warning
    case healthy
    
    var color: String {
        switch self {
        case .critical: return "red"
        case .warning: return "orange"
        case .healthy: return "green"
        }
    }
}

struct ResourceAnalysis: Sendable {
    let status: HealthStatus
    let summary: String
    let concerns: [String]
}

struct ConsumerInfo: Sendable, Identifiable {
    let id = UUID()
    let name: String
    let memory: String
    let note: String?
}

struct AnomalyInfo: Sendable, Identifiable {
    let id = UUID()
    let severity: String
    let description: String
}

struct RecommendationInfo: Sendable, Identifiable {
    let id = UUID()
    let priority: Int
    let action: String
}

struct DetailedAnalysis: Sendable {
    let memoryAnalysis: ResourceAnalysis
    let cpuAnalysis: ResourceAnalysis
    let topConsumers: [ConsumerInfo]
    let anomalies: [AnomalyInfo]
    let recommendations: [RecommendationInfo]
    let overallStatus: HealthStatus
    let explanation: String
    let timestamp: Date
}

struct AnalysisResult: Sendable {
    let explanation: String
    let recommendation: RecommendedAction
    let targetProcessName: String?
    let targetPID: pid_t?
    let confidence: Double
    let detailedAnalysis: DetailedAnalysis?
    
    static let fallback = AnalysisResult(
        explanation: "Unable to analyze. Consider checking top processes manually.",
        recommendation: .askUser,
        targetProcessName: nil,
        targetPID: nil,
        confidence: 0.0,
        detailedAnalysis: nil
    )
}
