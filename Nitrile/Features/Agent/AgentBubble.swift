import SwiftUI

struct AgentBubble: View {
    let message: ChatMessage
    let insert: (String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            if message.assistant { avatar }
            VStack(alignment: message.assistant ? .leading : .trailing, spacing: 5) {
                VStack(alignment: .leading, spacing: 8) {
                    if message.attached {
                        Label("Editor source", systemImage: "paperclip").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(Array(ChatPart.parse(message.text).enumerated()), id: \.offset) { _, part in
                        switch part {
                        case .prose(let text):
                            Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
                        case .code(let language, let code):
                            codeBlock(language, code)
                        }
                    }
                }
                .textSelection(.enabled).padding(10)
                .background(message.assistant ? Color.primary.opacity(0.05) : Color.accentColor.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 15))
                Text(message.date, style: .time).font(.caption2).foregroundStyle(.secondary)
            }
            if !message.assistant { avatar }
        }
        .frame(maxWidth: .infinity, alignment: message.assistant ? .leading : .trailing)
    }

    private var avatar: some View {
        Image(systemName: message.assistant ? "sparkle" : "person")
            .frame(width: 25, height: 25).foregroundStyle(Color.accentColor)
            .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
    }

    private func codeBlock(_ language: String, _ code: String) -> some View {
        let latex = ["latex", "tex", ""].contains(language.lowercased())
        return VStack(spacing: 0) {
            HStack {
                Text(verbatim: latex ? "LaTeX" : language).lineLimit(1).font(.caption)
                Spacer()
                Button("Insert at cursor", systemImage: "text.insert") { insert(code) }
                    .help("Insert at cursor or replace selection")
                Button("Copy", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                }.help("Copy code")
            }
            .buttonStyle(.plain).labelStyle(.iconOnly).padding(8)
            Divider()
            ScrollView(.horizontal) {
                Text(latex ? LatexHighlight.highlighted(code) : AttributedString(code))
                    .font(.system(.caption, design: .monospaced)).fixedSize().padding(8)
            }
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 9))
    }
}
