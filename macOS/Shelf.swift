import QuartzCore
import SwiftUI

private final class CartridgeLayers {
  let body = CALayer(), face = CALayer(), mirror = CALayer(), shine = CALayer()
  let side = CAGradientLayer(), seam = CALayer()
  let laminate = CALayer(), silhouette = CALayer()
  var yaw = 0.0, pitch = 0.0, roll = 0.0, light = 0.0
  var spot = CGPoint(x: 0.5, y: 0.5)

  private var lastSize = CGRect.zero
  private var lastYaw = Double.nan, lastPitch = Double.nan
  private var load: Operation?
  deinit { load?.cancel() }

  init(artwork: CardArtwork, generation: Int) {
    for layer in [face, mirror, silhouette] {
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
    laminate.isHidden = true
    laminate.mask = silhouette
    shine.contents = Self.glossTexture
    laminate.addSublayer(shine)
    load = ShelfImages.loadFace(artwork) { [weak self] texture, reflection in
      guard let self else { return }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      self.face.contents = texture
      self.silhouette.contents = texture
      self.mirror.contents = reflection
      CATransaction.commit()
    }
  }
  func setBackingScale(_ scale: CGFloat) {
    for layer in [body, side, seam, face, mirror, laminate, silhouette, shine] {
      layer.contentsScale = scale
    }
  }

  func layout(size: CGRect, yaw: Double, pitch: Double) {
    let resized = size != lastSize
    guard resized || yaw != lastYaw || pitch != lastPitch else { return }
    lastSize = size
    lastYaw = yaw
    lastPitch = pitch
    // Project the back of the shell into face coordinates before the whole card turns.
    let thickness = size.width * 0.058
    let dx = -thickness * tan(yaw * .pi / 180)
    let dy = thickness * tan(pitch * .pi / 180) - size.width * 0.004
    let outline = size.insetBy(dx: size.width * 3 / 672, dy: size.width * 3 / 672)
    for (layer, depth) in [(side as CALayer, 1.0), (seam, 0.34)] {
      layer.frame = outline.union(outline.offsetBy(dx: dx * depth, dy: dy * depth))
      if resized { layer.cornerRadius = size.width * 0.115 }
    }
    guard resized else { return }
    body.bounds = size
    face.frame = size
    laminate.frame = size
    silhouette.frame = size
    let reflectionHeight = size.height * ShelfImages.reflectionFraction
    mirror.bounds = CGRect(x: 0, y: 0, width: size.width, height: reflectionHeight)
    mirror.position = CGPoint(x: size.midX, y: -reflectionHeight / 2 - 2)
    mirror.transform = CATransform3DMakeScale(1, -1, 1)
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
  private let previewOnly: Bool
  private var previewArtwork: CardArtwork?
  private var previewGeneration: Int?
  private let stage = CALayer()
  private let backdrop = CAGradientLayer()
  private var darkBackdrop: Bool?

  init(frame: NSRect, previewOnly: Bool = false) {
    self.previewOnly = previewOnly
    super.init(frame: frame)
    stage.cornerRadius = 12
    stage.cornerCurve = .continuous
    stage.masksToBounds = true
    stage.borderWidth = previewOnly ? 0 : 1
    backdrop.type = .radial
    backdrop.startPoint = CGPoint(x: 0.5, y: 0.5)
    backdrop.locations = [0.06, 1]
    backdrop.zPosition = -1000
    if !previewOnly { stage.addSublayer(backdrop) }
    layer = CALayer()
    wantsLayer = true
    layer?.addSublayer(stage)
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func updateBackdrop(dark: Bool) {
    guard darkBackdrop != dark else { return }
    darkBackdrop = dark
    let center = NSColor(white: dark ? 0.16 : 0.985, alpha: 1)
    let edge = NSColor(white: dark ? 0.048 : 0.86, alpha: 1)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    backdrop.colors = [center.cgColor, edge.cgColor]
    stage.borderColor = (dark ? NSColor.white : .black).withAlphaComponent(0.1).cgColor
    CATransaction.commit()
  }

  private var cards = [Int: CartridgeLayers]()
  private var rows = [CopyRecord]()
  private var visibleRange: ClosedRange<Int>?
  private var parody = false
  private var coverLayout = CoverLayout.overlay
  private var language = GameTitleLanguage.simplified
  private var reported: Int?
  private var browsing = false
  private var damping = 19.0
  private var target = 0
  private var position = 0.0
  private var hovered: Int?
  private var pointerPoint = CGPoint.zero
  private var pointerTime = -Double.infinity
  private var pointerVelocity = CGVector.zero
  private var stopFrames: (() -> Void)?
  private var dragFramePending = false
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
  private var width: CGFloat {
    if previewOnly { return max(1, min(bounds.height - 44, (bounds.width - 44) * 31 / 21)) * 21 / 31 }
    return max(1, min(bounds.height * 0.50, bounds.width * 0.40, 310))
  }
  private var height: CGFloat { width * 31 / 21 }
  override var acceptsFirstResponder: Bool { !previewOnly }

  func updatePreview(_ artwork: CardArtwork, generation: Int) {
    guard previewArtwork != artwork || previewGeneration != generation else { return }
    previewArtwork = artwork
    previewGeneration = generation
    cards[0]?.body.removeFromSuperlayer()
    let card = CartridgeLayers(artwork: artwork, generation: generation)
    card.mirror.isHidden = true
    card.body.shadowColor = NSColor.black.cgColor
    card.body.shadowOpacity = 0.22
    card.body.shadowOffset = CGSize(width: 0, height: -5)
    card.body.shadowRadius = 7
    cards[0] = card
    card.setBackingScale(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1)
    stage.addSublayer(card.body)
    hovered = nil
    pointerVelocity = .zero
    needsLayout = true
  }

  func update(rows: [CopyRecord], selected: Int, parody: Bool = false, layout: CoverLayout = .overlay, language: GameTitleLanguage = .simplified) {
    let changed = self.rows != rows || self.parody != parody || coverLayout != layout || self.language != language
    if changed {
      let initial = self.rows.isEmpty
      for card in cards.values { card.body.removeFromSuperlayer() }
      cards.removeAll()
      visibleRange = nil
      self.rows = rows
      self.parody = parody
      self.coverLayout = layout
      self.language = language
      if initial || abs(selected - target) > 4 || position >= Double(rows.count) { position = Double(selected) }
      reported = nil
      hovered = nil
      needsLayout = true
    }
    let selectionChanged = selected != reported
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
    if changed || selectionChanged { animate() }
  }

  private func prepareVisibleCards() {
    guard !rows.isEmpty else { return }
    // Retain a card beyond either edge so it is ready as the shelf moves.
    let halfViewport = bounds.width / (2 * width)
    let radius = max(2, Int(ceil(1 + (halfViewport + 0.5 - 0.93) / 0.34)) + 1)
    let center = min(rows.count - 1, max(0, Int(position.rounded())))
    let visible = max(0,center-radius)...min(rows.count-1,center+radius)
    guard visibleRange != visible else { return }
    visibleRange = visible
    for index in cards.keys where !visible.contains(index) {
      cards.removeValue(forKey:index)?.body.removeFromSuperlayer()
    }
    // Start the central card's image job before the cards at the edges.
    for offset in 0...radius {
      for index in (offset == 0 ? [center] : [center-offset,center+offset]) where visible.contains(index) && cards[index] == nil {
        let row = rows[index]
        let card = CartridgeLayers(artwork: row.artwork(parody: parody, layout: coverLayout, language: language), generation: row.gen)
        card.setBackingScale(window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1)
        cards[index] = card
        stage.addSublayer(card.body)
      }
    }
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    let scale = window?.backingScaleFactor ?? 1
    for card in cards.values { card.setBackingScale(scale) }
  }
  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    stage.frame = bounds
    backdrop.frame = stage.bounds
    backdrop.endPoint = CGPoint(x: 0.5 + 500 / max(1, bounds.width), y: 0.5 + 500 / max(1, bounds.height))
    CATransaction.commit()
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
    if window == nil { stopAnimation() }
    else { needsLayout = true; animate() }
  }

  private func stopAnimation() {
    stopFrames?()
    stopFrames = nil
  }

  private func animate() {
    guard stopFrames == nil, let window else { return }
    lastFrame = CACurrentMediaTime()
    if #available(macOS 14.0, *) {
      let link = displayLink(target: self, selector: #selector(frameTick))
      let maximum = Float(window.screen?.maximumFramesPerSecond ?? 60)
      if maximum >= 60 {
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: maximum, preferred: maximum)
      }
      stopFrames = { link.invalidate() }
      link.add(to: .main, forMode: .common)
    } else {
      let frameRate = max(30, window.screen?.maximumFramesPerSecond ?? 60)
      let timer = Timer(timeInterval: 1 / Double(frameRate), repeats: true) { [weak self] _ in self?.frameTick() }
      stopFrames = { timer.invalidate() }
      RunLoop.main.add(timer, forMode: .common)
    }
  }

  @objc private func frameTick() {
    let now = CACurrentMediaTime()
    let dt = min(0.06, now - lastFrame)
    lastFrame = now
    render(dt: dt)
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
    prepareVisibleCards()
    for (i, c) in cards {
      let d = Double(i) - position
      let dist = abs(d)
      let near = min(dist, 1)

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
      // AppKit measures up from the bottom. Leave a little extra space below for the reflection.
      c.body.position = CGPoint(x: bounds.midX + dx, y: previewOnly ? bounds.midY : bounds.height * 0.52)
      c.body.zPosition = CGFloat(10 - dist)
      var transform = CATransform3DIdentity
      transform.m34 = -1 / (width * 4.2)
      transform = CATransform3DScale(transform, scale, scale, 1)
      transform = CATransform3DRotate(transform, angle * Double.pi / 180, 0, 1, 0)
      transform = CATransform3DRotate(transform, c.pitch * Double.pi / 180, 1, 0, 0)
      c.body.transform = CATransform3DRotate(transform, c.roll * Double.pi / 180, 0, 0, 1)
      c.layout(size: size, yaw: angle, pitch: c.pitch)
      let showGloss = c.light > 0.001
      if c.laminate.isHidden == showGloss { c.laminate.isHidden = !showGloss }
      if showGloss {
        c.shine.frame = CGRect(
          x: (c.spot.x - 0.34) * width, y: (c.spot.y - 0.22) * height, width: width * 0.68,
          height: height * 0.44)
        c.shine.opacity = Float(c.light)
      }
    }
    CATransaction.commit()
    if !moving && dt > 0 { stopAnimation() }
  }
  private func hit(_ p: CGPoint) -> (Int, CGPoint)? {
    guard let root = layer else { return nil }
    for i in cards.keys.sorted(by: { abs(Double($0) - position) < abs(Double($1) - position) })
    {
      guard let card = cards[i], !card.body.isHidden else { continue }
      let f = card.face
      let local = f.convert(p, from: root)
      let edge = card.side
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
    if let (i, spot) = found { cards[i]?.spot = spot }
    animate()
  }
  override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
  override func mouseExited(with e: NSEvent) {
    hovered = nil
    animate()
  }
  private func reportVisible() {
    guard !rows.isEmpty else { return }
    let index = max(0, min(rows.count - 1, Int(position.rounded())))
    if reported != index {
      reported = index
      pick(index)
    }
  }
  private func select(_ index: Int) {
    guard !rows.isEmpty else { return }
    browsing = false
    stroke = nil
    settleSpeed = 0
    damping = 19
    target = min(rows.count - 1, max(0, index))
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
    target = max(0, min(rows.count - 1, Int(projected.rounded())))
    let distance = Double(target) - position
    settleSpeed = distance * speed > 0 ? speed : 0
    browsing = true
    reportVisible()
    animate()
  }
  override func scrollWheel(with e: NSEvent) {
    if previewOnly { super.scrollWheel(with: e); return }
    let delta =
      abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) ? -e.scrollingDeltaX : -e.scrollingDeltaY
    guard !rows.isEmpty, !dragging, e.momentumPhase.isEmpty else { return }
    if e.phase.isEmpty {
      guard delta != 0 else { return }
      if e.hasPreciseScrollingDeltas {
        if e.timestamp - lastWheel > 0.12 || wheelRemainder * delta < 0 { wheelRemainder = 0 }
        lastWheel = e.timestamp
        wheelRemainder += delta
        guard abs(wheelRemainder) >= 32 else { return }
        wheelRemainder.formTruncatingRemainder(dividingBy: 32)
      } else {
        wheelRemainder = 0
      }
      // A mouse notch can report several lines of scrolling in one event.
      select(target + (delta > 0 ? 1 : -1))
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
    let bounded = min(Double(rows.count - 1), max(0, current.start + value))
    current.move(to: bounded - current.start, time: time)
    browsing = true
    stroke = current
    position = min(Double(rows.count - 1), max(0, current.position))
    settleSpeed = current.velocity
    hovered = nil
    // AppKit already coalesces pointer events. Submit the newest pose in the same
    // run-loop turn instead of making input wait for a second frame callback.
    if stopFrames != nil { stopAnimation() }
    guard !dragFramePending else { return }
    dragFramePending = true
    RunLoop.main.perform(inModes: [.common]) { [weak self] in
      guard let self else { return }
      self.dragFramePending = false
      if self.stroke != nil { self.frameTick() }
    }
  }
  override func mouseDown(with e: NSEvent) {
    if previewOnly { return }
    window?.makeFirstResponder(self)
    let p = convert(e.locationInWindow, from: nil)
    stroke = ShelfStroke(start: position, time: e.timestamp)
    settleSpeed = 0
    down = p
    downIndex = hit(p)?.0
    dragging = false
  }
  override func mouseDragged(with e: NSEvent) {
    guard let down, !rows.isEmpty else { return }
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
        min(Double(rows.count - 1), max(0, finished.start - dx / (width * 0.78))) - finished.start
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
  let dark: Bool
  let pick: (Int) -> Void
  let detail: () -> Void
  func makeNSView(context: Context) -> ShelfView { ShelfView(frame: .zero) }
  func updateNSView(_ view: ShelfView, context: Context) {
    view.updateBackdrop(dark: dark)
    view.pick = pick
    view.detail = detail
    view.update(rows: rows, selected: selected, parody: parody, layout: coverLayout, language: language)
  }
}

struct WishCardPreview: NSViewRepresentable {
  let artwork: CardArtwork
  let generation: Int

  func makeNSView(context: Context) -> ShelfView { ShelfView(frame: .zero, previewOnly: true) }
  func updateNSView(_ view: ShelfView, context: Context) {
    view.updatePreview(artwork, generation: generation)
  }
}
