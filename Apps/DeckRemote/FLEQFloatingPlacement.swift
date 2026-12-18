import CoreGraphics

/// Computes a non-overlapping position for Variant B's floating band panel inside the EQ curve canvas.
/// Keeps the panel inside the canvas bounds and clear of both the selected band node and its DYN handle.
enum FLEQFloatingPlacement {
    static let defaultMargin: CGFloat = 12
    static let defaultNodeClearance: CGFloat = 54
    static let defaultDynClearance: CGFloat = 38

    static func center(
        node: CGPoint,
        dynPoint: CGPoint?,
        panelSize: CGSize,
        canvasSize: CGSize,
        margin: CGFloat = defaultMargin,
        nodeClearance: CGFloat = defaultNodeClearance,
        dynClearance: CGFloat = defaultDynClearance
    ) -> CGPoint {
        guard canvasSize.width > 0, canvasSize.height > 0,
              panelSize.width > 0, panelSize.height > 0 else {
            return CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
        }

        let halfW = min(panelSize.width / 2, max(canvasSize.width / 2 - margin, 0))
        let halfH = min(panelSize.height / 2, max(canvasSize.height / 2 - margin, 0))
        let minX = margin + halfW
        let maxX = max(minX, canvasSize.width - margin - halfW)
        let minY = margin + halfH
        let maxY = max(minY, canvasSize.height - margin - halfH)

        func clampX(_ x: CGFloat) -> CGFloat { min(max(x, minX), maxX) }
        func clampY(_ y: CGFloat) -> CGFloat { min(max(y, minY), maxY) }

        let clampedNodeX = clampX(node.x)
        let clampedNodeY = clampY(node.y)
        let belowY = node.y + nodeClearance + halfH
        let aboveY = node.y - nodeClearance - halfH
        let rightX = node.x + nodeClearance + halfW
        let leftX = node.x - nodeClearance - halfW
        let oppositeX = node.x < canvasSize.width / 2 ? maxX : minX

        // Prefer directly below or above the node so the user's eye travels minimally, then sides,
        // then opposite-side corners if a dynamic handle occupies the vertical axis.
        let candidates: [CGPoint] = [
            CGPoint(x: clampedNodeX, y: belowY),
            CGPoint(x: clampedNodeX, y: aboveY),
            CGPoint(x: rightX, y: clampedNodeY),
            CGPoint(x: leftX, y: clampedNodeY),
            CGPoint(x: oppositeX, y: maxY),
            CGPoint(x: oppositeX, y: minY),
            CGPoint(x: minX, y: maxY),
            CGPoint(x: maxX, y: maxY),
            CGPoint(x: minX, y: minY),
            CGPoint(x: maxX, y: minY)
        ]

        if let match = candidates.first(where: {
            isClear(center: $0, node: node, dynPoint: dynPoint, panelSize: panelSize,
                    canvasSize: canvasSize, margin: margin,
                    nodeClearance: nodeClearance, dynClearance: dynClearance)
        }) {
            return match
        }

        // Tightest-canvas fallback: choose the clamped corner farthest from the node (and DYN handle).
        let corners = [
            CGPoint(x: minX, y: maxY),
            CGPoint(x: maxX, y: maxY),
            CGPoint(x: minX, y: minY),
            CGPoint(x: maxX, y: minY)
        ]
        return corners.max { lhs, rhs in
            score(lhs, node: node, dynPoint: dynPoint, panelSize: panelSize)
                < score(rhs, node: node, dynPoint: dynPoint, panelSize: panelSize)
        } ?? CGPoint(x: clampedNodeX, y: maxY)
    }

    /// Returns whether a floating panel centered at `center` stays inside the canvas and clear of the node
    /// and optional DYN handle. Used to hold the panel steady while scrubbing inside it unless a node approaches.
    static func isClear(
        center: CGPoint,
        node: CGPoint,
        dynPoint: CGPoint?,
        panelSize: CGSize,
        canvasSize: CGSize,
        margin: CGFloat = defaultMargin,
        nodeClearance: CGFloat = defaultNodeClearance,
        dynClearance: CGFloat = defaultDynClearance
    ) -> Bool {
        let r = rect(at: center, size: panelSize)
        guard r.minX >= margin - 0.5, r.maxX <= canvasSize.width - margin + 0.5,
              r.minY >= margin - 0.5, r.maxY <= canvasSize.height - margin + 0.5 else {
            return false
        }
        guard distance(from: node, to: r) >= nodeClearance - 10 else { return false }
        if let dynPoint, distance(from: dynPoint, to: r) < dynClearance - 8 {
            return false
        }
        return true
    }

    private static func rect(at c: CGPoint, size: CGSize) -> CGRect {
        CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
    }

    private static func distance(from point: CGPoint, to r: CGRect) -> CGFloat {
        let dx = max(r.minX - point.x, 0, point.x - r.maxX)
        let dy = max(r.minY - point.y, 0, point.y - r.maxY)
        return hypot(dx, dy)
    }

    private static func score(_ c: CGPoint, node: CGPoint, dynPoint: CGPoint?, panelSize: CGSize) -> CGFloat {
        let r = rect(at: c, size: panelSize)
        let dNode = distance(from: node, to: r)
        guard let dynPoint else { return dNode }
        return min(dNode, distance(from: dynPoint, to: r))
    }
}
