import SwiftUI
import AppKit
private let ink = NSColor.labelColor
private let quiet = NSColor.secondaryLabelColor
let pine = NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed:0.42,green:0.82,blue:0.66,alpha:1) : NSColor(srgbRed:0.10,green:0.39,blue:0.29,alpha:1)
}
let copper = NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed:0.97,green:0.66,blue:0.35,alpha:1) : NSColor(srgbRed:0.61,green:0.31,blue:0.10,alpha:1)
}
private func text(_ s:String,_ rect:CGRect,_ font:NSFont,_ color:NSColor) {
    let p=NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
    (s as NSString).draw(in:rect,withAttributes:[.font:font,.foregroundColor:color,.paragraphStyle:p])
}
private func line(_ a:CGPoint,_ b:CGPoint,_ c:NSColor,_ width:CGFloat=1,dashed:Bool=false) {
    let p=NSBezierPath(); p.move(to:a);p.line(to:b);p.lineWidth=width
    if dashed {p.setLineDash([3,4],count:2,phase:0)}; c.setStroke();p.stroke()
}
// Both ends of the date range use the same small inset.
struct TimeScale {
    let cardWidth: CGFloat
    let leading: CGFloat = 12
    let length: CGFloat
    let start, span: Double

    init(model: Timeline, width: CGFloat) {
        cardWidth = min(178, max(146, width * 0.16))
        length = max(1, width - 2 * leading)
        start = model.start
        span = model.span
    }
    func x(_ day: Double) -> CGFloat { leading + (day - start) * length / span }
    func fraction(at x: CGFloat) -> Double { min(1, max(0, (x - leading) / length)) }
}

struct ReleaseGroup {
    let firstDay, lastDay: Double
    let editions: [Release]
    let above: Bool
}

// Cache calendar groupings across pan and zoom. Ordinals always use the full catalog.
struct TreeIndex {

    let dates, weeks, months, years: [[ReleaseGroup]]
    init(_ releases: [Release]) {
        let sorted = releases.sorted { ($0.date,$0.gen,$0.original) < ($1.date,$1.gen,$1.original) }
        let ordinals = Dictionary(uniqueKeysWithValues:
            Set(sorted.map(\.date)).sorted().enumerated().map { ($0.element,$0.offset) })
        func grouped(_ length: Int) -> [[ReleaseGroup]] {
            (0...2).map { gen in
                let rows = sorted.filter { gen == 0 || $0.gen == gen }
                let buckets = Dictionary(grouping:rows) { item in
                    let period = length == 0 ? String(Int(floor((item.day - 4) / 7))) : String(item.date.prefix(length))
                    return period + (item.day > asOf ? "+" : "-")
                }
                return buckets.keys.map { key in
                    let items = buckets[key]!
                    let first = items[0]
                    let ordinal: Int
                    switch length {
                    case 4: ordinal = Int(first.date.prefix(4))!
                    case 7: ordinal = Int(first.date.dropFirst(5).prefix(2))!
                    case 0: ordinal = Int(floor((first.day - 4) / 7))
                    default: ordinal = ordinals[first.date]!
                    }
                    return ReleaseGroup(firstDay:first.day,lastDay:items[items.count-1].day,
                                        editions:items,above:ordinal.isMultiple(of:2))
                }.sorted { $0.firstDay < $1.firstDay }
            }
        }
        dates = grouped(10)
        weeks = grouped(0)
        months = grouped(7)
        years = grouped(4)
    }
}

struct DayBranch {
    let dateX: CGFloat
    let left: CGFloat
    let above: Bool
    var firstRow: Int
    let editions: [Release]
    let grouped: Bool
    var count: Int { grouped ? 1 : editions.count }
}

struct BranchLayout {
    let branches: [DayBranch]
    let scale: TimeScale
    let cardHeight: CGFloat
    let rowHeight: CGFloat
    let height: CGFloat
    let axis: CGFloat
    let viewportAxis: CGFloat

    init(model: Timeline, width: CGFloat, viewport: CGFloat, index supplied: TreeIndex? = nil) {
        let scale = TimeScale(model:model,width:width)
        self.scale = scale
        // At overview scale one month has less room than a single label.
        let monthly = 30 * scale.length / model.span < scale.cardWidth * 0.85
        let index = supplied ?? model.index
        let dense = index.dates[model.generation].count > 30
        let daysPerCard = model.span * scale.cardWidth / scale.length
        let buckets = dense && daysPerCard > 95 ? index.years :
            monthly ? index.months : dense && daysPerCard > 4 ? index.weeks : index.dates
        let groups = buckets[model.generation]
        var nearFirst: [DayBranch] = []
        var farFirst: [DayBranch] = []
        var leftmostCard: [Bool: CGFloat] = [:]
        var nextDate: [Bool: CGFloat] = [:]
        for group in groups.reversed() {
            if group.lastDay < model.start { break }
            guard group.firstDay <= model.start + model.span else { continue }
            let dateX = scale.x(max(group.firstDay, model.start))
            let above = group.above
            var left = min(dateX + 9, width - scale.cardWidth - 6)
            // If a later card covers this date, put this group closer to the axis
            // and leave the next date's vertical stem clear at the card's far edge.
            let covered = (leftmostCard[above] ?? .infinity) <= dateX + 2
            if covered, let next = nextDate[above] {
                let gap = min(5, (next - dateX) / 2)
                left = max(6, min(left, next - gap - scale.cardWidth))
            }
            let branch = DayBranch(dateX:dateX,left:left,above:above,firstRow:0,
                                   editions:group.editions,grouped:group.editions.count > 1 && (monthly || (dense && (daysPerCard > 4 || group.editions.count > 3))))
            if covered { nearFirst.append(branch) } else { farFirst.append(branch) }
            leftmostCard[above] = min(leftmostCard[above] ?? .infinity, left)
            nextDate[above] = dateX
        }

        var lanes: [Bool: [[ClosedRange<CGFloat>]]] = [:]
        var placed: [DayBranch] = []
        for var branch in nearFirst.reversed() + farFirst {
            let range = (min(branch.dateX,branch.left) - 3)...(branch.left + scale.cardWidth + 3)
            var rows = lanes[branch.above] ?? []
            // A label spanning a previously placed stem belongs beyond its outermost card.
            var row = 0
            for previous in placed where previous.above == branch.above && range.contains(previous.dateX) {
                row = max(row, previous.firstRow + previous.count)
            }
            while let blocked = (row..<(row+branch.count)).first(where: { level in
                level < rows.count && rows[level].contains { $0.overlaps(range) }
            }) { row = blocked + 1 }
            while rows.count < row + branch.count { rows.append([]) }
            for level in row..<(row+branch.count) { rows[level].append(range) }
            branch.firstRow = row
            placed.append(branch)
            lanes[branch.above] = rows
        }
        branches = placed.sorted { $0.dateX < $1.dateX }
        let upperCount = lanes[true]?.count ?? 0
        let lowerCount = lanes[false]?.count ?? 0
        // The axis has one resting position on screen. Fit dense rows in their
        // own half first; exceptionally large stacks can still scroll vertically.
        viewportAxis = (viewport + 24) / 2
        let preferred = CGFloat(monthly ? 39 : 48)
        let upperPitch = (viewportAxis - 28 - 13 + 4) / CGFloat(max(1,upperCount))
        let lowerPitch = (viewport - viewportAxis - 5 - 13 + 4) / CGFloat(max(1,lowerCount))
        rowHeight = max(36, min(preferred + 4, floor(upperPitch), floor(lowerPitch)))
        cardHeight = rowHeight - 4
        axis = max(viewportAxis, CGFloat(upperCount) * rowHeight + 37)
        height = axis + max(viewport - viewportAxis, CGFloat(lowerCount) * rowHeight + 14)
    }

    func rect(for branch: DayBranch, index: Int) -> CGRect {
        let distance = 13 + CGFloat(branch.firstRow + index) * rowHeight
        return CGRect(x:branch.left, y:branch.above ? axis-distance-cardHeight : axis+distance,
                      width:scale.cardWidth,height:cardHeight)
    }
}
// Calendar-aligned ticks are shared by frames while panning through the same date range.
private var rulerCache: [Int: (Int, Int, [Int])] = [:]
private func rulerDays(step: Int) -> [Int] {
    let lower = Int(floor(minDay)), upper = Int(ceil(maxDay))
    if let cached = rulerCache[step], cached.0 == lower, cached.1 == upper { return cached.2 }
    let days = (lower...upper).filter { day in
        if step < 30 { return (day - (step >= 7 ? 4 : 0)) % step == 0 }
        let date = stamp(Double(day))
        guard date.hasSuffix("-01"), let month = Int(date.dropFirst(5).prefix(2)) else { return false }
        let months = step == 365 ? 12 : step / 30
        return (month - 1) % months == 0
    }
    rulerCache[step] = (lower, upper, days)
    return days
}
struct Track: NSViewRepresentable {
    @ObservedObject var model: Timeline
    let cover: (Release) -> NSImage?
    func makeNSView(context: Context) -> TimelineScroll {
        TimelineScroll(model:model)
    }
    func updateNSView(_ view:TimelineScroll, context:Context) {
        view.track.cover = cover
        view.refresh()
    }
}

final class TimelineScroll: NSScrollView {
    fileprivate let track: TrackView
    init(model: Timeline) {
        track = TrackView(model)
        super.init(frame:.zero)
        hasVerticalScroller = true
        verticalScrollElasticity = .none
        autohidesScrollers = true
        scrollerStyle = .overlay
        drawsBackground = false
        documentView = track
    }
    required init?(coder:NSCoder){fatalError()}
    override func layout() { super.layout(); refresh() }
    func refresh() {
        let viewport = contentView.bounds.size
        guard viewport.width > 0, viewport.height > 0 else {return}
        let geometry = BranchLayout(model:track.model, width:viewport.width, viewport:viewport.height)
        let size = CGSize(width:viewport.width, height:geometry.height)
        if track.frame.size != size || track.geometry?.axis != geometry.axis || track.geometry?.viewportAxis != geometry.viewportAxis {
            track.setFrameSize(size)
            contentView.scroll(to:CGPoint(x:0,y:geometry.axis - geometry.viewportAxis))
            reflectScrolledClipView(contentView)
        }
        track.geometry = geometry
        track.needsDisplay = true
    }
}

final class TrackView:NSView {
    let model: Timeline
    fileprivate var cover: (Release) -> NSImage? = { _ in nil }
    var geometry: BranchLayout?
    private var targets: [(CGRect, [Release])] = []
    private var down:CGPoint?, initial=0.0, dragged=false
    override var isFlipped:Bool {true}
    override var acceptsFirstResponder:Bool {true}
    init(_ model:Timeline){self.model=model;super.init(frame:.zero);setAccessibilityLabel("发售时间轴");setAccessibilityRole(.group)}
    required init?(coder:NSCoder){fatalError()}
    override func resetCursorRects(){addCursorRect(bounds,cursor:.openHand)}
    override func draw(_ dirtyRect:NSRect){
        guard let geometry else {return}
        let scale = geometry.scale, w=bounds.width, h=bounds.height, axis=geometry.axis, today=scale.x(asOf)
        guard w>0,h>0 else{return}
        NSColor.textBackgroundColor.setFill();bounds.fill()
        let rulerTop = visibleRect.minY
        let split = asOf < model.start ? 0 : asOf > model.start+model.span ? w : today
        copper.withAlphaComponent(0.07).setFill()
        CGRect(x:split,y:0,width:w-split,height:h).fill()
        let step = [1,2,7,14,30,90,180].first{Double($0)*scale.length/model.span >= 80} ?? 365
        for day in rulerDays(step:step) where Double(day) >= model.start && Double(day) <= model.start+model.span {
            let s = stamp(Double(day)), x = scale.x(Double(day))
            let label = step>=30 ? String(s.prefix(7)).replacingOccurrences(of:"-",with:".") : String(s.suffix(5)).replacingOccurrences(of:"-",with:"/")
            line(.init(x:x,y:rulerTop+30),.init(x:x,y:h),quiet.withAlphaComponent(0.13),dashed:true)
            if (model.start...model.start+model.span).contains(asOf), x+5 < today+49, x+5+CGFloat(label.count)*7 > today-44 {continue}
            let labelWidth = ceil(CGFloat(label.count) * 7.2)
            text(label,.init(x:max(3,min(x+5,w-labelWidth-3)),y:rulerTop+9,width:labelWidth+2,height:16),.monospacedDigitSystemFont(ofSize:11,weight:.medium),quiet)
        }
        let axisEnd = scale.leading + scale.length
        let axisSplit = min(axisEnd,max(scale.leading,split))
        line(.init(x:scale.leading,y:axis),.init(x:axisSplit,y:axis),pine,1.8)
        line(.init(x:axisSplit,y:axis),.init(x:axisEnd,y:axis),copper,1.8,dashed:true)
        if (model.start...model.start+model.span).contains(asOf) {
            line(.init(x:today,y:rulerTop+28),.init(x:today,y:h),ink.withAlphaComponent(0.37),1,dashed:true)
            let rect=CGRect(x:min(w-96,max(3,today-44)),y:rulerTop+5,width:92,height:22)
            ink.setFill();NSBezierPath(roundedRect:rect,xRadius:5,yRadius:5).fill()
            text(model.todayLabel,rect.insetBy(dx:9,dy:3),.systemFont(ofSize:11,weight:.semibold),.textBackgroundColor)
        }

        targets = []
        let cardRects = geometry.branches.flatMap { branch in
            (0..<branch.count).map { geometry.rect(for:branch,index:$0).insetBy(dx:-2,dy:-1) }
        }
        var lastDateRight: CGFloat = -100
        for branch in geometry.branches {
            let color = branch.editions[0].day > asOf ? copper : pine
            let outerCard = geometry.rect(for:branch,index:branch.count - 1)
            let endY = outerCard.midY
            line(.init(x:branch.dateX,y:axis), .init(x:branch.dateX,y:endY),
                 color.withAlphaComponent(0.70),1.5)
            let dot = NSBezierPath(ovalIn:CGRect(x:branch.dateX-4,y:axis-4,width:8,height:8))
            (branch.editions[0].day > asOf ? NSColor.white : color).setFill()
            dot.fill(); color.setStroke(); dot.lineWidth=1.5; dot.stroke()
            let dateLabel = branch.grouped ? model.period(branch.editions) : String(branch.editions[0].date.suffix(5))
            let labelWidth: CGFloat = branch.grouped ? 58 : 40
            let y = branch.above ? axis+3 : axis-18
            for start in [branch.dateX-labelWidth/2, branch.dateX-labelWidth-5, branch.dateX+5] {
                let box = CGRect(x:max(3,min(w-labelWidth-3,start)),y:y,width:labelWidth,height:15)
                guard box.minX > lastDateRight+3, !cardRects.contains(where: { $0.intersects(box) }) else { continue }
                text(dateLabel,box,.monospacedDigitSystemFont(ofSize:12,weight:.semibold),color)
                lastDateRight = box.maxX
                break
            }
        }
        for branch in geometry.branches {
            for index in 0..<branch.count {
                let item = branch.editions[index]
                let r = geometry.rect(for:branch,index:index)
                let c = item.day > asOf ? copper : pine
                if branch.dateX < r.minX {
                    line(.init(x:branch.dateX,y:r.midY), .init(x:r.minX,y:r.midY), c, 1.4)
                    let joint=NSBezierPath(ovalIn:CGRect(x:branch.dateX-2,y:r.midY-2,width:4,height:4))
                    c.setFill(); joint.fill()
                }
                let shape = NSBezierPath(roundedRect:r,xRadius:8,yRadius:8)
                NSColor.controlBackgroundColor.setFill();shape.fill()
                let active = branch.grouped ? model.active.map { branch.editions.contains($0) } ?? false : model.active == item
                (active ? c : NSColor(white:0.84,alpha:1)).setStroke()
                shape.lineWidth = active ? 1.8 : 1; shape.stroke()
                let art = CGRect(x:r.minX+7,y:r.minY+4,width:31,height:r.height-8)
                let tile = NSBezierPath(roundedRect:art,xRadius:4,yRadius:4)
                c.withAlphaComponent(0.12).setFill(); tile.fill()
                NSGraphicsContext.saveGraphicsState();tile.addClip()
                if branch.grouped {
                    let digits = String(branch.editions.count)
                    let font = NSFont.monospacedDigitSystemFont(ofSize: digits.count > 2 ? 12 : 16,weight:.bold)
                    let size = (digits as NSString).size(withAttributes:[.font:font])
                    let label = CGRect(x:art.midX-ceil(size.width)/2,y:art.midY-ceil(size.height)/2,
                                       width:ceil(size.width)+1,height:ceil(size.height)+1)
                    text(digits,label,font,c)
                } else if let img=cover(item) {
                    img.draw(in:art,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
                } else if let icon=NSImage(systemSymbolName:item.symbol,accessibilityDescription:nil) {
                    let side = min(18,art.height-6)
                    let factor = side / max(icon.size.width,icon.size.height,1)
                    let size = CGSize(width:icon.size.width*factor,height:icon.size.height*factor)
                    let frame = CGRect(x:art.midX-size.width/2,y:art.midY-size.height/2,width:size.width,height:size.height)
                    icon.draw(in:frame,from:.zero,operation:.sourceOver,fraction:0.8,respectFlipped:true,hints:nil)
                }
                NSGraphicsContext.restoreGraphicsState()
                let tx=art.maxX+7, tw=r.maxX-tx-5
                let compact = r.height < 39
                text(branch.grouped ? model.period(branch.editions)+"   ↗" : "NS"+String(item.gen)+"  ·  "+String(item.date.suffix(5)),CGRect(x:tx,y:compact ? r.minY+1 : r.midY-18,width:tw,height:15),
                     .monospacedDigitSystemFont(ofSize:10.5,weight:.medium),c)
                text(branch.grouped ? model.countLabel(branch.editions.count) : item.title,CGRect(x:tx,y:compact ? r.minY+14 : r.midY-1,width:tw,height:20),.systemFont(ofSize:13,weight:.semibold),ink)
                targets.append((r,branch.grouped ? branch.editions : [item]))
            }
        }
        if geometry.branches.isEmpty {text(model.emptyLabel,.init(x:18,y:axis-38,width:210,height:20),.systemFont(ofSize:13),quiet)}
    }
    override func mouseDown(with e:NSEvent){window?.makeFirstResponder(self);down=convert(e.locationInWindow,from:nil);initial=model.center;dragged=false}
    override func mouseDragged(with e:NSEvent){guard let down else{return};let dx=convert(e.locationInWindow,from:nil).x-down.x
        if abs(dx)>3{dragged=true};if dragged{NSCursor.closedHand.set();model.locate(initial-dx*model.span/max(1,geometry?.scale.length ?? bounds.width))}}
    override func mouseUp(with e:NSEvent){let p=convert(e.locationInWindow,from:nil)
        if !dragged,let hit=targets.first(where:{$0.0.contains(p)}) {
            let items=hit.1
            if items.count > 1 {
                model.expand(items)
            } else { model.active = items[0] }
        };down=nil;NSCursor.openHand.set()}
    override func magnify(with e:NSEvent){model.zoom(model.span*exp(-e.magnification),anchor:geometry?.scale.fraction(at:convert(e.locationInWindow,from:nil).x) ?? 0.5)}
    override func scrollWheel(with e:NSEvent){
        let p=convert(e.locationInWindow,from:nil)
        if let scroll=enclosingScrollView, bounds.height > scroll.contentSize.height + 1,
           e.hasPreciseScrollingDeltas, abs(e.scrollingDeltaY) > abs(e.scrollingDeltaX),
           !e.modifierFlags.contains(.command) {
            super.scrollWheel(with:e)
            return
        }
        if e.modifierFlags.contains(.command) || (!e.hasPreciseScrollingDeltas && !e.modifierFlags.contains(.shift)){
            model.zoom(model.span*exp(-e.scrollingDeltaY*(e.hasPreciseScrollingDeltas ? 0.013:0.13)),anchor:geometry?.scale.fraction(at:p.x) ?? 0.5)
        }else {let d=abs(e.scrollingDeltaX)>abs(e.scrollingDeltaY) ? e.scrollingDeltaX:e.scrollingDeltaY;model.locate(model.center-d*model.span/max(1,geometry?.scale.length ?? bounds.width))}
    }
    override func keyDown(with e:NSEvent){switch e.keyCode{
    case 123:model.locate(model.center-model.span/6)
    case 124:model.locate(model.center+model.span/6)
    case 24,69:model.zoom(model.span/1.5)
    case 27,78:model.zoom(model.span*1.5)
    default:super.keyDown(with:e)}}
}
