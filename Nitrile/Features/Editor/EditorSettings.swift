import SwiftUI

enum EditorFont {
    static let key = "editor.fontSize"
    static let familyKey = "editor.fontFamily"
    static let defaultSize = 12

    @MainActor
    static func resolve(family: String, size: Int) -> NSFont {
        if !family.isEmpty, let font = NSFontManager.shared.font(
            withFamily: family, traits: [], weight: 5, size: CGFloat(size)
        ) { return font }
        return .monospacedSystemFont(ofSize: CGFloat(size), weight: .regular)
    }

    static let sizes = 8...48
}

struct EditorSettings: View {
    @AppStorage(EditorFont.familyKey) private var family = ""
    @AppStorage(EditorFont.key) private var size = EditorFont.defaultSize

    var body: some View {
        Form {
            Picker("Font", selection: $family) {
                Text("System Monospaced").tag("")
                Divider()
                ForEach(NSFontManager.shared.availableFontFamilies.sorted {
                    $0.localizedStandardCompare($1) == .orderedAscending
                }, id: \.self) { name in
                    Text(name).tag(name)
                }
            }
            .pickerStyle(.menu)
            LabeledContent("Font size") {
                Stepper("\(size) pt", value: $size, in: EditorFont.sizes)
                    .monospacedDigit().fixedSize()
            }
            Text(verbatim: #"\section{A}"#)
                .font(Font(EditorFont.resolve(family: family, size: size)))
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            Button("Reset to \(EditorFont.defaultSize) pt") { size = EditorFont.defaultSize }
                .disabled(size == EditorFont.defaultSize)
        }
        .formStyle(.grouped)
    }
}
