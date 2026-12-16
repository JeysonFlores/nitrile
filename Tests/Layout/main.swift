import Foundation

let suite = "dev.nitrile.layout-tests." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
precondition(WorkspaceLayout.load(from: defaults) == WorkspaceLayout())
precondition(ConsoleTab.allCases == [.problems, .log, .terminal])
precondition(SidebarTab.options(readOnly: false) == [.files, .formulas, .history, .agent])
precondition(SidebarTab.options(readOnly: true) == [.files, .history])
var layout = WorkspaceLayout()
layout.files = true
layout.terminal = false
layout.sidebarWidth = 225
layout.consoleHeight = 214
layout.editorFraction = 0.57
layout.windowFrame = CGRect(x: -1550, y: 100, width: 1250, height: 810)
layout.save(to: defaults)
precondition(WorkspaceLayout.load(from: defaults) == layout)
precondition(WorkspaceLayout.load(from: defaults).tab == .log)
precondition(WorkspaceLayout.load(from: defaults).sidebarTab == .files)
layout.sidebarTab = .history
layout.save(to: defaults)
precondition(WorkspaceLayout.load(from: defaults).sidebarTab == .history)
layout.sidebarTab = .agent
layout.save(to: defaults)
precondition(WorkspaceLayout.load(from: defaults).sidebarTab == .agent)
layout.sidebarTab = .formulas
precondition(!layout.files && layout.sidebarTab == .formulas)
layout.tab = .problems
layout.save(to: defaults)
precondition(WorkspaceLayout.load(from: defaults).tab == .problems)
let left = CGRect(x: -1600, y: 0, width: 1600, height: 1000)
let main = CGRect(x: 0, y: 0, width: 1200, height: 800)
precondition(layout.frame(on: [main, left]) == layout.windowFrame)
precondition(layout.frame(on: [main]) == main)
layout.console = false
layout.preview = false
layout.sidebar = false
layout.save(to: defaults)
precondition(WorkspaceLayout.load(from: defaults) == layout)
print("Layout preferences and screen bounds passed")
