import AppKit
import SceneKit

// Model coordinates are centimetres. The label side faces the camera at zero rotation.
final class CartridgeModel {
  let node = SCNNode()
  private let label = SCNMaterial()
  private let width: CGFloat = 2.14, height: CGFloat = 3.12
  private let halfDepth: CGFloat = 0.165
  private let corner: CGFloat = 0.245

  init(generation: Int, greenPCB: Bool = false) {
    let red = generation == 2
    let greenBoard = generation == 1 && greenPCB
    let resin = Self.material(red ? NSColor(srgbRed: 0.78, green: 0.12, blue: 0.135, alpha: 1)
                                  : NSColor(white: 0.19, alpha: 1), gloss: 0.14)
    let shadow = Self.material(red ? NSColor(srgbRed: 0.37, green: 0.038, blue: 0.071, alpha: 1)
                                   : NSColor(white: 0.105, alpha: 1), gloss: 0.07)
    let outline = rounded(width, height, radius: corner)
    // Each half terminates at the parting line. The lower edge of the rear half is open.
    add(outline, depth: halfDepth - 0.012, at: halfDepth / 2 - 0.002, material: resin, to: node, bevel: 0.033)
    add(rounded(width - 0.022, height - 0.022, radius: corner - 0.011), depth: 0.016, at: 0, material: shadow, to: node)
    let lip = add(rounded(1.83, 2.55, radius: 0.116), depth: 0.006, at: halfDepth - 0.006, material: shadow, to: node, bevel: 0.004)
    lip.position.y = 0.071
    let front = SCNPlane(width: 1.80, height: 2.5125)
    front.cornerRadius = 0.084
    front.cornerSegmentCount = 24
    label.lightingModel = .constant
    label.diffuse.mipFilter = .linear
    label.diffuse.maxAnisotropy = 8
    front.materials = [label]
    let face = SCNNode(geometry: front)
    face.position = SCNVector3(0, 0.071, halfDepth - 0.001)
    node.addChildNode(face)

    let topGrip = add(rounded(0.65, 0.095, radius: 0.025), depth: 0.007, at: halfDepth - 0.005, material: shadow, to: node)
    topGrip.position.y = 1.37
    let arrow = NSBezierPath()
    arrow.move(to: CGPoint(x: -0.19, y: -1.285))
    arrow.line(to: CGPoint(x: 0.19, y: -1.285))
    arrow.line(to: CGPoint(x: 0, y: -1.435))
    arrow.close()
    add(arrow, depth: 0.007, at: halfDepth - 0.005, material: shadow, to: node, bevel: 0.002)

    let rear = SCNNode()
    rear.eulerAngles.y = .pi
    node.addChildNode(rear)
    let slots: [(CGFloat, CGFloat)] = [(-0.84,-0.595), (-0.514,-0.272), (-0.19,0.052), (0.132,0.374), (0.456,0.814)]
    // The front half and seam continue underneath the shallow rear-only guide recesses.
    add(outline, depth: 0.052, at: 0.034, material: resin, to: rear)
    let bottom = -height / 2
    let back = NSBezierPath()
    // Walk the perimeter, tracing each open contact slot and its protective plastic ribs.
    back.move(to: CGPoint(x: -width / 2 + 0.22, y: bottom))
    for (left, right) in slots {
      back.line(to: CGPoint(x: left, y: bottom))
      back.line(to: CGPoint(x: left, y: 0.15))
      back.curve(to: CGPoint(x: left + 0.045, y: 0.195), controlPoint1: CGPoint(x: left, y: 0.18), controlPoint2: CGPoint(x: left + 0.015, y: 0.195))
      back.line(to: CGPoint(x: right - 0.045, y: 0.195))
      back.curve(to: CGPoint(x: right, y: 0.15), controlPoint1: CGPoint(x: right - 0.015, y: 0.195), controlPoint2: CGPoint(x: right, y: 0.18))
      back.line(to: CGPoint(x: right, y: bottom))
    }
    let x = width / 2, top = height / 2
    // Viewed from behind with the contacts down: the red card has an extra
    // stepped, sloping relief at the lower right. The black card keeps its round corner.
    if red {
      let inset = x - 0.145
      back.appendArc(withCenter: CGPoint(x: inset - 0.105, y: bottom + 0.105), radius: 0.105, startAngle: -90, endAngle: 0)
      back.line(to: CGPoint(x: inset, y: -1.20))
      back.curve(to: CGPoint(x: x - 0.085, y: -1.125), controlPoint1: CGPoint(x: inset, y: -1.17), controlPoint2: CGPoint(x: x - 0.11, y: -1.15))
      back.curve(to: CGPoint(x: x - 0.052, y: -1.05), controlPoint1: CGPoint(x: x - 0.06, y: -1.11), controlPoint2: CGPoint(x: x - 0.052, y: -1.09))
    } else {
      back.appendArc(withCenter: CGPoint(x: x - corner, y: bottom + corner), radius: corner, startAngle: -90, endAngle: 0)
    }
    let right = red ? x - 0.052 : x
    back.appendArc(withCenter: CGPoint(x: right - corner, y: top - corner), radius: corner, startAngle: 0, endAngle: 90)
    back.appendArc(withCenter: CGPoint(x: -x + corner, y: top - corner), radius: corner, startAngle: 90, endAngle: 180)
    for point in [CGPoint(x: -x, y: -0.61), CGPoint(x: -x + 0.13, y: -0.62),
                  CGPoint(x: -x + 0.13, y: -0.92), CGPoint(x: -x, y: -0.93),
                  CGPoint(x: -x, y: -1.29), CGPoint(x: -x + 0.12, y: -1.30)] { back.line(to: point) }
    back.appendArc(withCenter: CGPoint(x: -x + 0.22, y: bottom + 0.10), radius: 0.10, startAngle: 180, endAngle: 270)
    back.close()

    // Sink the markings into an actual pocket instead of stacking plaques above the shell.
    let pocket = rounded(1.78, 1.05, radius: 0.09)
    pocket.transform(using: AffineTransform(translationByX: 0, byY: 0.81))
    back.append(pocket.reversed)
    back.windingRule = .evenOdd
    add(back, depth: halfDepth - 0.058, at: (halfDepth + 0.058) / 2, material: resin, to: rear, bevel: 0.012)
    let panel = add(rounded(1.80, 1.07, radius: 0.09), depth: 0.026, at: halfDepth - 0.040, material: resin, to: rear)
    panel.position.y = 0.81
    let grip = add(rounded(0.64, 0.035, radius: 0.015), depth: 0.006, at: halfDepth - 0.002, material: shadow, to: rear)
    grip.position.y = 1.43

    // Molded identification on the rear panel. The serial on the front stays copy-specific.
    let imprint = Self.material(red ? NSColor(srgbRed: 0.65, green: 0.092, blue: 0.10, alpha: 1)
                                    : NSColor(white: 0.15, alpha: 1), gloss: 0.16)
    let cartouche = add(rounded(1.16, 0.26, radius: 0.13), depth: 0.008, at: halfDepth - 0.028, material: imprint, to: rear)
    cartouche.position.y = 1.06
    let inner = add(rounded(1.13, 0.235, radius: 0.115), depth: 0.006, at: halfDepth - 0.024, material: resin, to: rear)
    inner.position.y = 1.06
    let legend = SCNText(string: "Nintendo", extrusionDepth: 0.07)
    legend.font = NSFont.systemFont(ofSize: 12, weight: .heavy)
    legend.materials = [imprint]
    let letters = SCNNode(geometry: legend)
    let box = legend.boundingBox
    letters.scale = SCNVector3(0.014, 0.014, 0.014)
    letters.position = SCNVector3(-(box.min.x + box.max.x) * 0.007,
                                  1.06 - (box.min.y + box.max.y) * 0.007, halfDepth - 0.020)
    rear.addChildNode(letters)

    let marking = SCNText(string: red ? "BEE-006" : "HAC-008", extrusionDepth: 0.045)
    marking.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    marking.flatness = 0.18
    marking.materials = [imprint]
    let stamp = SCNNode(geometry: marking)
    stamp.scale = SCNVector3(0.012, 0.012, 0.012)
    stamp.position = SCNVector3(-0.72, 0.46, halfDepth - 0.025)
    rear.addChildNode(stamp)

    // The two molded arcs share the shallow plane of the hardware marking.
    let radius: CGFloat = 0.21, innerRadius: CGFloat = 0.155
    for (i, x) in [CGFloat(0.33), CGFloat(0.74)].enumerated() {
      let arc = NSBezierPath()
      arc.appendArc(withCenter: .zero, radius: radius, startAngle: 84, endAngle: 276)
      arc.appendArc(withCenter: .zero, radius: innerRadius, startAngle: 276, endAngle: 84, clockwise: true)
      arc.close()
      let letter = add(arc, depth: 0.002, at: halfDepth - 0.025, material: imprint, to: rear)
      letter.position.x = x
      letter.position.y = 0.58
      if i == 1 {
        let stroke = add(rounded(0.16, 0.052, radius: 0.003), depth: 0.002, at: halfDepth - 0.025, material: imprint, to: rear)
        stroke.position.x = x - 0.085
        stroke.position.y = 0.58
      }
    }
    let substrate = Self.material(greenBoard
      ? NSColor(srgbRed: 0.26, green: 0.17, blue: 0.10, alpha: 1)
      : NSColor(srgbRed: 0.084, green: 0.13, blue: 0.12, alpha: 1), gloss: 0.09)
    let pcb = add(rounded(1.76, greenBoard ? 1.62 : 1.42, radius: 0.025), depth: 0.034, at: 0.045, material: substrate, to: rear)
    pcb.name = "PCB"
    pcb.position.y = greenBoard ? -0.62 : -0.71
    if greenBoard { addGreenMask(to: rear, slots: slots) }
    let gold = Self.material(NSColor(srgbRed: 0.85, green: 0.65, blue: 0.30, alpha: 1), gloss: 0.82)
    gold.diffuse.contents = Self.contactFinish()
    // The wider end slot has three lanes. Some pads are split by a strip of substrate.
    let baseTips: [CGFloat] = [-1.23, -1.27, -1.31, -1.31, -1.27]
    // Below the board the floor rises toward the outer edge. Seen obliquely,
    // this keeps the ribs joined to the lip while leaving each channel open.
    // In this cross-section, local x is minus the rear-facing depth.
    let leadIn = NSBezierPath()
    leadIn.move(to: CGPoint(x: -0.054, y: bottom))
    leadIn.line(to: CGPoint(x: -0.054, y: -1.414))
    leadIn.line(to: CGPoint(x: -0.063, y: -1.414))
    leadIn.curve(to: CGPoint(x: -0.124, y: bottom), controlPoint1: CGPoint(x: -0.069, y: -1.476),
                 controlPoint2: CGPoint(x: -0.118, y: -1.519))
    leadIn.close()
    for (index, slot) in slots.enumerated() {
      let ramp = add(leadIn, depth: slot.1 - slot.0 + 0.004, at: 0, material: resin, to: rear)
      let extrusionCenter = -ramp.position.z
      ramp.eulerAngles.y = .pi / 2
      ramp.position = SCNVector3((slot.0 + slot.1) / 2 - extrusionCenter, 0, 0)
      let lanes = index == slots.count - 1 ? 3 : 2
      let pitch = (slot.1 - slot.0) / CGFloat(lanes)
      for lane in 0..<lanes {
        let center = slot.0 + (CGFloat(lane) + 0.5) * pitch
        let tip: CGFloat = index == 4 && lane == 1 ? -1.35 : (lane == 0 ? baseTips[index] : -1.27)
        let spans: [(CGFloat, CGFloat)] = lane == (index == 4 ? 0 : 1) ? [(tip, -0.81), (-0.67, -0.22)] : [(tip, -0.22)]
        for (lo, hi) in spans {
          let pin = add(rounded(pitch - 0.015, hi - lo, radius: 0.010), depth: 0.007, at: 0.066, material: gold, to: rear)
          pin.position.x = center
          pin.position.y = (lo + hi) / 2
        }
      }
    }
  }

  private func addGreenMask(to rear: SCNNode, slots: [(CGFloat, CGFloat)]) {
    let mask = Self.material(NSColor(srgbRed: 0.28, green: 0.46, blue: 0.33, alpha: 1), gloss: 0.07)
    let trace = Self.material(NSColor(srgbRed: 0.56, green: 0.64, blue: 0.41, alpha: 1), gloss: 0.14)
    let marker = Self.material(NSColor(srgbRed: 0.76, green: 0.58, blue: 0.31, alpha: 1), gloss: 0.25)
    for (name, size, center) in [("Green solder mask", CGFloat(0.40), CGFloat(-0.026)),
                                  ("Green board edge", 0.04, -1.405)] {
      let board = add(rounded(1.72, size, radius: 0.015), depth: 0.001, at: 0.064, material: mask, to: rear)
      board.position.y = center
      board.name = name
    }

    // Each route narrows as it meets the top of a gold contact.
    let routes: [[CGFloat?]] = [
      [nil, 0.054], [0.03, -0.012], [-0.022, 0.012], [0.005, -0.041], [-0.035, nil, 0.026]
    ]
    for (slot, offsets) in zip(slots, routes) {
      let pitch = (slot.1 - slot.0) / CGFloat(offsets.count)
      for (lane, offset) in offsets.enumerated() {
        guard let offset else { continue }
        let x = slot.0 + (CGFloat(lane) + 0.5) * pitch
        let side = min(slot.1 - 0.022, max(slot.0 + 0.021, x + offset))
        let points = [CGPoint(x: side, y: 0.165), CGPoint(x: side, y: -0.082),
                      CGPoint(x: x, y: -0.175), CGPoint(x: x, y: -0.222)]
        let route = NSBezierPath()
        route.move(to: CGPoint(x: points[0].x - 0.005, y: points[0].y))
        for point in points.dropFirst() { route.line(to: CGPoint(x: point.x - 0.005, y: point.y)) }
        for point in points.reversed() { route.line(to: CGPoint(x: point.x + 0.005, y: point.y)) }
        route.close()
        add(route, depth: 0.001, at: 0.066, material: trace, to: rear).name = "PCB trace"
      }
    }
    let triangle = NSBezierPath()
    triangle.move(to: CGPoint(x: -0.825, y: -0.114))
    triangle.line(to: CGPoint(x: -0.757, y: -0.114))
    triangle.line(to: CGPoint(x: -0.791, y: -0.172))
    triangle.close()
    add(triangle, depth: 0.001, at: 0.066, material: marker, to: rear).name = "PCB pin marker"
  }

  func setArtwork(_ art: CardArtwork) {
    // Only the sticker is textured. The physical shell defines the whole silhouette at every angle.
    guard let image = art.image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
    let sx = CGFloat(image.width) / 672, sy = CGFloat(image.height) / 992
    label.diffuse.contents = image.cropping(to: CGRect(x: 48 * sx, y: 71 * sy, width: 576 * sx, height: 804 * sy))
  }

  private func rounded(_ w: CGFloat, _ h: CGFloat, radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), xRadius: radius, yRadius: radius)
  }

  @discardableResult
  private func add(_ path: NSBezierPath, depth: CGFloat, at z: CGFloat, material: SCNMaterial,
                   to parent: SCNNode, bevel: CGFloat = 0) -> SCNNode {
    path.flatness = 0.00035
    let shape = SCNShape(path: path, extrusionDepth: depth)
    shape.chamferRadius = bevel
    shape.materials = [material]
    let piece = SCNNode(geometry: shape)
    let bounds = shape.boundingBox
    piece.position.z = z - (bounds.min.z + bounds.max.z) / 2
    parent.addChildNode(piece)
    return piece
  }

  // Fine lengthwise brushing breaks up the specular highlight on each plated pad.
  private static func contactFinish() -> CGImage? {
    let w = 64, h = 192
    var pixels = [UInt8]()
    pixels.reserveCapacity(w * h * 4)
    for y in 0..<h {
      for x in 0..<w {
        let u = Double(x) / Double(w), v = Double(y) / Double(h)
        let sheen = 0.085 * cos((u - 0.30) * 6.28) + 0.060 * sin(v * 7.2 + u * 2.3)
        let grain = Double((x * 37 + x * x * 3) % 23) / 460 + Double((x * 73 + y * 31) % 19) / 850
        let tone = 0.94 + sheen * 0.57 + grain * 0.7
        pixels.append(contentsOf: [UInt8(min(255, 236 * tone)), UInt8(min(255, 202 * tone)),
                                   UInt8(min(255, 139 * tone)), 255])
      }
    }
    guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                   provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
  }

  private static func material(_ color: NSColor, gloss: CGFloat) -> SCNMaterial {
    let value = SCNMaterial()
    value.lightingModel = .blinn
    value.diffuse.contents = color
    value.specular.contents = NSColor(white: gloss, alpha: 1)
    value.shininess = gloss > 0.5 ? 0.65 : 0.30
    return value
  }
}
