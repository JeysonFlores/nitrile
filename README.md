# Nitrile

Open Nitrile.xcodeproj in Xcode 26 on macOS 26 or newer. Allow Swift Package Manager to resolve SwiftTerm and run the Nitrile scheme. Install MacTeX for pdfLaTeX.

New documents include a worked example. Open UTF-8 .tex files with Command-O. Click a snippet to insert it at the caret or replace a selection. Formula snippets include inline math delimiters.

Command-R builds a snapshot twice with pdfLaTeX. Each pass has a 60-second timeout. Save beside your graphics and included files so relative paths resolve. The preview retains the last successful PDF on errors. Export it from the preview toolbar.

Command-backtick toggles the bottom panel. Restart the shell after Save As to switch to the new folder. The shell runs as your user. Only compile trusted documents. Shell escape is disabled, but the app is unsandboxed.

Run the compiler smoke tests from the project root with

    swiftc Nitrile/Compiler.swift Tests/main.swift -o /tmp/nitrile-check && /tmp/nitrile-check

Run the highlighting, editing and undo checks in light and dark mode with

    swiftc Nitrile/SourceEditor.swift Tests/Editor/main.swift -o /tmp/nit-editor-test && /tmp/nit-editor-test

The sidebar switcher keeps snippets on the left and project files on the right. The file browser defaults to the saved document’s folder. Use the ellipsis menu to browse another folder or show hidden items. Choosing a folder changes the browser only. Refresh reloads directory listings. Select a UTF-8 source file to edit it in the same window. Save or cancel if prompted before switching. The explorer stays rooted at the project folder. Selecting a PDF or supported image shows a Quick Look preview over the editor. Use the close button to return to the source. Right-click any entry to reveal it in Finder.

## Layout restoration

Nitrile saves the last active window’s layout in macOS preferences as you work and on quit. The first window at launch restores its position and size, adjusted to the available screens. Panel visibility, the sidebar mode and width, the console tab and height, and the editor/preview width ratio are shared defaults for newly opened windows. Each open window can be resized independently. Layout preferences contain no project paths, document text or shell history.

Run the layout tests with

    swiftc Nitrile/WorkspaceLayout.swift Tests/Layout/main.swift -o /tmp/nit-layout-unit && /tmp/nit-layout-unit
