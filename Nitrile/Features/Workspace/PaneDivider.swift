import SwiftUI

struct PaneDivider: View {
    let vertical: Bool
    let position: CGFloat
    let label: String
    let move: (CGFloat) -> Void
    @State private var start: CGFloat?

    var body: some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(width: vertical ? 9 : nil, height: vertical ? nil : 9)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active = phase {
                            (vertical ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).set()
                        } else { NSCursor.arrow.set() }
                    }
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                        .onChanged { drag in
                            let origin = start ?? position
                            start = origin
                            move(origin + (vertical ? drag.translation.width : drag.translation.height))
                        }
                        .onEnded { _ in start = nil })
            }
            .zIndex(1)
            .accessibilityLabel(label)
            .accessibilityAdjustableAction { direction in
                move(position + (direction == .increment ? 10 : -10))
            }
    }
}
