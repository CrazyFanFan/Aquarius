import AppKit
import SwiftUI

/// Observe only the hosting window; SwiftUI continues to own its delegate and lifetime.
struct WindowLifecycleObserver: NSViewRepresentable {
    let frameAutosaveName: String
    let onClose: () -> Void

    func makeNSView(context: Context) -> ToolWindowTrackingView { ToolWindowTrackingView() }

    func updateNSView(_ view: ToolWindowTrackingView, context: Context) {
        view.frameAutosaveName = frameAutosaveName
        view.onClose = onClose
        view.connect()
    }

    static func dismantleNSView(_ view: ToolWindowTrackingView, coordinator: ()) { view.disconnect() }
}

final class ToolWindowTrackingView: NSView {
    var frameAutosaveName = ""
    var onClose: () -> Void = {}
    private weak var observedWindow: NSWindow?
    private var closeObserver: NSObjectProtocol?
    private var keyMonitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        connect()
    }

    func connect() {
        guard let window else { disconnect(); return }
        guard observedWindow !== window, !frameAutosaveName.isEmpty else { return }
        disconnect()
        observedWindow = window
        window.setFrameAutosaveName(frameAutosaveName)
        window.setFrameUsingName(frameAutosaveName)
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.onClose() }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated {
                guard let window = self?.observedWindow, event.window === window else { return false }
                let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
                let isEscape = event.keyCode == 53 && modifiers.isEmpty
                let isCloseShortcut = modifiers == .command && event.charactersIgnoringModifiers?.lowercased() == "w"
                guard isEscape || isCloseShortcut else { return false }
                if isEscape, let editor = window.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
                if isEscape, let editor = window.firstResponder as? NSTextView,
                   editor.delegate is NSSearchField, !editor.string.isEmpty { return false }
                window.performClose(nil)
                return true
            }
            return handled ? nil : event
        }
    }

    func disconnect() {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        closeObserver = nil
        keyMonitor = nil
        observedWindow = nil
    }
}
