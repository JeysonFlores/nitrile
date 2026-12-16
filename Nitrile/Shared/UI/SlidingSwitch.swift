import SwiftUI

struct SlidingSwitch<Option: Hashable, Segment: View>: View {
    @Binding var selection: Option
    let options: [Option]
    var accented = true
    @ViewBuilder let label: (Option) -> Segment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction

    private func segment(_ value: Option) -> some View {
        label(value)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { value in
                Button { selection = value } label: { segment(value) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
        .foregroundStyle(.secondary)
        .overlay {
            // Reveal the selected ink only where the sliding background covers it.
            HStack(spacing: 0) {
                ForEach(options, id: \.self) { segment($0) }
            }
            .foregroundStyle(accented ? Color.white : Color.primary)
            .background(accented ? Color.accentColor : Color(nsColor: .controlBackgroundColor)
                .mix(with: .primary, by: 0.07))
            .mask {
                GeometryReader { proxy in
                    let width = proxy.size.width / CGFloat(options.count)
                    let index = options.firstIndex(of: selection) ?? 0
                    let offset = direction == .leftToRight ? index : options.count - 1 - index
                    RoundedRectangle(cornerRadius: 5)
                        .frame(width: width)
                        .position(x: width * (CGFloat(offset) + 0.5), y: proxy.size.height / 2)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: index)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .frame(height: accented ? 26 : 25)
        .padding(accented ? 3 : 0)
        .background(.primary.opacity(accented ? 0.065 : 0), in: RoundedRectangle(cornerRadius: 8))
    }
}
