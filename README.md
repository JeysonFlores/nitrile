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
    <img src="https://img.shields.io/badge/Release-v%201.0-blue.svg?style=for-the-badge">
  </a>
</p>

# Nitrile

Open Nitrile.xcodeproj in Xcode 26 on macOS 26 or newer. Allow Swift Package Manager to resolve SwiftTerm and run the Nitrile scheme. Install MacTeX for pdfLaTeX.

New documents include a worked example. Open UTF-8 .tex files with Command-O. Click a snippet to insert it at the caret or replace a selection. Formula snippets include inline math delimiters.

Command-R builds a snapshot twice with pdfLaTeX. Each pass has a 60-second timeout. Save beside your graphics and included files so relative paths resolve. The preview retains the last successful PDF on errors. Export it from the preview toolbar.

Command-backtick toggles the bottom panel. Restart the shell after Save As to switch to the new folder. The shell runs as your user. Only compile trusted documents. Shell escape is disabled, but the app is unsandboxed.

Run the compiler smoke tests from the project root with

    swiftc Nitrile/Diagnostics.swift Nitrile/Compiler.swift Tests/main.swift -o /tmp/nitrile-check && /tmp/nitrile-check

Run the highlighting, editing and undo checks in light and dark mode with

    swiftc Nitrile/Diagnostics.swift Nitrile/EditorMarks.swift Nitrile/SourceEditor.swift Tests/Editor/main.swift -o /tmp/nit-editor-test && /tmp/nit-editor-test

The sidebar switcher keeps snippets on the left and project files on the right. The file browser defaults to the saved document’s folder. Use the ellipsis menu to browse another folder or show hidden items. Choosing a folder changes the browser only. Refresh reloads directory listings. Select a UTF-8 source file to edit it in the same window. Save or cancel if prompted before switching. The explorer stays rooted at the project folder. Selecting a PDF or supported image shows a Quick Look preview over the editor. Use the close button to return to the source. Right-click any entry to reveal it in Finder.

## Layout restoration

Nitrile saves the last active window’s layout in macOS preferences as you work and on quit. The first window at launch restores its position and size, adjusted to the available screens. Panel visibility, the sidebar mode and width, the console tab and height, and the editor/preview width ratio are shared defaults for newly opened windows. Each open window can be resized independently. Layout preferences contain no project paths, document text or shell history.

Run the layout tests with

    swiftc Nitrile/WorkspaceLayout.swift Tests/Layout/main.swift -o /tmp/nit-layout-unit && /tmp/nit-layout-unit

## Line numbers and diagnostics

The gutter counts source lines, so wrapped lines keep their original number. Red marks indicate errors and orange marks indicate warnings. Hover over a marked line to read the message. Click an entry in Problems or a linked message in Build log to navigate to the source. Problems without a source location lead to the log.

All builds parse pdfLaTeX output after Command-R. The compiler stops at the first fatal error. When a precise range is unavailable, Nitrile marks the reported line. Editing clears old compiler markers. Compile again to refresh them. The optional TexLab build also reports live diagnostics after a short typing pause, without compiling.

## Optional LaTeX autocomplete and live diagnostics

A normal Xcode build leaves autocomplete off. To build with it, run this from the project root.

    xcodebuild -project Nitrile.xcodeproj -scheme Nitrile -configuration Debug \
      -derivedDataPath build NITRILE_AUTOCOMPLETE=YES build
    open build/Build/Products/Debug/Nitrile.app

Type a prefix such as `\fra`, `\begin{ite` or `\ref{`. Use the arrow keys to select, Tab or Return to insert, or Escape to dismiss. The popup also accepts clicks. The editor synchronizes the current buffer with a local TexLab process as you edit. Saved files use their enclosing directory. Untitled documents have no project context.

Omit the flag to return to the standard build, even in the same build directory. The default build skips the separate Swift package, removes any previous bundled helper and notices, and uses a nil completion provider. No runtime preference enables the feature.

The first enabled build needs network access. SwiftPM resolves the pinned LanguageClient and LanguageServerProtocol dependencies in Autocomplete/Package.resolved. Scripts/autocomplete.sh verifies the SHA-256 of each archive from the [TexLab 5.26.0 release](https://github.com/latex-lsp/texlab/releases/tag/v5.26.0), caching it under ~/Library/Caches/dev.nitrile.editor/texlab. The script builds the client and signs and embeds the selected helper architecture. No Rust installation or runtime download is required. If the helper is missing, standard editing remains available.

To run the server and GUI smoke tests after the Debug build above, use a logged-in macOS session.

    bash Scripts/test-autocomplete.sh build
