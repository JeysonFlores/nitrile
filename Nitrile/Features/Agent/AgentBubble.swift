import SwiftUI

struct AgentBubble: View, Equatable {
    let message: ChatMessage
    var streaming = false
    @State private var rendering: BubbleRendering?
    let insert: (String) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.message == rhs.message && lhs.streaming == rhs.streaming
    }

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            if message.assistant { avatar }
            VStack(alignment: message.assistant ? .leading : .trailing, spacing: 5) {
                VStack(alignment: .leading, spacing: 8) {
                    if message.attached {
                        Label("Editor source", systemImage: "paperclip").font(.caption).foregroundStyle(.secondary)
                    }
                    if let rendering, !streaming {
                        ForEach(rendering.parts.indices, id: \.self) { index in
                            switch rendering.parts[index] {
                            case .prose(let text):
                                Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
                            case .code(let language, let code):
                                codeBlock(language, code, rendering.highlighted[index])
                            }
                        }
                    } else {
                        Text(verbatim: message.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .textSelection(.enabled).padding(10)
                .background(message.assistant ? Color.primary.opacity(0.05) : Color.accentColor.opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 15))
                if message.date.timeIntervalSince1970 > 0 {
                    Text(message.date, style: .time).font(.caption2).foregroundStyle(.secondary)
                }
            }
            if !message.assistant { avatar }
        }
        .frame(maxWidth: .infinity, alignment: message.assistant ? .leading : .trailing)
        .task(id: streaming ? nil : message.text) {
            guard !streaming else { return }
            let result = await BubbleCache.shared.render(message)
            if !Task.isCancelled { rendering = result }
        }
    }

    private var avatar: some View {
        Image(systemName: message.assistant ? "sparkle" : "person")
            .frame(width: 25, height: 25).foregroundStyle(Color.accentColor)
            .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
    }

    private func codeBlock(_ language: String, _ code: String, _ highlighted: AttributedString?) -> some View {
        return VStack(spacing: 0) {
            HStack {
                Text(verbatim: highlighted != nil ? "LaTeX" : language).lineLimit(1).font(.caption)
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
                Text(highlighted ?? AttributedString(code))
                    .font(.system(.caption, design: .monospaced)).fixedSize().padding(8)
            }
        }
        .background(.background, in: RoundedRectangle(cornerRadius: 9))
    }
}

private final class BubbleRendering: Sendable {
    let source: String
    let parts: [ChatPart]
    let highlighted: [Int: AttributedString]

    init(_ source: String) {
        self.source = source
        parts = ChatPart.parse(source)
        var colors = [Int: AttributedString]()
        for (index, part) in parts.enumerated() {
            if case .code(let language, let code) = part, ["latex", "tex", ""].contains(language.lowercased()) {
                colors[index] = LatexHighlight.highlighted(code)
            }
        }
        highlighted = colors
    }
}

private actor BubbleCache {
    static let shared = BubbleCache()
    private let cache = NSCache<NSUUID, BubbleRendering>()

    init() {
        cache.countLimit = TranscriptPage.window
        cache.totalCostLimit = 8 * 1024 * 1024
    }

    func render(_ message: ChatMessage) -> BubbleRendering? {
        guard !Task.isCancelled else { return nil }
        let key = message.id as NSUUID
        if let result = cache.object(forKey: key), result.source == message.text { return result }
        let result = BubbleRendering(message.text)
        cache.setObject(result, forKey: key, cost: message.text.utf8.count)
        return result
    }
}
