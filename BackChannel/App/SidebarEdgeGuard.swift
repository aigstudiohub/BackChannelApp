import AppKit

/// Keeps hidden sidebars hidden when you press the mouse near the edge of a window.
///
/// The system shows a hidden sidebar when you hold or drag at the edge it's behind. SwiftUI has no setting for that, so this
/// turns it off in the split views that SwiftUI makes. The buttons, menu commands and shortcuts still show the sidebars.
final class SidebarEdgeGuard: NSObject {
	static let shared = SidebarEdgeGuard()

	private var monitor: Any?
	/// How far from the edge a press can still reach a hidden sidebar's divider.
	private static let reach: CGFloat = 20
	/// The strip along the inside of a window's edge that resizes the window.
	private static let resizeMargin: CGFloat = 4

	func start() {
		guard monitor == nil else { return }
		monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
			guard let self, let window = event.window else { return event }
			turnOffSpringLoading(in: window)
			return isOnHiddenDivider(event, in: window) ? nil : event
		}
		// A file dragged in from another app can reach the edge without a press in this one.
		NotificationCenter.default.addObserver(
			self, selector: #selector(windowBecameKey), name: NSWindow.didBecomeKeyNotification, object: nil
		)
	}

	@objc private func windowBecameKey(_ notification: Notification) {
		guard let window = notification.object as? NSWindow else { return }
		turnOffSpringLoading(in: window)
	}

	private func turnOffSpringLoading(in window: NSWindow) {
		guard let contentView = window.contentView else { return }
		for item in splitViewItems(in: contentView) where item.isSpringLoaded {
			item.isSpringLoaded = false
		}
	}

	private func splitViewItems(in view: NSView) -> [NSSplitViewItem] {
		// The messages are in scroll views, and there can be thousands of views in there.
		if view is NSScrollView { return [] }
		let ownItems = ((view as? NSSplitView)?.delegate as? NSSplitViewController)?.splitViewItems ?? []
		return ownItems + view.subviews.flatMap { splitViewItems(in: $0) }
	}

	/// Whether a press would start dragging the divider of a hidden sidebar.
	private func isOnHiddenDivider(_ event: NSEvent, in window: NSWindow) -> Bool {
		guard let contentView = window.contentView else { return false }
		let location = event.locationInWindow
		if !window.styleMask.contains(.fullScreen) {
			let distanceToEdge = min(location.x, window.frame.width - location.x)
			guard distanceToEdge > Self.resizeMargin else { return false }
		}

		let rootView = contentView.superview ?? contentView
		guard let splitView = splitView(whoseDividerIs: rootView.hitTest(location)),
			let items = (splitView.delegate as? NSSplitViewController)?.splitViewItems
		else { return false }

		let position = splitView.convert(location, from: nil).x
		let isNearLeft = position - splitView.bounds.minX < Self.reach
		let isNearRight = splitView.bounds.maxX - position < Self.reach
		let isRightToLeft = splitView.userInterfaceLayoutDirection == .rightToLeft
		let leftItem = isRightToLeft ? items.last : items.first
		let rightItem = isRightToLeft ? items.first : items.last
		return (isNearLeft && leftItem?.isCollapsed == true) || (isNearRight && rightItem?.isCollapsed == true)
	}

	/// The split view, if what was hit is one of its dividers and not something in one of its panes.
	private func splitView(whoseDividerIs hitView: NSView?) -> NSSplitView? {
		var child: NSView?
		var current = hitView
		while let view = current {
			if let splitView = view as? NSSplitView {
				guard splitView.isVertical else { return nil }
				let isInPane = child.map { splitView.arrangedSubviews.contains($0) } ?? false
				return isInPane ? nil : splitView
			}
			child = view
			current = view.superview
		}
		return nil
	}
}
