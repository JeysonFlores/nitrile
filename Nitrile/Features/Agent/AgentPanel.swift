import SwiftUI

struct AgentPanel: View {
    @Bindable var chat: ChatModel
    let source: () -> String
    let insert: (String) -> Void
    @State private var confirmClear = false

    var body: some View {
        VStack(spacing: 12) {
            header
            if chat.messages.isEmpty && chat.failure == nil {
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

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 16) {
                    ForEach(chat.messages) { message in
                        AgentBubble(message: message, insert: insert)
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
            .onChange(of: chat.busy) { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.messages.count) { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.messages.last?.text.utf8.count, initial: true) { proxy.scrollTo("end", anchor: .bottom) }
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
                .disabled(!chat.busy && (!chat.ready || chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                .accessibilityLabel(chat.busy ? "Stop" : "Send")
            }
        }
        .padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(.quaternary))
    }
}
