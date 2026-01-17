import Foundation
import AppKit

enum SystemState: Equatable {
    case normal
    case monitoring(reason: String)
    case issue(count: Int, severity: Severity)
    case critical(message: String)
    case thinking(step: String)
    
    var iconName: String {
        switch self {
        case .normal:
            return "checkmark.circle.fill"
        case .monitoring:
            return "eye.circle.fill"
        case .issue(_, let severity):
            return severity == .critical ? "exclamationmark.triangle.fill" : "exclamationmark.circle.fill"
        case .critical:
            return "xmark.octagon.fill"
        case .thinking:
            return "brain"
        }
    }
    
    var iconColor: NSColor {
        switch self {
        case .normal:
            return .systemGreen
        case .monitoring:
            return .systemBlue
        case .issue(_, let severity):
            switch severity {
            case .low, .medium:
                return .systemYellow
            case .high:
                return .systemOrange
            case .critical:
                return .systemRed
            }
        case .critical:
            return .systemRed
        case .thinking:
            return .systemPurple
        }
    }
    
    var badge: String? {
        switch self {
        case .issue(let count, _) where count > 0:
            return "\(count)"
        case .critical:
            return "!"
        default:
            return nil
        }
    }
    
    var shouldPulse: Bool {
        switch self {
        case .monitoring, .thinking:
            return true
        default:
            return false
        }
    }
    
    var statusText: String {
        switch self {
        case .normal:
            return "System healthy"
        case .monitoring(let reason):
            return reason
        case .issue(let count, let severity):
            let severityText = severity.displayName
            return "\(count) \(severityText) issue\(count == 1 ? "" : "s")"
        case .critical(let message):
            return message
        case .thinking(let step):
            return step
        }
    }
    
    static func from(anomalyReport: AnomalyReport?, isAnalyzing: Bool) -> SystemState {
        if isAnalyzing {
            return .thinking(step: "Analyzing system...")
        }
        
        guard let report = anomalyReport, report.isAnomaly else {
            return .normal
        }
        
        switch report.severity {
        case .critical:
            return .critical(message: report.reason)
        case .high:
            return .issue(count: 1, severity: .high)
        case .medium:
            return .issue(count: 1, severity: .medium)
        case .low:
            return .monitoring(reason: report.reason)
        }
    }
}
