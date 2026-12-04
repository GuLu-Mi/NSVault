"""Build the preview editions from the same catalog and label bounds as macOS."""
import json
from pathlib import Path
import subprocess
import tempfile
from PIL import Image

project = Path(__file__).resolve().parents[2]
public = project / "windows/public"
catalog = {g["id"]: g for g in json.loads((project / "catalog/games.json").read_text())}
games = [
    ("g-2933b4016e7e3dda", "剑星 完全版", 2, "stellar"),
    ("g-a6808a6892ffd7a9", "塞尔达传说 织梦岛", 1, "awakening"),
    ("metroid", "密特罗德 生存恐惧", 1, "metroid"),
    ("animal", "集合啦！动物森友会", 1, "animal"),
    ("kong", "咚奇刚 蕉力全开", 2, "kong"),
    ("tears", "塞尔达传说 王国之泪", 2, "totk2"),
    ("odyssey", "超级马力欧 奥德赛", 1, "mario"),
    ("kart", "马力欧卡丁车世界", 2, "kart"),
    ("breath", "塞尔达传说 旷野之息", 1, "botwus"),
    ("breath", "塞尔达传说 旷野之息", 2, "botw2"),
    ("tears", "塞尔达传说 王国之泪", 1, "totk1"),
    ("animal", "集合啦！动物森友会", 2, "animal2"),
]
rows = []
for game_id, title, generation, asset in games:
    game = catalog[game_id]
    edition = game["editions"][str(generation)]["regions"]["JPN"][0]
    rows.append(dict(id=asset, game=game_id, title=title, english=game["name"],
                     generation=generation, code=edition["code"], aliases=game.get("searchNames", [])))
(public / "cards.json").write_text(json.dumps(rows, ensure_ascii=False, indent=2) + "\n")

with tempfile.TemporaryDirectory() as folder:
    temp = Path(folder)
    bundle = temp / "Export.app/Contents"
    binary = bundle / "MacOS/Export"
    binary.parent.mkdir(parents=True)
    (bundle / "Resources").symlink_to(project / "NS Vault.app/Contents/Resources")
    files = ["CardLabel", "Catalog", "Library", "CollectionSort", "PurchaseCurrency", "FanCaption", "Localization"]
    subprocess.run(["xcrun", "swiftc", "-swift-version", "5", "-module-cache-path", temp / "cache",
                    project / "windows/tools/ExportCovers.swift",
                    *[project / ("macOS/" + file + ".swift") for file in files], "-o", binary], check=True)
    subprocess.run([binary, temp, public / "cards.json"], check=True)
    for png in temp.glob("*.png"):
        Image.open(png).save(public / "covers" / (png.stem + ".webp"), quality=94, method=6)
