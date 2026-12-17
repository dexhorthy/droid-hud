import Foundation

/// Where each part of `droidhud top` goes for a terminal size. Pure, so tests can check every size.
public struct TopLayout: Hashable, Sendable {
    public enum Size: String, Sendable { case wide, medium, narrow, tiny }

    public var size: Size
    public var header: Rect
    public var footer: Rect
    public var panes: [TopPane: Rect] = [:]
    public var activity: Rect?
    public var credits: Rect?
    public var detail: Rect?
    /// In medium layouts the activity sparkline sits on one line under the header.
    public var sparkStrip: Rect?

    public static let minWidth = 40
    public static let minHeight = 12

    public static func compute(width: Int, height: Int, needsCount: Int = 0, workstreamCount: Int = 0,
                               zoomed: TopPane? = nil) -> TopLayout {
        let header = Rect(x: 0, y: 0, width: width, height: 1)
        let footer = Rect(x: 0, y: height - 1, width: width, height: 1)
        let size: Size = (width < minWidth || height < minHeight) ? .tiny
            : (width >= 118 && height >= 28) ? .wide : (width >= 76 && height >= 20) ? .medium : .narrow
        var l = TopLayout(size: size, header: header, footer: footer)
        guard size != .tiny else { return l }

        var bodyTop = 1
        var bodyBottom = height - 1
        if size != .narrow {
            let detailHeight = height >= 36 ? 6 : 5
            l.detail = Rect(x: 0, y: bodyBottom - detailHeight, width: width, height: detailHeight)
            bodyBottom -= detailHeight
        }
        if size == .medium {
            l.sparkStrip = Rect(x: 0, y: 1, width: width, height: 1)
            bodyTop += 1
        }
        let body = Rect(x: 0, y: bodyTop, width: width, height: bodyBottom - bodyTop)

        if let z = zoomed {
            l.panes[z] = body
            return l
        }

        func needsHeight(_ available: Int) -> Int {
            let wanted = needsCount == 0 ? 3 : needsCount * 2 + 2
            return min(max(3, wanted), max(3, available * 2 / 5))
        }

        switch size {
        case .wide:
            let leftWidth = max(60, Int(Double(width) * 0.62))
            let left = Rect(x: 0, y: body.y, width: leftWidth, height: body.height)
            let right = Rect(x: leftWidth, y: body.y, width: width - leftWidth, height: body.height)
            let nh = needsHeight(left.height)
            l.panes[.needs] = Rect(x: left.x, y: left.y, width: left.width, height: nh)
            l.panes[.droids] = Rect(x: left.x, y: left.y + nh, width: left.width, height: left.height - nh)

            var y = right.y
            var remaining = right.height
            let activityHeight = remaining >= 30 ? 9 : 7
            if remaining - activityHeight >= 12 {
                l.activity = Rect(x: right.x, y: y, width: right.width, height: activityHeight)
                y += activityHeight; remaining -= activityHeight
            }
            let creditsHeight = 7
            if remaining - creditsHeight >= 10 {
                l.credits = Rect(x: right.x, y: y, width: right.width, height: creditsHeight)
                y += creditsHeight; remaining -= creditsHeight
            }
            let wsWanted = max(4, workstreamCount * 2 + 2)
            let wsHeight = min(wsWanted, max(4, remaining - 5))
            l.panes[.workstreams] = Rect(x: right.x, y: y, width: right.width, height: wsHeight)
            l.panes[.events] = Rect(x: right.x, y: y + wsHeight, width: right.width, height: remaining - wsHeight)

        case .medium:
            let bottomHeight = body.height >= 22 ? 8 : 0
            let top = Rect(x: 0, y: body.y, width: width, height: body.height - bottomHeight)
            let nh = needsHeight(top.height)
            l.panes[.needs] = Rect(x: 0, y: top.y, width: width, height: nh)
            l.panes[.droids] = Rect(x: 0, y: top.y + nh, width: width, height: top.height - nh)
            if bottomHeight > 0 {
                let half = width / 2
                let y = top.maxY
                l.panes[.workstreams] = Rect(x: 0, y: y, width: half, height: bottomHeight)
                l.panes[.events] = Rect(x: half, y: y, width: width - half, height: bottomHeight)
            }

        case .narrow:
            let nh = needsHeight(body.height)
            l.panes[.needs] = Rect(x: 0, y: body.y, width: width, height: nh)
            l.panes[.droids] = Rect(x: 0, y: body.y + nh, width: width, height: body.height - nh)

        case .tiny:
            break
        }
        return l
    }

    /// Every rect that gets drawn, for overlap checks.
    public var allRects: [Rect] {
        [header, footer] + Array(panes.values) + [activity, credits, detail, sparkStrip].compactMap { $0 }
    }
}
