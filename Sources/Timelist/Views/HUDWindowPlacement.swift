import Foundation

/// A user-selected anchor, independent of the current presentation's size.
/// Screen clamping is a display adjustment and never changes this anchor.
struct HUDWindowPlacement {
    var center: CGPoint

    func frame(for size: CGSize, position: HUDPosition, visibleFrame: CGRect) -> CGRect {
        let available = visibleFrame.insetBy(dx: 8, dy: 8)
        var x = center.x - size.width / 2
        var y = center.y - size.height / 2

        switch position {
        case .free: break
        case .topCenter:
            x = available.midX - size.width / 2
            y = available.maxY - size.height
        case .topRight:
            x = available.maxX - size.width
            y = available.maxY - size.height
        case .topLeft:
            x = available.minX
            y = available.maxY - size.height
        case .bottomCenter:
            x = available.midX - size.width / 2
            y = available.minY
        case .bottomRight:
            x = available.maxX - size.width
            y = available.minY
        case .bottomLeft:
            x = available.minX
            y = available.minY
        case .centerLeft:
            x = available.minX
            y = available.midY - size.height / 2
        case .centerRight:
            x = available.maxX - size.width
            y = available.midY - size.height / 2
        }

        x = size.width <= available.width
            ? min(max(x, available.minX), available.maxX - size.width)
            : available.midX - size.width / 2
        y = size.height <= available.height
            ? min(max(y, available.minY), available.maxY - size.height)
            : available.midY - size.height / 2
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    mutating func userDragged(from initialFrame: CGRect, to finalFrame: CGRect, position: HUDPosition) {
        if position != .free {
            center = CGPoint(x: initialFrame.midX, y: initialFrame.midY)
        }
        center.x += finalFrame.minX - initialFrame.minX
        center.y += finalFrame.minY - initialFrame.minY
    }
}
