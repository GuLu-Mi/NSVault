"""Check game, generation and source references before packaging the offline catalog."""
import json
from pathlib import Path
from urllib.parse import urlparse

catalog = Path(__file__).resolve().parent


def check_editions():
    games = {row["id"]: row for row in json.loads((catalog / "games.json").read_text())}
    packages = json.loads((catalog / "physical-editions.json").read_text())
    for game, generations in packages.items():
        for generation, editions in generations.items():
            if generation not in games.get(game, {}).get("editions", {}):
                raise ValueError(f"Unknown physical release: {game}.{generation}")
            names = set()
            for edition in editions:
                name = edition["name"].strip().casefold()
                source = urlparse(edition["source"])
                if not name or name in names or source.scheme != "https" or not source.hostname:
                    raise ValueError(f"Invalid packaging name or source: {game}.{generation} {name}")
                markets = edition.get("markets", [])
                evidence = edition.get("marketSources", {})
                if (len(markets) != len(set(markets)) or set(markets) != set(evidence)
                        or set(markets) - {"JPN", "USA", "EUR", "AUS", "KOR", "CHT", "ASI", "CHN"}
                        or any(urlparse(url).scheme != "https" or not urlparse(url).hostname for url in evidence.values())):
                    raise ValueError(f"Invalid regional packaging evidence: {game}.{generation} {name}")
                names.add(name)


if __name__ == "__main__":
    check_editions()
