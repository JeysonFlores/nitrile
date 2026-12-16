import SwiftUI

struct AgentPanel: View {
    @Bindable var chat: ChatModel
    let source: () -> String
    let insert: (String) -> Void
    @State private var followReplies = true
    @State private var pendingAnchor: UUID?
    @State private var anchorAtTop = true
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 12) {
            header
            if chat.messages.isEmpty && chat.syncing {
                Spacer()
                ProgressView("Loading conversation…").controlSize(.small)
                Spacer()
            } else if chat.messages.isEmpty && chat.failure == nil {
                Spacer()
                Image(systemName: "sparkles").font(.largeTitle).foregroundStyle(Color.accentColor)
                Text(chat.session == nil ? "How can I help with your LaTeX?" : "Send a message to resume this conversation.")
                    .multilineTextAlignment(.center)
                Text("Uses the signed-in CLI in this project. It can read files, edit them and run commands. Save your work first.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer()
            } else {
                transcript
            }
            if let detail = chat.permission {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Permission requested").bold()
                    ScrollView { Text(verbatim: detail).textSelection(.enabled) }.frame(maxHeight: 96)
                    HStack {
                        Button("Deny") { chat.answer(false) }
                        Button("Allow once") { chat.answer(true) }
                    }
                }.padding(10).background(.background, in: RoundedRectangle(cornerRadius: 10))
            }
            composer
        }
        .padding(12)
        .confirmationDialog("Start a new chat?", isPresented: $confirmClear) {
            Button("New Chat", role: .destructive) { chat.clear() }
        } message: {
            Text("This removes the current provider’s project link and local chat display. The CLI may retain its history.")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkle").font(.title).foregroundStyle(Color.accentColor)
            Text("Agent").font(.headline)
            Spacer(minLength: 0)
            Picker("Provider", selection: Binding(get: { chat.provider }, set: { chat.openProvider($0) })) {
                ForEach(AgentProvider.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
            }
            .labelsHidden().frame(width: 117).disabled(chat.busy)
            Menu {
                Button("New Chat") { confirmClear = true }.disabled(!chat.ready)
                Button("Reload Chat") { chat.reload() }
            } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .disabled(chat.busy).accessibilityLabel("Agent options")
        }
    }

    private func page(_ direction: ChatModel.Direction) {
        guard !chat.busy, !chat.paging else { return }
        let older = direction == .older
        pendingAnchor = older ? chat.messages.first?.id : chat.messages.last?.id
        anchorAtTop = older
        followReplies = false
        Task {
            await chat.load(direction)
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 16) {
                    if chat.hasOlder && !chat.busy {
                        Button("Load older messages") { page(.older) }
                            .buttonStyle(.link).disabled(chat.paging)
                    }
                    ForEach(chat.messages) { message in
                        AgentBubble(message: message, streaming: chat.streamingID == message.id, insert: insert)
                            .equatable()
                    }
                    if chat.hasNewer {
                        Button("Load newer messages") { page(.newer) }
                            .buttonStyle(.link).disabled(chat.paging)
                    }
                    if chat.busy {
                        HStack { ProgressView().controlSize(.small); Text(verbatim: chat.activity).lineLimit(2); Spacer() }
                    }
                    if let failure = chat.failure {
                        Text(verbatim: failure).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .onChange(of: chat.messages.first?.id) {
                guard !chat.paging, let id = pendingAnchor else { return }
                pendingAnchor = nil
                proxy.scrollTo(id, anchor: anchorAtTop ? .top : .bottom)
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, _ in
                if followReplies && !chat.hasNewer && !chat.paging { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onScrollGeometryChange(for: Int.self) { geometry in
                if geometry.contentSize.height <= geometry.containerSize.height { return 0 }
                if geometry.visibleRect.minY <= 1 { return -1 }
                if geometry.visibleRect.maxY >= geometry.contentSize.height - 1 { return 1 }
                return 0
            } action: { old, edge in
                if old == 0 && edge == -1 && chat.hasOlder { page(.older) }
                if old == 0 && edge == 1 && chat.hasNewer { page(.newer) }
            }
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting { followReplies = false }
                if phase == .idle {
                    let geometry = context.geometry
                    followReplies = geometry.visibleRect.maxY >= geometry.contentSize.height - 40
                }
            }
            .onChange(of: chat.jumpToEnd) {
                followReplies = true
                proxy.scrollTo("end", anchor: .bottom)
            }
            .onChange(of: chat.busy) {
                if chat.busy { followReplies = true }
                if followReplies { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: chat.messages.last?.text.utf8.count) {
                if chat.busy && followReplies { proxy.scrollTo("end", anchor: .bottom) }
            }
            if chat.hasNewer {
                Button("Jump to latest") { Task { await chat.load(.latest) } }
                    .buttonStyle(.link).disabled(chat.paging)
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let attachment = chat.attachment {
                HStack {
                    Text("Source attached (\(attachment.count) characters)").font(.caption)
                    Spacer()
                    Button("Remove", systemImage: "xmark.circle") { chat.attachment = nil }.labelStyle(.iconOnly)
                }
            }
            HStack(spacing: 8) {
                Menu {
                    Button("Attach current editor source") { chat.attachment = source() }
                } label: { Image(systemName: "plus") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Attach source").disabled(chat.busy || !chat.ready)
                TextField("Message Agent…", text: $chat.draft, axis: .vertical)
                    .lineLimit(1...6).textFieldStyle(.plain).onSubmit { chat.send() }
                    .disabled(chat.busy || !chat.ready)
                Button {
                    if chat.busy { chat.stop() } else { chat.send() }
                } label: {
                    Image(systemName: chat.busy ? "stop.fill" : "arrow.up")
                        .foregroundStyle(.white).frame(width: 28, height: 28)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(!chat.busy && (chat.paging || !chat.ready || chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .accessibilityLabel(chat.busy ? "Stop" : "Send")
            }
        }
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.quaternary))
    }
}
