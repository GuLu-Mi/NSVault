import SceneKit
import SwiftUI

struct CartridgeViewer: NSViewRepresentable {
  let generation: Int
  let artwork: CardArtwork
  let title: String
  let number: String?
  private struct BoardSample: Decodable { let front: String }
  private static let greenBoards: Set<String> = {
    guard let url = Bundle.main.url(forResource: "green-pcb", withExtension: "json", subdirectory: "Catalog"),
          let data = try? Data(contentsOf: url),
          let samples = try? JSONDecoder().decode([BoardSample].self, from: data) else { return [] }
    return Set(samples.map(\.front))
  }()

  private var greenPCB: Bool { generation == 1 && number.map(Self.greenBoards.contains) == true }

  func makeNSView(context: Context) -> CartridgeSceneView {
    CartridgeSceneView(generation: generation, greenPCB: greenPCB)
  }

  func updateNSView(_ view: CartridgeSceneView, context: Context) {
    view.display(artwork, title: title, greenPCB: greenPCB)
  }
}

final class CartridgeSceneView: SCNView {
  private var card: CartridgeModel
  private let generation: Int
  private var greenPCB: Bool
  private let tilt = SCNNode()
  private var artwork: CardArtwork?
  private var lastPoint: CGPoint?
  private var pose = SCNVector3Zero
  private var didRotate = false
  private let pitchLimit: CGFloat = 1.32

  init(generation: Int, greenPCB: Bool) {
    self.generation = generation
    self.greenPCB = greenPCB
    card = CartridgeModel(generation: generation, greenPCB: greenPCB)
    super.init(frame: .zero, options: nil)
    scene = SCNScene()
    scene?.background.contents = NSColor.clear
    backgroundColor = .clear
    antialiasingMode = .multisampling4X
    autoenablesDefaultLighting = false
    let eye = SCNNode()
    let camera = SCNCamera()
    // Model units are centimetres. Crop a view from 20 cm to the same
    // face-on framing, letting the real eye-to-edge distance set the scale.
    let distanceToFace: CGFloat = 20
    let visibleHalfHeight: CGFloat = 2.22
    camera.usesOrthographicProjection = false
    camera.projectionDirection = .vertical
    camera.fieldOfView = 2 * atan(visibleHalfHeight / distanceToFace) * 180 / .pi
    camera.zNear = 0.1
    camera.zFar = 30
    eye.camera = camera
    eye.position.z = distanceToFace + card.node.boundingBox.max.z
    scene?.rootNode.addChildNode(eye)
    pointOfView = eye
    scene?.rootNode.addChildNode(tilt)
    tilt.addChildNode(card.node)
    light(.ambient, intensity: 430, at: SCNVector3Zero)
    light(.omni, intensity: 860, at: SCNVector3(-2.1, 2.6, 3.0))
    light(.directional, intensity: 380, at: SCNVector3(4, 1, 2))
    light(.directional, intensity: 230, at: SCNVector3(1, -2, -3))
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
  }

  required init?(coder: NSCoder) { nil }

  func display(_ value: CardArtwork, title: String, greenPCB: Bool) {
    if self.greenPCB != greenPCB {
      self.greenPCB = greenPCB
      card.node.removeFromParentNode()
      card = CartridgeModel(generation: generation, greenPCB: greenPCB)
      tilt.addChildNode(card.node)
      artwork = nil
    }
    if artwork != value {
      card.setArtwork(value)
      artwork = value
    }
    setAccessibilityLabel(title)
  }

  private func light(_ type: SCNLight.LightType, intensity: CGFloat, at position: SCNVector3) {
    let source = SCNLight()
    source.type = type
    source.intensity = intensity
    let lamp = SCNNode()
    lamp.light = source
    lamp.position = position
    if type != .ambient { lamp.look(at: SCNVector3Zero) }
    scene?.rootNode.addChildNode(lamp)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    lastPoint = nil
  }

  override func mouseDragged(with event: NSEvent) {
    guard let lastPoint else { return }
    let point = convert(event.locationInWindow, from: nil)
    guard bounds.contains(point) else { self.lastPoint = nil; return }
    let sensitivity = CGFloat.pi / max(1, bounds.width * 0.48)
    rotate(yaw: (point.x - lastPoint.x) * sensitivity,
           pitch: -(point.y - lastPoint.y) * sensitivity * 0.52)
    self.lastPoint = point
  }

  override func mouseUp(with event: NSEvent) { lastPoint = nil }
  override func scrollWheel(with event: NSEvent) {
    guard event.momentumPhase.isEmpty else { return }
    let step = event.hasPreciseScrollingDeltas ? 0.012 : 0.22
    rotate(yaw: event.scrollingDeltaX * step, pitch: -event.scrollingDeltaY * step)
  }

  override var acceptsFirstResponder: Bool { true }
  override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    lastPoint = convert(event.locationInWindow, from: nil)
    if event.clickCount == 2 { rotate(yaw: -pose.y, pitch: -pose.x) }
  }
  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 123: rotate(yaw: -.pi / 8, pitch: 0)
    case 124: rotate(yaw: .pi / 8, pitch: 0)
    case 125: rotate(yaw: 0, pitch: .pi / 12)
    case 126: rotate(yaw: 0, pitch: -.pi / 12)
    default: super.keyDown(with: event)
    }
  }

  private func rotate(yaw: CGFloat, pitch: CGFloat) {
    if !didRotate, yaw != 0 || pitch != 0 {
      didRotate = true
      VaultDiagnostics.record(.detailRotate, .ok)
    }
    pose.y = (pose.y + yaw).truncatingRemainder(dividingBy: 2 * .pi)
    pose.x = min(pitchLimit, max(-pitchLimit, pose.x + pitch))
    tilt.eulerAngles = SCNVector3(pose.x, 0, 0)
    card.node.eulerAngles = SCNVector3(0, pose.y, 0)
  }
}
