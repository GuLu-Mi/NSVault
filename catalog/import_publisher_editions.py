"""Merge verified Nintendo Switch products from publisher Shopify /products.json pages.

Supply product arrays as lrg-<page>.json, srg-<page>.json and fg-<page>.json in the input folder.
Optional markets.json maps each publisher product URL to a dictionary of market codes and evidence URLs.
Existing user-facing names are stable across catalog refreshes.
"""
import argparse
from collections import defaultdict
import html
import json
from pathlib import Path
import re
import unicodedata

CATALOG = Path(__file__).resolve().parent
DOMAINS = {"lrg": "limitedrungames.com", "srg": "superraregames.com", "fg": "www.fangamer.com"}
NUMBERED = re.compile(r"Switch( 2)? Limited Run #(\d+)\s*:\s*(.+)", re.I)
RARE = re.compile(r"(?:\[([^\]]+)\]\s*)?(SRG|SW2|CE|DE|SE|SHORTS)#(\d+)\s*:\s*(.+)", re.I)
# Match only explicit packaging terms. Words such as "II", "Remastered" or
# "Collection" can identify a completely different release.
PACKAGING = {
    "Standard Edition", "Foiled Standard Edition", "Classic Edition", "Collector's Edition",
    "Collectors Edition", "Collectors's Edition", "Deluxe Edition", "Ultimate Edition",
    "Limited Edition", "Special Edition", "Retro Edition", "Retro Box Edition", "VHS Edition",
    "Premium Edition", "SteelBook Edition", "Big Box Edition", "Retail Edition",
    "Convention Exclusive", "Event Exclusive", "Convention Exclusive Standard Edition",
    "Standard Edition Event Exclusive", "Standard Edition Convention Exclusive",
    "VHS Edition Event Exclusive", "Midnight Channel Edition", "Team BRIR Cover Variant",
    "Cheerleader Edition", "Gallian Edition", "Grimoire Edition", "Hard Corps Edition",
    "Ragnite Edition", "Whoopee Edition", "Bloodlines Edition", "Master Edition",
}


def key(text):
    text = unicodedata.normalize("NFKC", html.unescape(text)).casefold().replace("&", " and ")
    return "".join(c for c in text if c.isalnum())


PACKAGING_KEYS = {name.casefold() for name in PACKAGING}


def game_index(games):
    index = defaultdict(set)
    for game in games:
        for gen in game["editions"]:
            for title in {game["name"], *game.get("titles", {}).values()}:
                if title:
                    index[gen, key(title)].add(game["id"])
    return index


def match_title(title, gen, index):
    # Try the complete game name before separating a packaging suffix.
    names = index.get((gen, key(title)))
    if names:
        return (next(iter(names)), "") if len(names) == 1 else (None, "")
    for match in reversed(list(re.finditer(r"\s+", title))):
        tail = title[match.start():]
        if tail.strip(" -–—").casefold() in PACKAGING_KEYS:
            names = index.get((gen, key(title[:match.start()].rstrip(" -–—:"))))
            if names and len(names) == 1:
                return next(iter(names)), tail.strip(" -–—")
    return None, ""


def product_record(site, product, index):
    title = " ".join(html.unescape(product["title"]).replace("’", "'").split())
    if not any(v["requires_shipping"] for v in product["variants"]):
        return
    if site == "lrg":
        if product["product_type"] != "Games":
            return
        numbered = NUMBERED.fullmatch(title)
        if numbered:
            gen, number, title = ("2" if numbered[1] else "1"), numbered[2], numbered[3]
            brand = f"Limited Run #{number} "
        else:
            platforms = re.fullmatch(r"(.+)\s+\((Switch(?: 2)?(?:, [^()]+)?)\)", title)
            if not platforms:
                return
            platform = platforms[2].split(",")[0]
            if "," in platforms[2] and not any(v["title"] == platform for v in product["variants"]):
                return
            gen, title, brand = ("2" if platform == "Switch 2" else "1"), platforms[1], ""
        game, edition = match_title(title, gen, index)
        if not game or (not edition and not numbered):
            return
        if not edition and "Collector's Edition" in product["tags"] and "Standard Edition" not in product["tags"]:
            return
        name = brand + (edition or "Standard Edition")
    elif site == "srg":
        numbered = RARE.fullmatch(title)
        if not numbered:
            return
        label, series, number, title = numbered.groups()
        series = series.upper()
        if label and key(label) not in {"steelbook", "steelbookversion", "steelbookedition", "collectorsedition", "deluxeedition", "specialedition"}:
            return
        platform = re.search(r"(?:\s*\((?:Nintendo )?Switch( 2)?(?: Edition)?\)|\s*- Nintendo Switch( 2)? Edition)$", title, re.I)
        if not platform:
            return
        gen = "2" if any(platform.groups()) else "1"
        matches = index.get((gen, key(title[:platform.start()])), set())
        if len(matches) != 1:
            return
        if label and "steelbook" in label.lower() and "cartridge" not in (product["body_html"] or "").lower():
            return
        game = next(iter(matches))
        suffix = {"collectorsedition": "Collector's Edition", "deluxeedition": "Deluxe Edition",
                  "specialedition": "Special Edition"}.get(key(label or ""), "Steelbook Edition" if label else "Standard Edition")
        name = f"Super Rare {series}#{number} {suffix}"
    else:
        return
    source = f'https://{DOMAINS[site]}/products/{product["handle"]}'
    aliases = ["LRG", "Limited Run Games"] if name.startswith("Limited Run") else ["Super Rare Games"] if site == "srg" else []
    return game, gen, {"name": name, "source": source, "aliases": aliases}


def fangamer_records(product, index):
    if product["product_type"] != "Games":
        return
    title = product["title"].replace("™", "").replace("’", "'")
    title = re.sub(r" for (?:Nintendo Switch(?: 2)?|PlayStation(?:®)?\s*[45])(?: and PlayStation\s*[45])?", "", title)
    title = re.sub(r" - Physical Edition$", "", title)
    # Some listings repeat the game name on either side of a dash.
    parts = title.split(" - ", 1)
    if len(parts) == 2 and parts[1].startswith(parts[0] + " "):
        title = parts[1]
    title = title.removesuffix(" Game Physical Edition").removesuffix(" Physical Edition")
    for variant in product["variants"]:
        if not variant["requires_shipping"]:
            continue
        platform = variant["title"] if variant["title"] != "Default Title" else product["title"]
        switch = re.search(r"Nintendo Switch( 2)?\b", platform, re.I)
        if not switch:
            continue
        gen = "2" if switch[1] else "1"
        game, edition = match_title(title, gen, index)
        if game:
            edition = next((label for label in ("Collector's Edition", "Deluxe Edition", "Standard Edition")
                            if label in variant["title"]), edition or "Standard Edition")
            yield game, gen, {"name": "Fangamer " + edition, "aliases": ["Fangamer版"],
                              "source": "https://www.fangamer.com/products/" + product["handle"]}


def merge(folder, packages):
    index = game_index(json.loads((CATALOG / "games.json").read_text()))
    markets_path = folder / "markets.json"
    markets = json.loads(markets_path.read_text()) if markets_path.exists() else {}
    for site in DOMAINS:
        for page in sorted(folder.glob(site + "-[0-9]*.json")):
            for product in json.loads(page.read_text()):
                results = fangamer_records(product, index) if site == "fg" else [product_record(site, product, index)]
                for result in results:
                    if not result:
                        continue
                    game, gen, new = result
                    editions = packages.setdefault(game, {}).setdefault(gen, [])
                    if not any(key(e["name"]) == key(new["name"]) for e in editions):
                        editions.append(new)
    for editions in packages.values():
        for generation in editions.values():
            for item in generation:
                if item["source"] in markets:
                    item["marketSources"] = {**item.get("marketSources", {}), **markets[item["source"]]}
                    item["markets"] = sorted(item["marketSources"])
    return packages


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    args = parser.parse_args()
    target = CATALOG / "physical-editions.json"
    data = merge(args.folder, json.loads(target.read_text()))
    target.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
