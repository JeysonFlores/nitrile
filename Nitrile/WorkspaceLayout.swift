import SwiftUI

enum ConsoleTab: String, Codable, CaseIterable {
    case problems, log, terminal

    var title: String {
        switch self {
        case .problems: String(localized: "Problems")
        case .log: String(localized: "Build log")
        case .terminal: String(localized: "Terminal")
        }
    }
}

enum SidebarTab: CaseIterable {
    case formulas, files, history

    static func options(readOnly: Bool) -> [Self] {
        readOnly ? [.files, .history] : allCases
    }
}

struct WorkspaceLayout: Codable, Equatable {
    var sidebar = true
    var files = false
    private var showingHistory: Bool?
    var sidebarTab: SidebarTab {
        get { showingHistory == true ? .history : (files ? .files : .formulas) }
        set {
            showingHistory = newValue == .history
            files = newValue == .files
        }
    }
    var preview = true
    var console = true
    // Keep the old key readable so upgrades preserve the rest of the layout.
    var terminal = true
    private var showingProblems: Bool?
    var tab: ConsoleTab {
        get { showingProblems == true ? .problems : (terminal ? .terminal : .log) }
        set {
            terminal = newValue == .terminal
            showingProblems = newValue == .problems
        }
    }
    var sidebarWidth: CGFloat = 210
    var editorFraction: CGFloat = 0.5
    var consoleHeight: CGFloat = 216
    var windowFrame: CGRect?

    private static let key = "workspace.layout.v1"

    static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(Self.self, from: data)
        else { return Self() }
        return saved
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.key)
        }
    }

    func frame(on screens: [CGRect]) -> CGRect? {
        guard let frame = windowFrame, frame.width > 0, frame.height > 0,
              let screen = screens.max(by: { area($0, frame) < area($1, frame) })
        else { return nil }
        let width = min(frame.width, screen.width)
        let height = min(frame.height, screen.height)
        return CGRect(x: max(screen.minX, min(frame.minX, screen.maxX - width)),
                      y: max(screen.minY, min(frame.minY, screen.maxY - height)),
                      width: width, height: height)
    }

    private func area(_ screen: CGRect, _ frame: CGRect) -> CGFloat {
        let overlap = screen.intersection(frame)
        return overlap.isNull ? 0 : overlap.width * overlap.height
    }
}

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

struct PaneDivider: View {
    let vertical: Bool
    let position: CGFloat
    let label: String
    let move: (CGFloat) -> Void
    @State private var start: CGFloat?

    var body: some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(width: vertical ? 9 : nil, height: vertical ? nil : 9)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active = phase {
                            (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set()
                        } else { NSCursor.arrow.set() }
                    }
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .onChanged { drag in
                            let origin = start ?? position
                            start = origin
                            move(origin + (vertical ? drag.translation.width : drag.translation.height))
                        }
                        .onEnded { _ in start = nil })
            }
            .zIndex(1)
            .accessibilityLabel(label)
            .accessibilityAdjustableAction { direction in
                move(position + (direction == .increment ? 10 : -10))
            }
    }
}
