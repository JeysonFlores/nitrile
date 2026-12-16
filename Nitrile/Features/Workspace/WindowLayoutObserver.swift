import SwiftUI

// Only the foreground workspace owns the shared preferences. Keep document
// windows independent while they're open, including their divider positions.
struct WindowLayoutObserver: NSViewRepresentable {
    @Binding var layout: WorkspaceLayout

    func makeNSView(context: Context) -> Observer { Observer(layout: $layout) }
    func updateNSView(_ view: Observer, context: Context) {
        view.layout = $layout
        view.persist()
    }

    final class Observer: NSView {
        private static var restored = false
        var layout: Binding<WorkspaceLayout>
        private var ready = false
        private var savedFrame: CGRect?
        private var last: WorkspaceLayout?

        init(layout: Binding<WorkspaceLayout>) {
            self.layout = layout
            self.savedFrame = layout.wrappedValue.windowFrame
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            ready = false
            guard let window else { return }
            for name in [NSWindow.didMoveNotification, NSWindow.didEndLiveResizeNotification,
                         NSWindow.didBecomeMainNotification, NSWindow.didResizeNotification,
                         NSWindow.willCloseNotification, NSWindow.didResignMainNotification] {
                center.addObserver(self, selector: #selector(changed(_:)), name: name, object: window)
            }
            center.addObserver(self, selector: #selector(changed(_:)),
                               name: NSApplication.willTerminateNotification, object: NSApp)
            let restore = !Self.restored
            Self.restored = true
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                if restore, !window.styleMask.contains(.fullScreen),
                   let bounds = self.layout.wrappedValue.frame(on: NSScreen.screens.map(\.visibleFrame)) {
                    window.setFrame(bounds, display: true)
                }
                self.ready = true
                self.persist()
            }
        }

        @objc private func changed(_ note: Notification) {
            if note.name == NSWindow.didBecomeMainNotification { last = nil }
            persist(resigning: note.name == NSWindow.didResignMainNotification)
        }

        func persist(resigning: Bool = false) {
            guard ready, let window, window.isMainWindow || resigning else { return }
            if !window.styleMask.contains(.fullScreen), !window.isMiniaturized {
                savedFrame = window.frame
            }
            var snapshot = layout.wrappedValue
            snapshot.windowFrame = savedFrame
            guard snapshot != last else { return }
            snapshot.save()
            last = snapshot
        }
    }
}
