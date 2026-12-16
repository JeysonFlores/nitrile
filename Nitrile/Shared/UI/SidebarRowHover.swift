import SwiftUI

struct SidebarRowHover: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(scheme == .dark ? 0.18 : 0.09))
                    .opacity(hovered ? 1 : 0)
                    .animation(.easeOut(duration: 0.12), value: hovered)
            }
            .onHover { hovered = $0 }
    }
}
