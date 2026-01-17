import AppKit
import SwiftUI

final class FloatingPanel: NSPanel {
    private let panelWidth: CGFloat = 320
    private let collapsedHeight: CGFloat = 60
    private let expandedHeight: CGFloat = 480
    
    @AppStorage("panelPositionX") private var savedX: Double = 0
    @AppStorage("panelPositionY") private var savedY: Double = 0
    @AppStorage("isPanelExpanded") private var isExpanded: Bool = true
    
    private var contentHostingView: NSHostingView<AnyView>?
    
    init<Content: View>(contentView: Content) {
        let frame = NSRect(x: 0, y: 0, width: panelWidth, height: expandedHeight)
        
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel, .hudWindow],
            backing: .buffered,
            defer: false
        )
        
        configurePanel()
        setupContent(contentView)
        restorePosition()
    }
    
    private func configurePanel() {
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        backgroundColor = .clear
        hasShadow = true
        
        isOpaque = false
        alphaValue = 1.0
    }
    
    private func setupContent<Content: View>(_ content: Content) {
        let visualEffect = NSVisualEffectView(frame: contentRect(forFrameRect: frame))
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 12
        visualEffect.layer?.masksToBounds = true
        
        let hostingView = NSHostingView(rootView: AnyView(content))
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(hostingView)
        
        NSLayoutConstraint.activate([
            hostingView.topAnchor.constraint(equalTo: visualEffect.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor),
            hostingView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor)
        ])
        
        contentView = visualEffect
        contentHostingView = hostingView
    }
    
    func updateContent<Content: View>(_ content: Content) {
        contentHostingView?.rootView = AnyView(content)
    }
    
    func toggleExpanded() {
        isExpanded.toggle()
        
        let targetHeight = isExpanded ? expandedHeight : collapsedHeight
        let currentFrame = frame
        let newFrame = NSRect(
            x: currentFrame.origin.x,
            y: currentFrame.origin.y + (currentFrame.height - targetHeight),
            width: panelWidth,
            height: targetHeight
        )
        
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.animator().setFrame(newFrame, display: true)
        }
    }
    
    func showBelowStatusItem(_ statusItem: NSStatusItem) {
        guard let button = statusItem.button,
              let buttonWindow = button.window else { return }
        
        let buttonRect = button.convert(button.bounds, to: nil)
        let screenRect = buttonWindow.convertToScreen(buttonRect)
        
        let height = isExpanded ? expandedHeight : collapsedHeight
        let x = screenRect.midX - panelWidth / 2
        let y = screenRect.minY - height - 4
        
        setFrameOrigin(NSPoint(x: x, y: y))
        orderFrontRegardless()
        
        savePosition()
    }
    
    func toggle(below statusItem: NSStatusItem) {
        if isVisible {
            orderOut(nil)
        } else {
            showBelowStatusItem(statusItem)
        }
    }
    
    private func savePosition() {
        savedX = frame.origin.x
        savedY = frame.origin.y
    }
    
    private func restorePosition() {
        if savedX != 0 || savedY != 0 {
            setFrameOrigin(NSPoint(x: savedX, y: savedY))
        }
    }
    
    override func resignKey() {
        super.resignKey()
        savePosition()
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

extension FloatingPanel {
    func animateIn() {
        alphaValue = 0
        orderFrontRegardless()
        
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.animator().alphaValue = 1
        }
    }
    
    func animateOut(completion: (() -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.animator().alphaValue = 0
        } completionHandler: {
            self.orderOut(nil)
            self.alphaValue = 1
            completion?()
        }
    }
}
