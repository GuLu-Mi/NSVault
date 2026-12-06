import AppKit
import SceneKit

// The portable mesh gets its sticker from the active edition at runtime.
struct CardArtwork { let image: NSImage }

@main struct ExportModels {
    static func main() {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let requested = CommandLine.arguments.dropFirst(2)
        let models: [(name: String, generation: Int, green: Bool)] = [("ns1", 1, false), ("ns2", 2, false), ("ns1-green", 1, true)]
        for variant in models where requested.isEmpty || requested.contains(variant.name) {
            let scene = SCNScene()
            let model = CartridgeModel(generation: variant.generation, greenPCB: variant.green)
            scene.rootNode.addChildNode(model.node)
            model.node.enumerateChildNodes { node, _ in
                if node.geometry is SCNPlane { node.name = "Sticker" }
            }
            let output = directory.appendingPathComponent("\(variant.name).dae")
            precondition(scene.write(to: output, options: nil, delegate: nil, progressHandler: nil))
        }
    }
}
