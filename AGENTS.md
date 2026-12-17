# Nitrile contributor guide

Applies to the entire repository. Nitrile is a document-based SwiftUI LaTeX editor for macOS. It combines a native text editor, formula library, file explorer, read-only Git history, PDF preview, build diagnostics and an interactive shell. Autocomplete and live diagnostics are optional at build time.

## Start here

1. Run `git status --short` and inspect existing changes to files you plan to touch. Preserve unrelated work. Read the relevant row below, its implementation and its tests.
2. Identify the owner of the state and the transitions affected. Trace the user action through the view, model, adapter and result. Check failure, cancellation, window closure and file changes.
3. Keep the patch focused. For refactors, preserve UI, shortcuts, defaults, timing, task priority and file formats. Avoid incidental resource, dependency or project-file churn.
4. Run the relevant checks below. Review `git diff --check`, the diff and untracked files. Report what changed, what passed and any checks you could not run.

See `README.md` for user workflows, project JSON examples and setup. Paths in the map are relative to `Nitrile/` unless stated otherwise.

## Where to work

| Task | Start here | Follow through to |
| --- | --- | --- |
| Scenes, launch, reopen, commands | `App/NitrileApp.swift`, `LaunchDelegate.swift`, `ProjectCommands.swift` | `App/ProjectLauncher.swift`, `Infrastructure/Documents/ProjectCloser.swift` |
| Welcome, recent projects, formula selection | `Features/Welcome/` | `Infrastructure/Projects/`, `Infrastructure/Documents/ProjectRequest.swift` |
| Window composition, toolbar, panes, restoration | `Features/Workspace/Workspace.swift` | `WorkspaceLayout.swift`, `WindowLayoutObserver.swift`, `PaneDivider.swift` in that folder |
| Editing, selection, undo, font, highlighting, gutter | `Features/Editor/SourceEditor.swift` and its coordinator | `EditorSettings.swift`, `LatexHighlight.swift`, `BibTeXHighlight.swift`, `EditorMarks.swift`, `Domain/Diagnostics.swift` |
| Completion and live diagnostics | `Features/Editor/EditorCompletionProvider.swift` | `Infrastructure/Completion/`, repository-root `Autocomplete/Sources/TexCompletion/` |
| Formula search, insertion, packages | `Features/Formulas/Library.swift` | `Domain/Formulas.swift`, `Domain/ProjectConfig.swift`, repository-root `StaticData/snippets.json` |
| CLI chat, attachments, session restoration | `Features/Agent/`, `Features/Explorer/SidebarRail.swift` | `Infrastructure/Agent/` |
| Sidebar, context menus, rename, clipboard | `Features/Explorer/` | `Infrastructure/Files/`, `Infrastructure/Documents/DocumentFileOperations.swift` |
| Open, save, switch file | `Workspace.selectFile` | `Infrastructure/Documents/Manuscript.swift`, `DocumentSwitch.swift` |
| Compile, problems, log, export | `Features/Build/`, `Workspace.compile` | `Infrastructure/LaTeX/Compiler.swift`, `Domain/Diagnostics.swift`, `Features/Preview/` |
| Terminal and console tabs | `Features/Console/Shell.swift`, `Workspace.swift` | SwiftTerm, `WorkspaceLayout.swift` |
| History, branches, search, diffs, snapshots | `Features/History/` | `Domain/GitModels.swift`, `Infrastructure/Git/GitRepository.swift` |
| Shared appearance and interactions | `Shared/UI/` | `PanelBackground`, `SidebarRowHover`, `SlidingSwitch` |

## State transitions and invariants

### App and projects

- Both scenes suppress automatic launch. The launch delegate guards against overlapping restoration. Cold start validates unique active roots and opens each valid project once. Show Welcome if nothing opens and no document is open.
- Reopen with a visible or minimized window or an open document brings up the single Welcome scene. Reopen during final window teardown can re-enter restoration. Closing the last window terminates the app.
- Closing a window retains its active project. **Close Project** waits for native close approval, removes the root and opens Welcome. Cancel leaves state intact. Removing a recent row only forgets that entry. Never delete a folder from Welcome.
- `projects.active` stores unique normalized paths, migrating `projects.last`. `projects.recent` is ordered and capped at ten. Keep these independent from `workspace.layout.v1`. The foreground workspace saves layout. Only the first restored window takes the saved screen-adjusted frame.
- The project file is extensionless JSON named `Nitrile`. New projects get this file, a generated `main.tex` and an initialized `.nitrile/cache.db` with no placeholder conversations. Adding configuration to an existing folder must preserve its sources. Prefer top-level `main.tex`, then the first sorted LaTeX source, then an untitled document.

### Working copy, editor and console

- Keep project root, document URL, previewed asset and historical selection distinct. The root drives the explorer and terminal. The source directory resolves LaTeX includes. Root changes reset Git context and restart the shell. Restart uses a new session identity. Preserve the shell when merely switching tabs.
- Selecting text reuses the window's document. Validate UTF-8 before prompting, respect Save or Cancel, and preserve original filenames and extensions. If already open elsewhere, focus that document. After switching, update native metadata, undo, config observation, build state and selection. An asset preview leaves the text buffer intact.
- Keep SwiftUI bindings and AppKit delegate callbacks synchronized without feedback loops. Preserve marked text, selection, scroll position and undo. Lines are one-based for display. Columns and NSRange offsets use UTF-16. Wrapped lines retain their source line number.
- The editor defaults to 12 pt with a monospaced fallback. Preferences use `editor.fontFamily` and `editor.fontSize`. Maintain light and dark appearances, system accent, reduced motion, keyboard access and accessibility labels.

### Build and diagnostics

- Command-R captures source, URL and generation. `BuildModel.running` prevents concurrent requests for the current document. Render off the main actor. `NITRILE_LATEX_BACKEND` selects two pdfLaTeX passes (default `pdflatex`) or one `latexmk` invocation with automatic rc loading disabled. Preserve the 60-second timeout per invocation, temporary output cleanup, final-pass diagnostics and disabled shell escape.
- Success installs a valid PDF, preserves the page where possible and records rendered source. Failure keeps the last good PDF and opens Problems or Build log. Edits clear issues. Compare current source before publishing diagnostics. A reset changes generation so an old task cannot update the new file or clear its running flag.
- Merge compiler and live issues through `Problem.merge`. Navigation may switch to an included file. Locations without a line lead to the log. Command-backtick toggles the console.

### Agent

- Keep one ChatModel per workspace. Start interactive sessions only on explicit send in the project directory. Background Codex restoration uses a separate metadata and history reader outside the project. Check the thread ID and working directory before loading messages. Use argument arrays, JSON over pipes and CLI authentication. Never bypass approvals. Stop on provider, root or window changes. Hide Agent in history mode.
- Preserve `agent.<provider>.conversation_id` and unrelated JSON keys. Use one paged SQLite database per project at `.nitrile/cache.db`. Scope reads, writes, sync markers and deletion by provider and conversation ID. Ignore database sidecars in Git. Read Application Support only for migration. Stage provider history before replacing the cache. Keep CLI parsing off the main actor and flush buffered text on message boundaries. Resume by provider ID, never by the CLI's latest session. Respect unsaved buffers and use SourceSelection for explicit insertion.
- Test with `Tests/Agent/fixture.py` and `Tests/Agent/history.py` in a temporary project. Avoid sending real prompts, accessing user sessions or logging credentials during tests.

### Version history

- Branch choice filters history only. Search is debounced and results are paged. Check cancellation after detached work before applying results.
- Selecting a commit loads a separate `GitSnapshot` and shows Files. Hide formulas and prevent mutation, compilation and editor completion in historical mode. Preserve the live document and unsaved edits. Back to working copy clears the snapshot. Never check out, stage or rewrite the user's repository for browsing.

## Implementing changes

- **Existing features** — extend the current state owner and its tests. Keep transient view state local. Use bindings for parent-owned state and per-window models for workflows. Avoid a second source of truth or an application-wide singleton for window state.
- **New features** — start in `Features/<Feature>/`. Keep presentation and small native view bridges there. Put reusable value types and pure rules in `Domain/`, and isolate disk, process, persistence and platform operations in `Infrastructure/`. Wire scenes in `App/` and panels in `Workspace`. Extract shared UI when multiple features use it. Xcode synchronizes the Nitrile folder automatically.
- **Swift style** — follow neighboring code, four spaces, upper camel case types, lower camel case members, narrow access, guard clauses and descriptive names. Prefer small value types and `@MainActor @Observable` workflow models where appropriate. Keep AppKit mutations on the main actor. Move blocking work off it, drain process pipes, and guard stale results. Avoid heavy work in SwiftUI bodies and per-keystroke full document rewrites.
- **Persistence** — keep existing keys and decoding compatible. Test old, absent and malformed data. Store no source text, project paths or shell history in layout preferences.
- **Strings** — use SwiftUI localization or `String(localized:)` and `Localizable.xcstrings`. Preserve placeholders and plurals. Keep user content, paths and tool output verbatim. Snippet names belong in the JSON catalog.
- **Snippets** — edit the ordered catalog, then run the snippet checks. Use unique symbols, English names, escaped LaTeX and accurate package options. Prefer foundational fragments. The generator hashes each symbol's UTF-8 bytes with SHA-256. Changing symbols changes IDs stored in the project's asterisk-separated `formulas` string. Preserve custom entries. Never edit generated `GeneratedSnippets.swift`.
- **Optional integration** — keep TexCompletion imports behind `NITRILE_AUTOCOMPLETE`. The provider can be nil. Preserve exact matches, brace insertion, caret placement and undo. Check `Autocomplete.xcconfig`, `Scripts/autocomplete.sh` and package pins together. Retain checksum verification, signing, bundled notices and fallback when the helper is missing. Release automation enables this feature.
- **Safety** — Nitrile is unsandboxed. Use trusted fixtures, temporary repositories and isolated preferences for tests. Avoid running unknown TeX or shell input, modifying real projects or clearing user defaults. Keep build products, downloaded helpers and caches out of source control.

## Build and verify

Run from repository root on macOS 26+ with Xcode 26, SwiftPM and MacTeX. The app target uses Swift 5 language mode. SwiftTerm resolves through Xcode. The first enabled build also needs network access for the pinned client and TexLab.

```sh
xcodebuild -project Nitrile.xcodeproj -scheme Nitrile -configuration Debug \
  -derivedDataPath build NITRILE_AUTOCOMPLETE=NO build
open build/Build/Products/Debug/Nitrile.app
```

For completion, editor integration or build changes, also run the enabled build and smoke tests in a logged-in macOS session. Rebuild with NO in the same directory to verify helper removal.

```sh
xcodebuild -project Nitrile.xcodeproj -scheme Nitrile -configuration Debug \
  -derivedDataPath build NITRILE_AUTOCOMPLETE=YES build
bash Scripts/test-autocomplete.sh build
```

Run the matching standalone checks. Use a separate output path per test. Keep these commands, README and scripts current when moving files.

```sh
swiftc Nitrile/Domain/Agent/*.swift Nitrile/Infrastructure/Agent/*.swift Nitrile/Features/Agent/ChatModel.swift Tests/Agent/main.swift -o /tmp/nit-agent-check && /tmp/nit-agent-check
bash Scripts/test-projects.sh --render
bash Scripts/test-projects.sh --snippets
swiftc Nitrile/Domain/Diagnostics.swift Nitrile/Infrastructure/LaTeX/Compiler.swift Tests/main.swift -o /tmp/nitrile-check && /tmp/nitrile-check
swiftc -D NITRILE_LATEXMK Nitrile/Domain/Diagnostics.swift Nitrile/Infrastructure/LaTeX/Compiler.swift Tests/main.swift -o /tmp/nitrile-mk && /tmp/nitrile-mk
swiftc Nitrile/Domain/Diagnostics.swift Nitrile/Features/Editor/*.swift Nitrile/Infrastructure/Completion/*.swift Tests/Editor/main.swift -o /tmp/nit-editor-test && /tmp/nit-editor-test
swiftc Nitrile/Domain/GitModels.swift Nitrile/Infrastructure/Git/GitRepository.swift Tests/Git/main.swift -o /tmp/nitrile-git-check && /tmp/nitrile-git-check
swiftc Nitrile/Features/Workspace/WorkspaceLayout.swift Tests/Layout/main.swift -o /tmp/nit-layout-unit && /tmp/nit-layout-unit
swiftc Nitrile/Infrastructure/Files/*.swift Nitrile/Features/Explorer/ExplorerMenu.swift Tests/Explorer/main.swift -o /tmp/nit-explorer-test && /tmp/nit-explorer-test
```

For UI changes, also smoke-test relevant transitions in both appearances and a narrow window. For lifecycle changes, exercise multiple projects, missing roots, minimized windows, Close Project cancellation, last-window quit and relaunch. A successful build alone does not verify those interactions.
