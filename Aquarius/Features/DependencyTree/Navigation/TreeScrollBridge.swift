import AppKit
import QuartzCore
import SwiftUI

/// One observer per list captures offsets without invalidating SwiftUI while scrolling.
struct TreeScrollBridge: NSViewRepresentable {
    static let animationDuration: TimeInterval = 0.22
    let navigation: TreeNavigation
    let useTable: Bool
    let request: TreeScrollRequest?

    func makeNSView(context: Context) -> TreeScrollTrackingView {
        TreeScrollTrackingView()
    }

    func updateNSView(_ view: TreeScrollTrackingView, context: Context) {
        view.navigation = navigation
        view.useTable = useTable
        view.request = request
        view.needsLayout = true
        // Native scroll views may be installed after the representable's update.
        DispatchQueue.main.async { [weak view] in view?.connectAndApply() }
    }

    static func dismantleNSView(_ view: TreeScrollTrackingView, coordinator: ()) {
        view.disconnect()
    }
}

final class TreeScrollTrackingView: NSView {
    weak var navigation: TreeNavigation?
    var useTable = false
    var request: TreeScrollRequest?
    private weak var scrollView: NSScrollView?
    private var boundsObserver: NSObjectProtocol?
    private var previousPostsBoundsNotifications = false
    private var appliedSequence: Int?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            disconnect()
        } else {
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        connectAndApply()
    }

    func connectAndApply() {
        guard window != nil else {
            return
        }
        if scrollView == nil, let found = enclosingScrollView ?? matchingScrollView() {
            scrollView = found
            let clip = found.contentView
            previousPostsBoundsNotifications = clip.postsBoundsChangedNotifications
            clip.postsBoundsChangedNotifications = true
            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.recordViewport() }
            }
            recordViewport()
        }
        guard let scrollView, let request, appliedSequence != request.sequence else {
            return
        }

        var destination = scrollView.contentView.bounds.origin
        switch request.destination {
        case let .restore(origin):
            destination = origin
        case let .reveal(_, index):
            guard useTable else {
                return
            } // ScrollViewReader handles the grid's exact row bounds.
            guard let table = Self.tableView(in: scrollView.documentView), index < table.numberOfRows else {
                return
            }
            let row = table.convert(table.rect(ofRow: index), to: scrollView.contentView)
            let visible = scrollView.contentView.bounds
            if row.minY < visible.minY {
                destination.y += row.minY - visible.minY
            } else if row.maxY > visible.maxY {
                destination.y += row.maxY - visible.maxY
            }
        }
        appliedSequence = request.sequence
        animateScroll(to: destination, in: scrollView, sequence: request.sequence)
    }

    private func animateScroll(to origin: CGPoint, in scrollView: NSScrollView, sequence: Int) {
        let clip = scrollView.contentView
        var bounds = clip.bounds
        bounds.origin = origin
        let destination = clip.constrainBoundsRect(bounds).origin
        let moves = abs(destination.x - clip.bounds.origin.x) > 0.5
            || abs(destination.y - clip.bounds.origin.y) > 0.5
        let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? 0 : TreeScrollBridge.animationDuration

        if moves, duration > 0 {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                clip.animator().setBoundsOrigin(destination)
            } completionHandler: { [weak self, weak scrollView] in
                DispatchQueue.main.async {
                    if let scrollView {
                        scrollView.reflectScrolledClipView(scrollView.contentView)
                    }
                    self?.finishScroll(sequence)
                }
            }
        } else {
            clip.scroll(to: destination)
            scrollView.reflectScrolledClipView(clip)
            DispatchQueue.main.async { [weak self] in self?.finishScroll(sequence) }
        }
    }

    private func finishScroll(_ sequence: Int) {
        recordViewport()
        navigation?.acknowledgeScroll(sequence)
    }

    func disconnect() {
        if let boundsObserver {
            NotificationCenter.default.removeObserver(boundsObserver)
        }
        boundsObserver = nil
        scrollView?.contentView.postsBoundsChangedNotifications = previousPostsBoundsNotifications
        scrollView = nil
    }

    private func recordViewport() {
        guard let scrollView else {
            return
        }
        navigation?.viewport = TreeViewport(origin: scrollView.contentView.bounds.origin, useTable: useTable)
    }

    private func matchingScrollView() -> NSScrollView? {
        guard let root = window?.contentView, !bounds.isEmpty else {
            return nil
        }
        let area = convert(bounds, to: nil)
        var best: NSScrollView?
        var largestOverlap: CGFloat = 0

        func visit(_ view: NSView) {
            if let candidate = view as? NSScrollView,
               !useTable || Self.tableView(in: candidate.documentView) != nil {
                let overlap = area.intersection(candidate.convert(candidate.bounds, to: nil))
                let size = overlap.isNull ? 0 : overlap.width * overlap.height
                if size > largestOverlap {
                    best = candidate
                    largestOverlap = size
                }
            }
            for child in view.subviews {
                visit(child)
            }
        }
        visit(root)
        return best
    }

    private static func tableView(in view: NSView?) -> NSTableView? {
        guard let view else {
            return nil
        }
        if let table = view as? NSTableView {
            return table
        }
        for child in view.subviews {
            if let table = tableView(in: child) {
                return table
            }
        }
        return nil
    }
}
