import Foundation
import SwiftUI

enum AutonomyLevel: Int, CaseIterable, Codable {
    case manual = 0
    case suggest = 1
    case confirmFirst = 2
    case actAutonomously = 3
    
    var title: String {
        switch self {
        case .manual: return "Manual"
        case .suggest: return "Suggest"
        case .confirmFirst: return "Confirm First"
        case .actAutonomously: return "Auto-Act"
        }
    }
    
    var description: String {
        switch self {
        case .manual: return "Never take action automatically"
        case .suggest: return "Show suggestions, never act"
        case .confirmFirst: return "Ask before taking any action"
        case .actAutonomously: return "Take safe actions automatically"
        }
    }
    
    var icon: String {
        switch self {
        case .manual: return "hand.raised"
        case .suggest: return "lightbulb"
        case .confirmFirst: return "questionmark.circle"
        case .actAutonomously: return "bolt.circle"
        }
    }
}

struct AuditEntry: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let action: AuditAction
    let details: String
    let outcome: AuditOutcome
    let triggeredBy: TriggerSource
    
    enum AuditAction: String, Codable {
        case analyzed = "Analysis"
        case suggested = "Suggestion"
        case executed = "Execution"
        case dismissed = "Dismissed"
        case failed = "Failed"
    }
    
    enum AuditOutcome: String, Codable {
        case success = "Success"
        case failed = "Failed"
        case pending = "Pending"
        case cancelled = "Cancelled"
    }
    
    enum TriggerSource: String, Codable {
        case automatic = "Automatic"
        case user = "User"
        case notification = "Notification"
    }
    
    init(action: AuditAction, details: String, outcome: AuditOutcome = .success, triggeredBy: TriggerSource = .automatic) {
        self.id = UUID()
        self.timestamp = Date()
        self.action = action
        self.details = details
        self.outcome = outcome
        self.triggeredBy = triggeredBy
    }
}

struct ReasoningStep: Identifiable {
    let id = UUID()
    let step: Int
    let title: String
    let description: String
    let confidence: Double
    let data: [String: String]
    
    var confidenceLevel: ConfidenceLevel {
        if confidence >= 0.8 { return .high }
        if confidence >= 0.5 { return .medium }
        return .low
    }
}

enum ConfidenceLevel {
    case high
    case medium
    case low
    
    var color: Color {
        switch self {
        case .high: return .green
        case .medium: return .orange
        case .low: return .red
        }
    }
    
    var label: String {
        switch self {
        case .high: return "High"
        case .medium: return "Medium"
        case .low: return "Low"
        }
    }
}

@MainActor
final class AuditTrailManager: ObservableObject {
    static let shared = AuditTrailManager()
    
    @Published private(set) var entries: [AuditEntry] = []
    @AppStorage("autonomyLevel") var autonomyLevel: AutonomyLevel = .suggest
    
    private let maxEntries = 100
    
    private init() {
        loadEntries()
    }
    
    func log(action: AuditEntry.AuditAction, details: String, outcome: AuditEntry.AuditOutcome = .success, triggeredBy: AuditEntry.TriggerSource = .automatic) {
        let entry = AuditEntry(action: action, details: details, outcome: outcome, triggeredBy: triggeredBy)
        entries.insert(entry, at: 0)
        
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        
        saveEntries()
    }
    
    func clearAll() {
        entries.removeAll()
        saveEntries()
    }
    
    private func loadEntries() {
        guard let data = UserDefaults.standard.data(forKey: "auditTrail"),
              let decoded = try? JSONDecoder().decode([AuditEntry].self, from: data) else {
            return
        }
        entries = decoded
    }
    
    private func saveEntries() {
        guard let encoded = try? JSONEncoder().encode(entries) else { return }
        UserDefaults.standard.set(encoded, forKey: "auditTrail")
    }
    
    func shouldAutoExecute(for actionType: String) -> Bool {
        switch autonomyLevel {
        case .manual, .suggest:
            return false
        case .confirmFirst:
            return false
        case .actAutonomously:
            let safeActions = ["throttle", "analyze"]
            return safeActions.contains(actionType.lowercased())
        }
    }
}

extension AutonomyLevel: RawRepresentable {
    typealias RawValue = Int
}
