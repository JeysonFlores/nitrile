import Foundation
import CoreGraphics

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
    case files, formulas, history, agent

    static func options(readOnly: Bool) -> [Self] {
        readOnly ? [.files, .history] : allCases
    }
}

struct WorkspaceLayout: Codable, Equatable {
    var sidebar = true
    var files = false
    private var showingHistory: Bool?
    private var showingAgent: Bool?
    var sidebarTab: SidebarTab {
        get {
            if showingAgent == true { return .agent }
            return showingHistory == true ? .history : (files ? .files : .formulas)
        }
        set {
            showingAgent = newValue == .agent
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
