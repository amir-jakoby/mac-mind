import SwiftUI
import AppKit
import Combine

@main
struct MacMindApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
class AppDelegate: NSObject, NSApplicationDelegate {
    let viewModel = MacMindViewModel()
    private var statusItem: NSStatusItem!
    private var floatingPanel: FloatingPanel?
    private var stateObserver: NSKeyValueObservation?
    private var pulseTimer: Timer?
    private var pulsePhase: CGFloat = 0
    private var currentState: SystemState = .normal
    private var eventMonitor: Any?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        observeSystemState()
        setupNotifications()
        viewModel.startMonitoring()
    }
    
    private func setupNotifications() {
        Task {
            await NotificationManager.shared.requestAuthorization()
        }
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleShowPopover),
            name: .showPopover,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKillProcess),
            name: .killProcess,
            object: nil
        )
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleThrottleProcess),
            name: .throttleProcess,
            object: nil
        )
    }
    
    @objc private func handleShowPopover() {
        showPanel()
    }
    
    @objc private func handleKillProcess(_ notification: Notification) {
        guard let pid = notification.userInfo?["pid"] as? Int32 else { return }
        Task {
            await viewModel.killProcess(pid_t(pid))
        }
    }
    
    @objc private func handleThrottleProcess(_ notification: Notification) {
        guard let pid = notification.userInfo?["pid"] as? Int32 else { return }
        Task {
            do {
                try await ActionExecutor().throttleProcess(pid: pid_t(pid))
            } catch {}
        }
    }
    
    private func observeSystemState() {
        viewModel.$systemState
            .receive(on: RunLoop.main)
            .sink { [weak self] (state: SystemState) in
                self?.updateIcon(for: state)
            }
            .store(in: &cancellables)
    }
    
    private var cancellables = Set<AnyCancellable>()
    
    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.isVisible = true
        
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "brain", accessibilityDescription: "MacMind")
            button.image?.isTemplate = true
            button.action = #selector(togglePanel)
            button.target = self
        }
        
        floatingPanel = FloatingPanel(contentView: ContentView(viewModel: viewModel))
        setupClickOutsideMonitor()
    }
    
    private func setupClickOutsideMonitor() {
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let panel = self?.floatingPanel, panel.isVisible else { return }
            
            if let clickWindow = NSApp.window(withWindowNumber: event.windowNumber),
               clickWindow != panel {
                self?.hidePanel()
            }
        }
    }
    
    @objc func togglePanel() {
        if floatingPanel?.isVisible == true {
            hidePanel()
        } else {
            showPanel()
        }
    }
    
    private func showPanel() {
        guard let panel = floatingPanel else { return }
        panel.showBelowStatusItem(statusItem)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    private func hidePanel() {
        floatingPanel?.animateOut()
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
    
    private func updateIcon(for state: SystemState) {
        currentState = state
        
        if state.shouldPulse {
            startPulseAnimation()
        } else {
            stopPulseAnimation()
        }
        
        renderIcon(alpha: 1.0)
    }
    
    private func renderIcon(alpha: CGFloat) {
        guard let button = statusItem?.button else { return }
        
        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
        guard let baseImage = NSImage(systemSymbolName: currentState.iconName, accessibilityDescription: currentState.statusText)?
            .withSymbolConfiguration(config) else { return }
        
        let color = currentState.iconColor.withAlphaComponent(alpha)
        var tintedImage = tintImage(baseImage, with: color)
        
        if let badge = currentState.badge {
            tintedImage = addBadge(badge, to: tintedImage)
        }
        
        button.image = tintedImage
        button.image?.isTemplate = false
    }
    
    private func startPulseAnimation() {
        guard pulseTimer == nil else { return }
        
        pulsePhase = 0
        pulseTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.animatePulse()
            }
        }
    }
    
    private func stopPulseAnimation() {
        pulseTimer?.invalidate()
        pulseTimer = nil
        pulsePhase = 0
    }
    
    private func animatePulse() {
        pulsePhase += 0.1
        let alpha = 0.5 + 0.5 * sin(pulsePhase)
        renderIcon(alpha: alpha)
    }
    
    private func tintImage(_ image: NSImage, with color: NSColor) -> NSImage {
        let tinted = NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        return tinted
    }
    
    private func addBadge(_ text: String, to image: NSImage) -> NSImage {
        let badgeSize: CGFloat = 10
        let canvasSize = NSSize(width: image.size.width + badgeSize / 2, height: image.size.height + badgeSize / 2)
        
        let result = NSImage(size: canvasSize, flipped: false) { rect in
            let imageRect = NSRect(x: 0, y: 0, width: image.size.width, height: image.size.height)
            image.draw(in: imageRect)
            
            let badgeRect = NSRect(
                x: rect.width - badgeSize,
                y: rect.height - badgeSize,
                width: badgeSize,
                height: badgeSize
            )
            
            let badgePath = NSBezierPath(ovalIn: badgeRect)
            NSColor.systemRed.setFill()
            badgePath.fill()
            
            let font = NSFont.systemFont(ofSize: 7, weight: .bold)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.white
            ]
            let textSize = text.size(withAttributes: attributes)
            let textRect = NSRect(
                x: badgeRect.midX - textSize.width / 2,
                y: badgeRect.midY - textSize.height / 2 + 0.5,
                width: textSize.width,
                height: textSize.height
            )
            text.draw(in: textRect, withAttributes: attributes)
            
            return true
        }
        return result
    }
}
