import Foundation
import UserNotifications
import SwiftUI

@MainActor
final class NotificationManager: NSObject, ObservableObject {
    static let shared = NotificationManager()
    
    @Published private(set) var isAuthorized = false
    
    private let center = UNUserNotificationCenter.current()
    private var pendingNotifications: [PendingNotification] = []
    private var batchTimer: Timer?
    private let batchDelay: TimeInterval = 5.0
    
    @AppStorage("quietHoursEnabled") private var quietHoursEnabled = false
    @AppStorage("quietHoursStart") private var quietHoursStart = 22
    @AppStorage("quietHoursEnd") private var quietHoursEnd = 8
    
    private override init() {
        super.init()
        center.delegate = self
    }
    
    func requestAuthorization() async {
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            isAuthorized = granted
            if granted {
                await registerCategories()
            }
        } catch {
            isAuthorized = false
        }
    }
    
    private func registerCategories() async {
        let viewAction = UNNotificationAction(
            identifier: "VIEW_ACTION",
            title: "View Details",
            options: [.foreground]
        )
        
        let dismissAction = UNNotificationAction(
            identifier: "DISMISS_ACTION",
            title: "Dismiss",
            options: [.destructive]
        )
        
        let killAction = UNNotificationAction(
            identifier: "KILL_ACTION",
            title: "Kill Process",
            options: [.destructive, .authenticationRequired]
        )
        
        let throttleAction = UNNotificationAction(
            identifier: "THROTTLE_ACTION",
            title: "Throttle",
            options: []
        )
        
        let issueCategory = UNNotificationCategory(
            identifier: "ISSUE_CATEGORY",
            actions: [viewAction, throttleAction, killAction, dismissAction],
            intentIdentifiers: [],
            options: []
        )
        
        let infoCategory = UNNotificationCategory(
            identifier: "INFO_CATEGORY",
            actions: [viewAction, dismissAction],
            intentIdentifiers: [],
            options: []
        )
        
        center.setNotificationCategories([issueCategory, infoCategory])
    }
    
    func notify(
        title: String,
        body: String,
        tier: NotificationTier,
        processInfo: NotificationProcessInfo? = nil
    ) {
        guard isAuthorized else { return }
        guard !isQuietHours() || tier == .critical else { return }
        
        let notification = PendingNotification(
            title: title,
            body: body,
            tier: tier,
            processInfo: processInfo,
            timestamp: Date()
        )
        
        switch tier {
        case .critical:
            sendImmediately(notification)
        case .high, .medium:
            queueForBatching(notification)
        case .low:
            queueForBatching(notification)
        }
    }
    
    private func sendImmediately(_ notification: PendingNotification) {
        let content = buildContent(for: notification)
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        
        center.add(request)
    }
    
    private func queueForBatching(_ notification: PendingNotification) {
        pendingNotifications.append(notification)
        
        if batchTimer == nil {
            batchTimer = Timer.scheduledTimer(withTimeInterval: batchDelay, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    self?.flushBatchedNotifications()
                }
            }
        }
    }
    
    private func flushBatchedNotifications() {
        batchTimer?.invalidate()
        batchTimer = nil
        
        guard !pendingNotifications.isEmpty else { return }
        
        let grouped = Dictionary(grouping: pendingNotifications) { $0.tier }
        
        for (tier, notifications) in grouped {
            if notifications.count == 1 {
                sendImmediately(notifications[0])
            } else {
                let summary = buildSummaryNotification(tier: tier, count: notifications.count)
                sendImmediately(summary)
            }
        }
        
        pendingNotifications.removeAll()
    }
    
    private func buildContent(for notification: PendingNotification) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = notification.tier.sound
        content.categoryIdentifier = notification.tier.categoryIdentifier
        
        if let processInfo = notification.processInfo {
            content.userInfo = [
                "pid": processInfo.pid,
                "name": processInfo.name
            ]
        }
        
        return content
    }
    
    private func buildSummaryNotification(tier: NotificationTier, count: Int) -> PendingNotification {
        PendingNotification(
            title: "MacMind: \(count) \(tier.displayName) alerts",
            body: "Tap to view details",
            tier: tier,
            processInfo: nil,
            timestamp: Date()
        )
    }
    
    private func isQuietHours() -> Bool {
        guard quietHoursEnabled else { return false }
        
        let hour = Calendar.current.component(.hour, from: Date())
        
        if quietHoursStart < quietHoursEnd {
            return hour >= quietHoursStart && hour < quietHoursEnd
        } else {
            return hour >= quietHoursStart || hour < quietHoursEnd
        }
    }
    
    func clearAll() {
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
    }
}

extension NotificationManager: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
    
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let userInfo = response.notification.request.content.userInfo
        let actionId = response.actionIdentifier
        let pid = userInfo["pid"] as? Int32
        
        await MainActor.run {
            switch actionId {
            case "VIEW_ACTION":
                NotificationCenter.default.post(name: .showPopover, object: nil)
            case "KILL_ACTION":
                if let pid = pid {
                    NotificationCenter.default.post(name: .killProcess, object: nil, userInfo: ["pid": pid])
                }
            case "THROTTLE_ACTION":
                if let pid = pid {
                    NotificationCenter.default.post(name: .throttleProcess, object: nil, userInfo: ["pid": pid])
                }
            default:
                break
            }
        }
    }
}

extension Notification.Name {
    static let showPopover = Notification.Name("showPopover")
    static let killProcess = Notification.Name("killProcess")
    static let throttleProcess = Notification.Name("throttleProcess")
}

enum NotificationTier: Int, Comparable {
    case low = 1
    case medium = 2
    case high = 3
    case critical = 4
    
    static func < (lhs: NotificationTier, rhs: NotificationTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
    
    var sound: UNNotificationSound {
        switch self {
        case .critical:
            return .defaultCritical
        case .high, .medium:
            return .default
        case .low:
            return .default
        }
    }
    
    var categoryIdentifier: String {
        switch self {
        case .critical, .high:
            return "ISSUE_CATEGORY"
        case .medium, .low:
            return "INFO_CATEGORY"
        }
    }
    
    var displayName: String {
        switch self {
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        case .critical: return "Critical"
        }
    }
    
    static func from(_ severity: Severity) -> NotificationTier {
        switch severity {
        case .low: return .low
        case .medium: return .medium
        case .high: return .high
        case .critical: return .critical
        }
    }
}

struct PendingNotification {
    let title: String
    let body: String
    let tier: NotificationTier
    let processInfo: NotificationProcessInfo?
    let timestamp: Date
}

struct NotificationProcessInfo {
    let pid: Int32
    let name: String
}
