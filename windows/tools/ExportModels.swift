import AppKit
import SceneKit

// The portable mesh gets its sticker from the active edition at runtime.
struct CardArtwork { let image: NSImage }

@main struct ExportModels {
    static func main() {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        for generation in 1...2 {
            let scene = SCNScene()
            let model = CartridgeModel(generation: generation)
            scene.rootNode.addChildNode(model.node)
            model.node.enumerateChildNodes { node, _ in
                if node.geometry is SCNPlane { node.name = "Sticker" }
            }
            let output = directory.appendingPathComponent("ns\(generation).dae")
            precondition(scene.write(to: output, options: nil, delegate: nil, progressHandler: nil))
        }
    }
}
