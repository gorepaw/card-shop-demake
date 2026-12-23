"""Per-ROM extractors. Each module exposes:

    KEY: str                      # matches known_roms.json "key"
    def extract(data: bytes) -> dict

returning {"cards": [card dicts per docs/pack-format.md, ids = str(passcode)],
           "art": {card_id: (width, height, rgba_rows)},
           optional "ui": {name: (width, height, rgba_rows)} duel graphics,
           optional "ui_glyph_w": {name: glyph width} for font strips}.
importer.py writes the result to packs/local/<KEY>/.
"""
