"""Rebuild multilingual game titles from regional TitleDB dumps and Wikidata labels."""
import argparse
from collections import defaultdict
import json
from pathlib import Path
import re
import subprocess
import unicodedata
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent
HAN = re.compile(r'[㐀-鿿]')
KANA = re.compile(r'[ぁ-ヺ]')
HANGUL = re.compile(r'[가-힣]')
SUFFIX = re.compile(r'[\s:：–—-]*Nintendo Switch[™®]?\s*2 Edition\s*$', re.I)


def key(text):
    text = unicodedata.normalize('NFKC', text.replace('™', '').replace('®', '')).casefold()
    return ''.join(c for c in text if c.isalnum())


def store_title(text):
    # These are storefront notices rather than part of the game's name.
    text = re.sub(r'[\s‐–—-]*(?:[(（](?:Retail Only|[英日]文版)[）)]|[‐–—-]\s*[英日]文版)$',
                  '', text.strip(), flags=re.I).strip()
    return SUFFIX.sub('', text).strip()


def chinese(text):
    return bool(HAN.search(text) and not KANA.search(text) and not HANGUL.search(text))


def read_json(path):
    return json.loads(Path(path).read_bytes())


def regional_sources(paths):
    by_id = defaultdict(lambda: defaultdict(set))
    by_name = defaultdict(set)
    japanese_ids = {}
    for locale, path in paths.items():
        for row in read_json(path).values():
            identifier, name = row.get('id'), row.get('name')
            if not identifier or not name or row.get('isDemo') or not identifier.endswith('000'):
                continue
            by_id[identifier][locale].add(name.strip())
            if locale == 'ja':
                japanese_ids[str(row.get('nsuId'))] = identifier
            if locale == 'en':
                by_name[key(name)].add(identifier)
    return by_id, by_name, japanese_ids


def japanese_releases(path):
    releases = defaultdict(set)
    for title in ET.parse(path).getroot():
        code = title.findtext('InitialCode', '')
        name = title.findtext('TitleName', '')
        nsuid = title.findtext('LinkURL', '').split('/')[-1]
        if code.startswith('HAC') and len(code) == 8 and name:
            releases[code[-5:]].add((name, nsuid))
    return releases


def linked_japanese_release(game, releases):
    # An extra pack can contain the cartridge of a shorter base title. Keep
    # the edition's full title unless its own English store listing matches.
    if re.search(r'collection|edition|limited|bundle|double pack|trilogy|[+＋]', game['name'], re.I):
        return None
    japan = game['editions'].get('1', {}).get('regions', {}).get('JPN', [])
    matches = set()
    for pressing in japan:
        code = re.fullmatch(r'LA-H-([A-Z0-9]{5})-[A-Z0-9]+', pressing.get('code', ''))
        if code:
            matches.update(releases.get(code[1], set()))
    if len(matches) == 1:
        name, nsuid = matches.pop()
        if name in game['aliases']:
            return name, nsuid
    return None


def wiki_sources(path):
    entities = defaultdict(dict)
    for row in read_json(path)['results']['bindings']:
        label = row['label']
        entities[row['game']['value']][label['xml:lang']] = label['value']
    by_name = defaultdict(list)
    for labels in entities.values():
        if 'en' in labels:
            by_name[('en', key(labels['en']))].append(labels)
        if labels.get('ja'):
            by_name[('ja', key(labels['ja']))].append(labels)
    return by_name


def chinese_forms(strings):
    # Foundation uses the same character transforms as the desktop search index.
    code = '''
import Foundation
let data = FileHandle.standardInput.readDataToEndOfFile()
let strings = try JSONDecoder().decode([String].self, from: data)
let pairs = strings.map { text in
  ["Traditional-Simplified", "Simplified-Traditional"].map {
    text.applyingTransform(StringTransform($0), reverse: false) ?? text
  }
}
FileHandle.standardOutput.write(try JSONEncoder().encode(pairs))
'''
    out = subprocess.run(['xcrun', 'swift', '-e', code], input=json.dumps(strings).encode(),
                         stdout=subprocess.PIPE, check=True)
    return dict(zip(strings, json.loads(out.stdout)))


def fill_missing_titles(games, regions, releases, japanese_ids, wiki_index):
    """Resolve alternate regional spellings without overwriting curated titles."""
    def lookup_key(name):
        return key(store_title(name).replace('&', ' and '))

    by_title = defaultdict(set)
    for identifier, markets in regions.items():
        for spellings in markets.values():
            for name in spellings:
                by_title[lookup_key(name)].add(identifier)
                # Bilingual shop titles often repeat the full English name in brackets.
                bilingual = re.fullmatch(r'(.+?)\s*[(（]([^()（）]+)[)）]\s*', name)
                if bilingual:
                    a, b = bilingual.groups()
                    for latin, local in [(a, b), (b, a)]:
                        if latin.isascii() and len(lookup_key(latin)) >= 5 and (KANA.search(local) or HANGUL.search(local)):
                            by_title[lookup_key(latin)].add(identifier)

    wiki_by_title = defaultdict(set)
    wiki_entities = {}
    for entities in wiki_index.values():
        for labels in entities:
            marker = id(labels)
            wiki_entities[marker] = labels
            for name in labels.values():
                wiki_by_title[lookup_key(name)].add(marker)

    added = defaultdict(int)
    for game in games:
        names = game['titles']
        if 'ja' in names and 'ko' in names:
            continue
        # Compilations and boxed special editions can use their base game's
        # cartridge. For these, match the complete edition title only.
        boxed_variant = re.search(
            r'\b(pack|collection|selection|edition|bundle|trilogy|anthology|deluxe|set|vol(?:ume)?\.?)\b|[+＋/]',
            game['name'], re.I)
        products = set()
        if not boxed_variant:
            markets = game['editions'].get('1', {}).get('regions', {})
            records = markets.get('JPN') or [record for group in markets.values() for record in group]
            for record in records:
                match = re.fullmatch(r'LA-H-([A-Z0-9]{5})-[A-Z0-9]+', record.get('code', ''))
                if match:
                    products.update(releases.get(match[1], ()))
        titles = {lookup_key(game['name'])}
        if not boxed_variant:
            titles.update(lookup_key(n) for n in names.values())
        titles.discard('')
        matches = {identifier for title in titles for identifier in by_title.get(title, ())}
        if len(products) == 1:
            product_name, nsuid = next(iter(products))
            identifier = japanese_ids.get(nsuid)
            if not matches or identifier in matches:
                if 'ja' not in names:
                    names['ja'] = product_name
                    added['ja'] += 1
                if identifier:
                    matches = {identifier}
                titles.add(lookup_key(product_name))

        entities = {i for title in titles for i in wiki_by_title.get(title, ())}
        for locale in ('ja', 'ko'):
            if locale in names:
                continue
            options = {n for identifier in matches for n in regions[identifier].get(locale, ())}
            if len(options) == 1:
                names[locale] = ' '.join(options.pop().split())
            elif not options and len(entities) == 1:
                name = wiki_entities[next(iter(entities))].get(locale)
                if name:
                    names[locale] = name
            if locale in names and boxed_variant:
                # Some regional listings point to just one game from a compilation.
                # Keep a differing localized edition title only with an edition marker.
                localized = names[locale]
                markers = r'collection|selection|edition|deluxe|bundle|vol[.]|pack|[+＋]|エディション|版|パック|コレクション|セレクション|ゼロの秘宝|컬렉션|에디션|팩|패스|세트'
                if lookup_key(localized) != lookup_key(game['name']) and not re.search(markers, localized, re.I):
                    del names[locale]
            if locale in names:
                added[locale] += 1
    return dict(added)


def fill_korean_products(games, products):
    """Join Nintendo Korea's shop records to the exact five-character cartridge product code."""
    import html

    by_code = defaultdict(set)
    for item in products:
        code = (item.get('softCode') or '').strip().upper()
        if not re.fullmatch(r'[A-Z0-9]{5}', code) or not item.get('title'):
            continue
        title = ' '.join(html.unescape(item['title']).split())
        # The edition and bundled upgrade are displayed independently in the app.
        title = re.split(r'\s*[-–—:]?\s*Nintendo Switch[™®]?\s*2 Edition\b', title, flags=re.I)[0].strip()
        if title:
            by_code[code].add(title)

    count = 0
    for game in games:
        if 'ko' in game['titles']:
            continue
        if re.search(r'\b(pack|collection|edition|selection|bundle|trilogy|anthology|deluxe|set|vol)\b|[+＋/]', game['name'], re.I):
            continue
        options = set()
        for generation, edition in game['editions'].items():
            for group in edition['regions'].values():
                for pressing in group:
                    parts = pressing.get('code', '').split('-')
                    if len(parts) == 4:
                        product = parts[2] if generation == '1' else parts[1]
                        options.update(by_code.get(product, ()))
        if len(options) == 1:
            game['titles']['ko'] = options.pop()
            count += 1
    return count


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for flag in ['en', 'hk', 'ja', 'ko', 'wikidata', 'jp-products']:
        parser.add_argument('--' + flag, required=True, type=Path)
    parser.add_argument('--ko-products', type=Path, help='Optional JSON array of Nintendo Korea product records')
    parser.add_argument('--fill-missing', action='store_true',
                        help='Fill missing Japanese/Korean names and preserve all existing catalog metadata')
    args = parser.parse_args()
    regions, english_index, japanese_ids = regional_sources(
        {'en': args.en, 'zh-Hant': args.hk, 'ja': args.ja, 'ko': args.ko})
    releases = japanese_releases(args.jp_products)
    wiki_index = wiki_sources(args.wikidata)
    games_path = ROOT / 'games.json'
    if args.fill_missing:
        games = read_json(games_path)
        if args.ko_products:
            print('Nintendo Korea:', fill_korean_products(games, read_json(args.ko_products)))
        print(fill_missing_titles(games, regions, releases, japanese_ids, wiki_index))
        games_path.write_text(json.dumps(games, ensure_ascii=False, separators=(',', ':')))
        return
    overrides = read_json(ROOT / 'title-overrides.json')
    series = [(re.compile(r'^' + re.escape(prefix) + r'(?=$|[\W\d])', re.I), words)
              for prefix, words in read_json(ROOT / 'series-aliases.json').items()]
    games = read_json(ROOT / 'games.json')
    chinese_strings = set()
    for game in games:
        original = game['name']
        lookup = key(original)
        names = {'en': original}
        aliases = set()
        japan = linked_japanese_release(game, releases)
        matches = wiki_index.get(('en', lookup), [])
        if not matches and japan:
            matches = wiki_index.get(('ja', key(japan[0])), [])
        if len(matches) == 1:
            wiki = matches[0]
            for locale, field in [('ja','ja'), ('ko','ko'), ('zh','zh-Hans'),
                                  ('zh-hans','zh-Hans'), ('zh-hant','zh-Hant')]:
                name = wiki.get(locale, '')
                if name and (not field.startswith('zh') or chinese(name)):
                    aliases.add(name)
                    names[field] = name
        # Exact English titles can have several regional IDs. Accept a locale
        # only when all matching releases agree on that localized name.
        ids = english_index.get(lookup, set())
        if japan:
            japan_name, nsuid = japan
            names['ja'] = japan_name
            aliases.add(japan_name)
            if not ids and nsuid in japanese_ids:
                ids = {japanese_ids[nsuid]}
        for locale in ('ja', 'ko', 'zh-Hant'):
            options = {name for identifier in ids for name in regions[identifier][locale]}
            if len(options) == 1:
                name = options.pop()
                if locale == 'zh-Hant':
                    name = store_title(name)
                if locale == 'zh-Hant' and not chinese(name):
                    continue
                if name != original or locale not in names:
                    names[locale] = name
                aliases.add(name)
        old = store_title(game.get('zh', ''))
        if chinese(old):
            aliases.add(old)
            # Preserve the app's earlier Chinese label and prefer a specific
            # simplified label from the source when one exists.
            if 'zh-Hans' not in names or not (len(matches) == 1 and matches[0].get('zh-hans')):
                names['zh-Hans'] = old
        manual = overrides.get(game['id'], {})
        aliases.update(manual.get('aliases', []))
        aliases.update(names.values())
        names.update({k: v for k, v in manual.items() if k != 'aliases'})
        for pattern, words in series:
            match = pattern.match(original)
            if match:
                aliases.update(words)
                number = re.match(r'\s*(\d+|[IVX]+)\b', original[match.end():], flags=re.I)
                if number:
                    numeral = number[1].upper()
                    digits = {'I':'1', 'II':'2', 'III':'3', 'IV':'4', 'V':'5',
                              'VI':'6', 'VII':'7', 'VIII':'8', 'IX':'9', 'X':'10'}
                    aliases.update(word + digits.get(numeral, numeral) for word in words)
        game['titles'] = names
        game['searchNames'] = sorted(aliases - {original})
        chinese_strings.update(names[k] for k in ('zh-Hans','zh-Hant') if k in names)

    forms = chinese_forms(sorted(chinese_strings))
    for game in games:
        names = game['titles']
        simple = names.get('zh-Hans') or names.get('zh-Hant')
        traditional = names.get('zh-Hant') or simple
        if simple:
            names['zh-Hans'] = forms[simple][0]
            names['zh-Hant'] = names.get('zh-Hant') or forms[traditional][1]
        aliases = set(game['searchNames']) - set(names.values())
        if aliases:
            game['searchNames'] = sorted(aliases)
        else:
            del game['searchNames']
    if args.ko_products:
        fill_korean_products(games, read_json(args.ko_products))
    fill_missing_titles(games, regions, releases, japanese_ids, wiki_index)
    games_path.write_text(json.dumps(games, ensure_ascii=False, separators=(',', ':')))


if __name__ == '__main__':
    main()
