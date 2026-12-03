import QuartzCore
import SwiftUI

private final class CartridgeLayers {
  let body = CALayer(), face = CALayer(), mirror = CALayer(), shine = CALayer()
  let side = CAGradientLayer(), seam = CALayer()
  let laminate = CALayer(), silhouette = CALayer(), fade = CAGradientLayer()
  var yaw = 0.0, pitch = 0.0, roll = 0.0, light = 0.0
  var spot = CGPoint(x: 0.5, y: 0.5)

  init(artwork: CardArtwork, generation: Int) {
    let image = artwork.image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    for layer in [face, mirror, silhouette] {
      layer.contents = image
      layer.contentsGravity = .resize
      layer.minificationFilter = .trilinear
      layer.allowsEdgeAntialiasing = true
    }
    face.minificationFilter = .linear
    body.addSublayer(mirror)
    let red = generation == 2
    side.colors = (red
      ? [NSColor(srgbRed: 0.60, green: 0.09, blue: 0.15, alpha: 1), NSColor(srgbRed: 0.34, green: 0.045, blue: 0.09, alpha: 1)]
      : [NSColor(white: 0.25, alpha: 1), NSColor(white: 0.105, alpha: 1)]).map(\.cgColor)
    side.startPoint = CGPoint(x: 0.5, y: 1)
    side.endPoint = CGPoint(x: 0.5, y: 0)
    seam.backgroundColor = (red ? NSColor(srgbRed: 0.48, green: 0.06, blue: 0.11, alpha: 1)
                                : NSColor(white: 0.17, alpha: 1)).cgColor
    for layer in [side, seam] {
      layer.allowsEdgeAntialiasing = true
      layer.masksToBounds = true
      body.addSublayer(layer)
    }
    body.addSublayer(face)
    face.addSublayer(laminate)
    laminate.mask = silhouette
    shine.contents = Self.glossTexture
    laminate.addSublayer(shine)
    fade.colors = [NSColor.white.withAlphaComponent(0.19).cgColor, NSColor.clear.cgColor]
    fade.startPoint = CGPoint(x: 0.5, y: 0)
    fade.endPoint = CGPoint(x: 0.5, y: 0.28)
    mirror.mask = fade
  }
  func setBackingScale(_ scale: CGFloat) {
    for layer in [body, side, seam, face, mirror, laminate, silhouette, shine, fade] {
      layer.contentsScale = scale
    }
  }

  func layout(size: CGRect, yaw: Double, pitch: Double) {
    // Project the back of the shell into face coordinates before the whole card turns.
    let thickness = size.width * 0.058
    let dx = -thickness * tan(yaw * .pi / 180)
    let dy = thickness * tan(pitch * .pi / 180) - size.width * 0.004
    let outline = size.insetBy(dx: size.width * 3 / 672, dy: size.width * 3 / 672)
    for (layer, depth) in [(side as CALayer, 1.0), (seam, 0.34)] {
      layer.frame = outline.union(outline.offsetBy(dx: dx * depth, dy: dy * depth))
      layer.cornerRadius = size.width * 0.115
    }
    face.frame = size
    laminate.frame = size
    silhouette.frame = size
    mirror.bounds = size
    mirror.position = CGPoint(x: size.midX, y: -size.midY - 2)
    mirror.transform = CATransform3DMakeScale(1, -1, 1)
    fade.frame = size
  }

  static let glossTexture: CGImage? = {
    let w = 192
    let h = 144
    var rgba = [UInt8](repeating: 0, count: w * h * 4)
    for y in 0..<h {
      for x in 0..<w {
        let u = 2 * (Double(x) + 0.5) / Double(w) - 1
        let v = 2 * (Double(y) + 0.5) / Double(h) - 1
        let falloff = max(0, 1 - u * u - v * v)
        let a = UInt8(
          105 * falloff * falloff * (0.83 + 0.17 * cos(Double(x) * 1.5 + Double(y) * 0.33)))
        let k = 4 * (y * w + x)
        rgba[k] = a
        rgba[k + 1] = a
        rgba[k + 2] = a
        rgba[k + 3] = a
      }
    }
    return CGImage(
      width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: CGDataProvider(data: Data(rgba) as CFData)!, decode: nil, shouldInterpolate: true,
      intent: .defaultIntent)
  }()
}

final class ShelfView: NSView {
  private var cards = [CartridgeLayers]()
  private var reported: Int?
  private var browsing = false
  private var damping = 19.0
  private var artKeys = [CardArtwork]()
  private var target = 0
  private var position = 0.0
  private var hovered: Int?
  private var pointerPoint = CGPoint.zero
  private var pointerTime = -Double.infinity
  private var pointerVelocity = CGVector.zero
  private var ticker: Timer?
  private var lastFrame = 0.0
  private var tracking: NSTrackingArea?
  private var stroke: ShelfStroke?
  private var settleSpeed = 0.0
  private var wheelRemainder = 0.0
  private var lastWheel = -Double.infinity
  private var down: CGPoint?
  private var downIndex: Int?
  private var dragging = false
  var pick: (Int) -> Void = { _ in }
  var detail: () -> Void = {}
  private var height: CGFloat { min(max(bounds.height - 76, 150), 330) }
  private var width: CGFloat { height * (21 / 31) }
  override var acceptsFirstResponder: Bool { true }

  func update(rows: [CopyRecord], selected: Int, parody: Bool = false, layout: CoverLayout = .overlay, language: GameTitleLanguage = .simplified) {
    wantsLayer = true
    let keys = rows.map { $0.artwork(parody: parody, layout: layout, language: language) }
    if keys != artKeys {
      cards.forEach { $0.body.removeFromSuperlayer() }
      cards = zip(keys, rows).map { CartridgeLayers(artwork: $0.0, generation: $0.1.gen) }
      for card in cards {
        card.setBackingScale(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1)
        layer?.addSublayer(card.body)
      }
      let initial = artKeys.isEmpty
      artKeys = keys
      if initial || abs(selected - target) > 4 { position = Double(selected) }
      hovered = nil
      needsLayout = true
    }
    if selected != reported {
      target = selected
      reported = selected
      browsing = false
      settleSpeed = 0
      damping = 19
      hovered = nil
      stroke = nil
      dragging = false
    }
    animate()
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    let scale = window?.backingScaleFactor ?? 1
    for card in cards { card.setBackingScale(scale) }
  }
  override func layout() {
    super.layout()
    render(dt: 0)
  }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: .zero,
      options: [.inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow],
      owner: self, userInfo: nil)
    addTrackingArea(area)
    tracking = area
  }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    window?.acceptsMouseMovedEvents = true
    if window == nil {
      ticker?.invalidate()
      ticker = nil
    }
  }
  private func animate() {
    guard ticker == nil else { return }
    lastFrame = CACurrentMediaTime()
    let timer = Timer(timeInterval: 1 / 90, repeats: true) { [weak self] t in
      guard let self else {
        t.invalidate()
        return
      }
      let now = CACurrentMediaTime()
      let dt = min(0.06, now - self.lastFrame)
      self.lastFrame = now
      self.render(dt: dt)
    }
    ticker = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  private func render(dt: Double) {
    let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let dest = Double(target)
    if stroke == nil && dt > 0 {
      let offset = position - dest
      let v = settleSpeed + damping * offset
      let decay = exp(-damping * dt)
      let remainder = (offset + v * dt) * decay
      if reduced || offset * remainder <= 0 || (abs(remainder) < 0.0006 && abs(settleSpeed) < 0.025)
      {
        position = dest
        settleSpeed = 0
      } else {
        position = dest + remainder
        settleSpeed = (settleSpeed - damping * v * dt) * decay
      }
    }
    if browsing && dt > 0 {
      reportVisible()
      if stroke == nil && position == dest { browsing = false }
    }
    // A short movement accent fades even if the mouse stops inside the card.
    let age = max(0, ProcessInfo.processInfo.systemUptime - pointerTime - 0.018)
    let motionWeight = exp(-age / 0.075)
    var moving = stroke == nil && position != dest
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (i, c) in cards.enumerated() {
      let d = Double(i) - position
      let dist = abs(d)
      let near = min(dist, 1)
      c.body.isHidden = dist > 7
      if c.body.isHidden { continue }
      let sign = d < 0 ? -1.0 : 1.0
      let hot = hovered == i && stroke == nil
      let u = c.spot.x - 0.5
      let v = c.spot.y - 0.5
      // Blend continuously from the current pose, even when the pointer exits mid-turn.
      let swipeTilt = browsing && !reduced ? -2.2 * tanh(settleSpeed / 5) * (1 - near * 0.6) : 0
      let centeredHover = hot && !reduced && !browsing && i == target && dist < 0.03
      let sweepX = centeredHover ? tanh(pointerVelocity.dx / 2.8) * motionWeight : 0
      let sweepY = centeredHover ? tanh(pointerVelocity.dy / 2.8) * motionWeight : 0
      let yaw = hot && !reduced ? sign * near * 3.15 + u * (centeredHover ? 9.2 : 6.7) + 2.3 * sweepX : swipeTilt
      let pitch = hot && !reduced ? -v * (centeredHover ? 7.4 : 5.4) - 1.9 * sweepY : 0
      let roll = -1.35 * sweepX
      let light = hot ? 1.0 : 0.0
      let follow = reduced ? 1 : 1 - exp(-dt / (hot ? 0.070 : 0.105))
      c.yaw += (yaw - c.yaw) * follow
      c.pitch += (pitch - c.pitch) * follow
      c.roll += (roll - c.roll) * follow
      c.light += (light - c.light) * follow
      if abs(yaw - c.yaw) + abs(pitch - c.pitch) + abs(light - c.light) + abs(roll - c.roll) > 0.004 || abs(sweepX) + abs(sweepY) > 0.002 { moving = true }
      // The turning box opens its broad face as it emerges from the tight side stack.
      let turn = near * near * (3 - 2 * near)
      let angle = -sign * turn * 55 + c.yaw
      let scale = 1 - turn * 0.086
      let dx = sign * width * (near * 0.93 + max(0, dist - 1) * 0.34)
      let size = CGRect(x: 0, y: 0, width: width, height: height)
      c.body.bounds = size
      c.body.position = CGPoint(x: bounds.midX + dx, y: 45 + height / 2)
      c.body.zPosition = CGFloat(10 - dist)
      var transform = CATransform3DIdentity
      transform.m34 = -1 / (width * 4.2)
      transform = CATransform3DScale(transform, scale, scale, 1)
      transform = CATransform3DRotate(transform, angle * Double.pi / 180, 0, 1, 0)
      transform = CATransform3DRotate(transform, c.pitch * Double.pi / 180, 1, 0, 0)
      c.body.transform = CATransform3DRotate(transform, c.roll * Double.pi / 180, 0, 0, 1)
      c.layout(size: size, yaw: angle, pitch: c.pitch)
      c.shine.frame = CGRect(
        x: (c.spot.x - 0.34) * width, y: (c.spot.y - 0.22) * height, width: width * 0.68,
        height: height * 0.44)
      c.shine.opacity = Float(c.light)
    }
    CATransaction.commit()
    if !moving && dt > 0 {
      ticker?.invalidate()
      ticker = nil
    }
  }
  private func hit(_ p: CGPoint) -> (Int, CGPoint)? {
    guard let root = layer else { return nil }
    for i in cards.indices.sorted(by: { abs(Double($0) - position) < abs(Double($1) - position) })
    where !cards[i].body.isHidden {
      let f = cards[i].face
      let local = f.convert(p, from: root)
      let edge = cards[i].side
      if CGPath(roundedRect: edge.frame, cornerWidth: edge.cornerRadius, cornerHeight: edge.cornerRadius,
                transform: nil).contains(local) {
        return (i, CGPoint(x: min(1, max(0, local.x / width)), y: min(1, max(0, local.y / height))))
      }
    }
    return nil
  }
  override func mouseMoved(with e: NSEvent) {
    let point = convert(e.locationInWindow, from: nil)
    let found = hit(point)
    let dt = e.timestamp - pointerTime
    if let index = found?.0, index == hovered, index == target, dt > 0, dt < 0.15 {
      // Measure in the shelf's coordinates so the rotating face cannot feed its own motion back.
      let follow = 1 - exp(-dt / 0.032)
      let vx = (point.x - pointerPoint.x) / (width * dt)
      let vy = (point.y - pointerPoint.y) / (height * dt)
      pointerVelocity.dx += (vx - pointerVelocity.dx) * follow
      pointerVelocity.dy += (vy - pointerVelocity.dy) * follow
    } else {
      pointerVelocity = .zero
    }
    pointerTime = e.timestamp
    pointerPoint = point
    hovered = found?.0
    if let (i, spot) = found { cards[i].spot = spot }
    animate()
  }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseExited(with e: NSEvent) {
    hovered = nil
    animate()
  }
  private func reportVisible() {
    guard !cards.isEmpty else { return }
    let index = max(0, min(cards.count - 1, Int(position.rounded())))
    if reported != index {
      reported = index
      pick(index)
    }
  }
  private func select(_ index: Int) {
    guard !cards.isEmpty else { return }
    browsing = false
    stroke = nil
    settleSpeed = 0
    damping = 19
    target = min(cards.count - 1, max(0, index))
    hovered = nil
    reported = target
    pick(target)
    animate()
  }
  private func release(at time: Double, cancelled: Bool = false) {
    guard let gesture = stroke else { return }
    stroke = nil
    let speed =
      cancelled || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      ? 0 : gesture.releaseSpeed(at: time)
    // With critical damping, the projected distance and starting velocity
    // agree at release, so a fast flick glides naturally into the final slot.
    damping = abs(speed) > 2.4 ? 8 : 19
    let projected = position + speed * (abs(speed) > 2.4 ? 0.30 : 0.08)
    target = max(0, min(cards.count - 1, Int(projected.rounded())))
    let distance = Double(target) - position
    settleSpeed = distance * speed > 0 ? speed : 0
    browsing = true
    reportVisible()
    animate()
  }
  override func scrollWheel(with e: NSEvent) {
    let delta =
      abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? -e.scrollingDeltaX : -e.scrollingDeltaY
    guard !cards.isEmpty, !dragging, e.momentumPhase.isEmpty else { return }
    if e.phase.isEmpty {
      guard delta != 0 else { return }
      var steps = delta > 0 ? 1 : -1
      if e.hasPreciseScrollingDeltas {
        if e.timestamp - lastWheel > 0.12 || wheelRemainder * delta < 0 { wheelRemainder = 0 }
        lastWheel = e.timestamp
        wheelRemainder += delta
        steps = Int(wheelRemainder / 32)
        guard steps != 0 else { return }
        wheelRemainder -= Double(steps) * 32
      } else {
        steps *= max(1, Int(abs(delta).rounded()))
      }
      select(target + steps)
      return
    }
    if e.phase.contains(.cancelled) {
      release(at: e.timestamp, cancelled: true)
      return
    }
    if e.phase.contains(.began) || (stroke == nil && e.phase.contains(.changed)) {
      stroke = ShelfStroke(start: position, time: e.timestamp)
    }
    guard let current = stroke else { return }
    if delta != 0 {
      track(current.travel + delta / (width * 0.68), at: e.timestamp)
    }
    if e.phase.contains(.ended) { release(at: e.timestamp) }
  }
  private func track(_ value: Double, at time: Double) {
    guard var current = stroke else { return }
    let bounded = min(Double(cards.count - 1), max(0, current.start + value))
    current.move(to: bounded - current.start, time: time)
    browsing = true
    stroke = current
    position = min(Double(cards.count - 1), max(0, current.position))
    settleSpeed = current.velocity
    hovered = nil
    reportVisible()
    render(dt: 0)
    animate()
  }
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self)
    let p = convert(e.locationInWindow, from: nil)
    stroke = ShelfStroke(start: position, time: e.timestamp)
    settleSpeed = 0
    down = p
    downIndex = hit(p)?.0
    dragging = false
  }
  override func mouseDragged(with e: NSEvent) {
    guard let down, !cards.isEmpty else { return }
    let dx = convert(e.locationInWindow, from: nil).x - down.x
    guard dragging || abs(dx) > 4 else { return }
    dragging = true
    track(-dx / (width * 0.78), at: e.timestamp)
  }
  override func mouseUp(with e: NSEvent) {
    guard down != nil else { return }
    let dx = convert(e.locationInWindow, from: nil).x - down!.x
    if !dragging && abs(dx) > 4 { mouseDragged(with: e) }
    if dragging, let finished = stroke {
      let value =
        min(Double(cards.count - 1), max(0, finished.start - dx / (width * 0.78))) - finished.start
      if abs(value - finished.travel) > 0.001 { track(value, at: e.timestamp) }
      dragging = false
      release(at: e.timestamp)
    } else {
      stroke = nil
      let centered = Int(position.rounded())
      select(downIndex ?? centered)
      if downIndex == centered { detail() }
    }
    down = nil
    downIndex = nil
  }
  override func keyDown(with e: NSEvent) {
    switch e.keyCode {
    case 123: select(target - 1)
    case 124: select(target + 1)
    case 36: detail()
    default: super.keyDown(with: e)
    }
  }
}

struct Shelf: NSViewRepresentable {
  let rows: [CopyRecord]
  let selected: Int
  let parody: Bool
  let coverLayout: CoverLayout
  var language: GameTitleLanguage = .simplified
  let pick: (Int) -> Void
  let detail: () -> Void
  func makeNSView(context: Context) -> ShelfView { ShelfView() }
  func updateNSView(_ view: ShelfView, context: Context) {
    view.pick = pick
    view.detail = detail
    view.update(rows: rows, selected: selected, parody: parody, layout: coverLayout, language: language)
  }
}
