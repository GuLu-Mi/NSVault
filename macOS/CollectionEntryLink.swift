import Foundation

/// Opens the existing entry form with an edition selected. Saving remains a user action.
struct CollectionEntryLink: Equatable {
    let game: String
    let generation: Int
    let region: String

    var url: URL {
        var parts = URLComponents()
        parts.scheme = "nsvault"
        parts.host = "collection"
        parts.path = "/add"
        parts.queryItems = [URLQueryItem(name:"game",value:game),
                            URLQueryItem(name:"gen",value:String(generation)),
                            URLQueryItem(name:"region",value:region)]
        return parts.url!
    }

    init(game: String, generation: Int, region: String) {
        self.game = game
        self.generation = generation
        self.region = region
    }

    init?(url: URL) {
        guard let parts = URLComponents(url:url,resolvingAgainstBaseURL:false),
              parts.scheme == "nsvault", parts.host == "collection", parts.path == "/add" else { return nil }
        func field(_ name:String) -> String? {
            let matches = parts.queryItems?.filter { $0.name == name } ?? []
            return matches.count == 1 ? matches[0].value : nil
        }
        guard let game = field("game"), !game.isEmpty, let gen = field("gen").flatMap(Int.init),
              (1...2).contains(gen), let region = field("region") else {return nil}
        self.init(game:game,generation:gen,region:region)
    }
}
