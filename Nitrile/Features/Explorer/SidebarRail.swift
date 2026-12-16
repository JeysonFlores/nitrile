import SwiftUI

struct SidebarRail: View {
    @Binding var tab: SidebarTab
    let readOnly: Bool
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 6) {
            ForEach(SidebarTab.options(readOnly: readOnly), id: \.self) { item in
                Button { tab = item } label: {
                    icon(item)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(tab == item ? Color.accentColor : .secondary)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                        .background {
                            if tab == item {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Color.accentColor.opacity(0.16))
                                    .matchedGeometryEffect(id: "tab", in: highlight)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6).padding(.top, 12)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: tab)
    }

    @ViewBuilder private func icon(_ item: SidebarTab) -> some View {
        switch item {
        case .files: Image(systemName: "folder").accessibilityLabel("Project files").help("Project files")
        case .formulas: Image(systemName: "function").accessibilityLabel("Formulas and snippets").help("Formulas and snippets")
        case .history: BranchIcon().accessibilityLabel("Version History").help("Version History")
        case .agent: Image(systemName: "sparkles").accessibilityLabel("Agent").help("Agent")
        }
    }
}
