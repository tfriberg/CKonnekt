import AppKit
import SwiftUI

/// The line between two columns that can be dragged.
///
/// The line is thin and the area around it is wider, so it is easy to take
/// hold of. Dragging it gives the column on the left more room or less.
struct SplitDivider: View {
    /// The name of the space the two columns are measured in.
    ///
    /// The space belongs to the two columns and not to the line between
    /// them, so the place of the pointer does not move when the line is
    /// dragged.
    let space: String
    /// The width the column on the left has now.
    let leadingWidth: CGFloat
    /// What happens when the line is moved.
    let onMove: (CGFloat) -> Void
    /// How far from the edge of the column the line was taken hold of.
    @State private var grabOffset: CGFloat?
    /// Whether the pointer is on the line.
    @State private var isHovering = false

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: 1)
            .frame(width: Self.hitWidth)
            .background(Color.clear)
            .contentShape(Rectangle())
            .onHover { inside in
                guard inside != isHovering else { return }
                isHovering = inside
                if inside {
                    NSCursor.resizeLeftRight.push()
                } else {
                    NSCursor.pop()
                }
            }
            .onDisappear {
                guard isHovering else { return }
                isHovering = false
                NSCursor.pop()
            }
            .gesture(
                DragGesture(
                    minimumDistance: 1,
                    coordinateSpace: .named(space)
                )
                    .onChanged { value in
                        // The place of the pointer is measured in the space
                        // of the two columns, which does not move when the
                        // line is dragged. The line therefore stays under
                        // the pointer, and the column follows it exactly.
                        let offset = grabOffset ?? (value.startLocation.x - leadingWidth)
                        if grabOffset == nil { grabOffset = offset }
                        onMove(value.location.x - offset)
                    }
                    .onEnded { _ in grabOffset = nil }
            )
    }

    /// The area around the line that can be taken hold of.
    static let hitWidth: CGFloat = 8
}
