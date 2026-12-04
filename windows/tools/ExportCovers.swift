import AppKit

@main struct ExportCovers {
    static func main() throws {
        let output = URL(fileURLWithPath: CommandLine.arguments[1])
        let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))
        let editions = try JSONDecoder().decode([Edition].self, from: data)
        for edition in editions {
            let record = CopyRecord(game: edition.game, gen: edition.generation, cents: 0, region: .japan)
            for fan in [false, true] {
                let art = record.artwork(parody: fan, layout: .fullBleed)
                precondition(art.number == edition.code)
                precondition(!fan || art.caption != nil)
                let image = art.image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
                precondition(image.width == 672 && image.height == 992)
                let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
                let name = (fan ? "parody-" : "") + edition.id + ".png"
                try png.write(to: output.appendingPathComponent(name))
            }
        }
    }
    private struct Edition: Decodable {
        let id: String
        let game: String
        let generation: Int
        let code: String
    }
}
