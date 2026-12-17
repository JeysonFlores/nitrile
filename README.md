<p align="center">
  <img src="https://raw.githubusercontent.com/JeysonFlores/nitrile/refs/heads/main/Artwork/Nitrile.svg" width="130" height="130" alt="Icon" />
</p>
<h1 align="center">Nitrile</h1>
<h4 align="center">LaTeX editor for MacOS</h4>

<p align="center">
  <a href="https://github.com/JeysonFlores/nitrile/blob/main/LICENSE">
    <img src="https://img.shields.io/badge/License-GPL3.0-blue.svg?style=for-the-badge">
  </a>
  <a href="https://github.com/JeysonFlores/nitrile/releases">
     <img src="https://img.shields.io/github/v/release/JeysonFlores/nitrile?style=for-the-badge">
  </a>
</p>

# Nitrile

Open Nitrile.xcodeproj in Xcode 26 on macOS 26 or newer. Allow Swift Package Manager to resolve SwiftTerm and run the Nitrile scheme. Install MacTeX for pdfLaTeX.

New documents include a worked example. Open UTF-8 .tex files with Command-O. Click a snippet to insert it at the caret or replace a selection. Mathematics snippets insert fragments inside an existing math expression. Use Inline math or Display math under Structure to start a new expression.

## Projects

Choose **Create new project** in the welcome window, select a parent directory, and name the new folder. Select whole sections or individual formulas. Nitrile writes a project file named `Nitrile` and a `main.tex` with the selected packages and options. The initial `\null` makes the blank page render before you add text.

**Open Project** also accepts existing folders. If the configuration is missing, choose formulas and add any required packages to your source manually. Nitrile leaves existing files alone. It opens main.tex first, then the first top-level LaTeX file in filename order, or an untitled editor if neither exists. Nitrile remembers a unique set of active project folders separately from recent projects. **File → Close Project** removes that project from startup restoration and returns to Welcome. Closing a window keeps the project active. Closing the last window quits Nitrile so the next launch restores active projects.

A cold launch opens one document window per active project. Welcome appears if no projects can be restored. Launching Nitrile again while it is running opens or focuses a single Welcome window without restoring projects again.

The build generates Swift literals from `StaticData/snippets.json` with the Xcode Python 3 interpreter. Keep symbols unique across sections. Each built-in ID is the lowercase SHA-256 digest of the symbol’s UTF-8 bytes. Changing a symbol creates a new ID. Names use language codes with English fallback.

To add custom shortcuts, edit the project's Nitrile file, keeping its existing formulas string. Replace the empty custom object with entries like the one below. Reopen the project or use Refresh in the file explorer after saving. Custom dependencies are ignored.

```json
{
  "formulas": "",
  "custom": {
    "ℝ": {
      "name": { "en": "Real numbers", "es": "Números reales" },
      "latex": "\\mathbb{R}"
    }
  }
}
```

Run the project tests with `bash Scripts/test-projects.sh`. Add `--snippets` to compile each built-in snippet with its declared packages and then compile the full catalog together using pdfLaTeX.

## Editing and compiling

Command-R compiles a snapshot of the active editor. Open the main LaTeX document before compiling and save any changes to included files or bibliographies. Relative paths resolve from the active document’s folder. The preview retains the last successful PDF on errors. Export it from the preview toolbar.

Choose the compiler when building Nitrile. The default, `NITRILE_LATEX_BACKEND=pdflatex`, runs pdfLaTeX twice. To let latexmk schedule pdfLaTeX, BibTeX, Biber and MakeIndex as needed, install the required tools and build with

    xcodebuild -project Nitrile.xcodeproj -scheme Nitrile -configuration Debug \
      -derivedDataPath build NITRILE_LATEX_BACKEND=latexmk build

Either backend works with `NITRILE_AUTOCOMPLETE=YES`. Each direct pdfLaTeX pass or the entire latexmk invocation has a 60-second timeout. Nitrile disables automatic latexmkrc loading and keeps intermediate files in a temporary directory. If latexmk is missing, the build log announces a fallback to two pdfLaTeX passes. Compilation errors do not trigger fallback.

Command-backtick toggles the bottom panel. The terminal starts in the explorer’s root folder. Changing that root restarts the shell. An untitled document with no selected folder shows a folder picker prompt instead. The shell runs as your user. Only compile trusted documents. Shell escape is disabled, but the app is unsandboxed.

Run the compiler smoke tests from the project root. The second command also requires latexmk, MakeIndex, BibTeX, biblatex and Biber.

    swiftc Nitrile/Domain/Diagnostics.swift Nitrile/Infrastructure/LaTeX/Compiler.swift Tests/main.swift -o /tmp/nitrile-check && /tmp/nitrile-check
    swiftc -D NITRILE_LATEXMK Nitrile/Domain/Diagnostics.swift Nitrile/Infrastructure/LaTeX/Compiler.swift Tests/main.swift -o /tmp/nitrile-mk && /tmp/nitrile-mk

Run the highlighting, editing and undo checks in light and dark mode with

    swiftc Nitrile/Domain/Diagnostics.swift Nitrile/Features/Editor/*.swift Nitrile/Infrastructure/Completion/*.swift Tests/Editor/main.swift -o /tmp/nit-editor-test && /tmp/nit-editor-test

The left rail shows project files, formulas, Git history and Agent. Formulas and Agent are hidden while browsing a read-only commit. The file browser defaults to the saved document’s folder. Use the ellipsis menu to browse another folder or show hidden items. Choosing a folder opens that project in a document window with its own terminal. Compilation still resolves relative paths from the source document. Refresh reloads directory listings. Select a UTF-8 source file to edit it in the same window. Save or cancel if prompted before switching. The explorer stays rooted at the project folder. Selecting a PDF or supported image shows a Quick Look preview over the editor. Use the close button to return to the source. Right-click any entry to reveal it in Finder.

## Agent

Install and sign in to your preferred CLI separately. Use a version supporting [Codex app-server](https://developers.openai.com/codex/app-server/), [Claude Code streaming JSON](https://code.claude.com/docs/en/cli-reference) or [Gemini ACP](https://github.com/google-gemini/gemini-cli/blob/main/docs/cli/acp-mode.md). The app searches its PATH and `~/.local/bin`, `~/.npm-global/bin`, `~/.bun/bin`, `/opt/homebrew/bin` and `/usr/local/bin`.

Open a trusted project, save edits, click the sparkles and choose a CLI. The first message launches it in the project folder. The **+** button attaches an editor snapshot. The CLI handles authentication, model selection and billing. It can read files, send data to its provider, run commands and edit your project. Nitrile displays supported permission requests, but some actions can run without prompting under the CLI's policies. Stopping a turn does not roll back edits.

Nitrile automatically applies the bundled [nitrile-chat skill](StaticData/skills/nitrile-chat/SKILL.md) when starting or resuming a CLI session. Just type your question. No slash command or global skill installation is required. Codex receives thread instructions and Claude Code receives an appended system prompt. Gemini receives the instructions in its first prompt after launch or resume, so they may appear in Gemini’s own history. Nitrile keeps them out of the displayed message and local chat cache. The skill guides the model. CLI permissions still govern what it can do.

The extensionless `Nitrile` file gains an optional `agent` object. Links are created as providers return session IDs. Existing projects need no migration.

```json
{
  "formulas": "",
  "custom": {},
  "agent": {
    "codex": { "conversation_id": "example-codex-thread-id" },
    "claude": { "conversation_id": "example-claude-session-id" },
    "gemini": { "conversation_id": "example-gemini-session-id" }
  }
}
```

The `Nitrile` configuration stores only the conversation IDs. Project creation initializes an empty SQLite database at `.nitrile/cache.db` for all providers. Opening an older project creates the database if it is missing, even before the first chat. Messages and synchronization state are separated by provider and conversation ID. Nitrile imports existing linked JSON and SQLite caches from Application Support when it opens them at the original project path.

Chat history may contain sensitive information. Nitrile adds cache and SQLite sidecar rules to `.nitrile/.gitignore`. Git ignores untracked cache files, but copying, archiving or syncing the whole folder can include the database. Exclude it when sharing a project without its chat history.

The sidebar opens the latest 30 messages. Scroll to either end for another page, or choose **Jump to latest** when browsing older replies. The sidebar keeps up to 150 saved messages in view. This limit does not change the CLI’s context.

When a linked Codex conversation opens, Nitrile displays cached messages immediately and checks the local Codex app server for updates in the background. This read-only check sends no prompt. It requires a matching project directory and a CLI supporting paged history. A complete sync rebuilds user and assistant bubbles from Codex messages, keeping progress and final replies separate. Tool output, reasoning and editor attachments are excluded from the display cache. If the history check fails, the existing cache remains available. Claude Code and Gemini use local display history.

**Reload Chat** rereads the link and checks Codex history again. Sending resumes the selected CLI session without resending the transcript. Copying the hidden directory preserves cached messages, but the CLI session may be unavailable on another machine. **New Chat** removes the selected conversation’s link and cached messages while preserving other conversations. The CLI may retain its own history.

Run the offline subprocess tests with

    swiftc Nitrile/Domain/Agent/*.swift Nitrile/Infrastructure/Agent/*.swift Nitrile/Features/Agent/ChatModel.swift Tests/Agent/main.swift -o /tmp/nit-agent-check && /tmp/nit-agent-check

## Git history

Open Version History with the branch icon. Nitrile uses the local Git executable at /usr/bin/git. Choose a local or remote-tracking branch and search by commit subject or hash. Changing the branch in this view only changes which history is displayed.

Select a commit to browse all files tracked at that revision under the project folder. The editor shows historical text as read-only, with line numbers and syntax highlighting. Images and PDFs open from the historical data. Files over 32 MiB show a size notice. Switch back to Version History for the selected commit’s diff. **Back to working copy** returns to your live document, including unsaved edits. Nitrile never checks out a commit or stages files.

Run the Git tests with

    swiftc Nitrile/Domain/GitModels.swift Nitrile/Infrastructure/Git/GitRepository.swift Tests/Git/main.swift -o /tmp/nitrile-git-check && /tmp/nitrile-git-check

## Localization

Open Nitrile/Localizable.xcstrings in Xcode. English is the source language. Use the catalog’s + button to add Spanish (es) when ready. Xcode extracts SwiftUI strings and String(localized:) during builds. Preserve the format placeholders and LaTeX commands in the sample. Snippet and section names live in `StaticData/snippets.json`. The error and warning counts use plural variations. The optional TexLab client’s log message is managed manually in the catalog because the package is built separately. Output from external tools and user documents stays in its original language.

## Layout restoration

Nitrile saves the last active window’s layout in macOS preferences as you work and on quit. The first window at launch restores its position and size, adjusted to the available screens. Panel visibility, the sidebar mode and width, the console tab and height, and the editor/preview width ratio are shared defaults for newly opened windows. Each open window can be resized independently. Layout preferences contain no project paths, document text or shell history.

Run the layout tests with

    swiftc Nitrile/Features/Workspace/WorkspaceLayout.swift Tests/Layout/main.swift -o /tmp/nit-layout-unit && /tmp/nit-layout-unit

## Line numbers and diagnostics

The gutter counts source lines, so wrapped lines keep their original number. Red marks indicate errors and orange marks indicate warnings. Hover over a marked line to read the message. Click an entry in Problems or a linked message in Build log to navigate to the source. Problems without a source location lead to the log.

All builds parse pdfLaTeX output after Command-R. The compiler stops at the first fatal error. When a precise range is unavailable, Nitrile marks the reported line. Editing clears old compiler markers. Compile again to refresh them. The optional TexLab build also reports live diagnostics after a short typing pause, without compiling.

## Optional LaTeX and BibTeX autocomplete and live diagnostics

A normal Xcode build leaves autocomplete off. To build with it, run this from the project root.

    xcodebuild -project Nitrile.xcodeproj -scheme Nitrile -configuration Debug \
      -derivedDataPath build NITRILE_AUTOCOMPLETE=YES build
    open build/Build/Products/Debug/Nitrile.app

Type a prefix such as `\fra`, `\begin{ite` or `\ref{`. Use the arrow keys to select, Tab or Return to insert, or Escape to dismiss. The popup also accepts clicks. The editor synchronizes the current buffer with a local TexLab process as you edit. Saved files use their enclosing directory. Untitled documents have no project context.

All builds highlight BibTeX syntax in `.bib` files. With autocomplete enabled, type `@art` to insert `@article{}` or start a field with `tit` to insert `title = {}`. The cursor moves inside the braces. In a LaTeX document, type `\cite{` to see keys from linked bibliography files.

Omit the flag to return to the standard build, even in the same build directory. The default build skips the separate Swift package, removes any previous bundled helper and notices, and uses a nil completion provider. No runtime preference enables the feature.

The first enabled build needs network access. SwiftPM resolves the pinned LanguageClient and LanguageServerProtocol dependencies in Autocomplete/Package.resolved. Scripts/autocomplete.sh verifies the SHA-256 of each archive from the [TexLab 5.26.0 release](https://github.com/latex-lsp/texlab/releases/tag/v5.26.0), caching it under ~/Library/Caches/dev.nitrile.editor/texlab. The script builds the client and signs and embeds the selected helper architecture. No Rust installation or runtime download is required. If the helper is missing, standard editing remains available.

To run the server and GUI smoke tests after the Debug build above, use a logged-in macOS session.

    bash Scripts/test-autocomplete.sh build

## Swift source layout

The Nitrile target uses Xcode’s synchronized folders. Keep code in the feature that owns it unless multiple features share it.

- `Nitrile/App` defines scenes, launch and reopen behavior, project launching, and commands.
- `Nitrile/Domain` holds the project, formula, diagnostic, and Git value types.
- `Nitrile/Features` groups views with their presentation models. For example, `BuildModel` tracks requests and diagnostics while `Workspace` connects the results to the PDF preview and console.
- `Nitrile/Infrastructure` handles storage, document operations, filesystem access, Git, pdfLaTeX, and the optional completion provider.
- `Nitrile/Shared/UI` holds reusable SwiftUI controls and styles.
