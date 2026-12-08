#!/usr/bin/env python3
"""Add the accented Scrivener New Testament to a copy of bible_base.db."""

import argparse
import collections
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import tempfile
import unicodedata

BASE_VERSION = 20261005
ASSET_VERSION = 20261115
SOURCE_URL = "https://github.com/honza/textus-receptus"
SOURCE_REVISION = "2bac2dae4a0961c84d6d544a40cbef8b8d8c4e32"
SOURCE_SHA = "e61655e16e3c2d4078d4d0ae2fe063c3b9f90b109ede894a08d5f825b67f0b0b"
BOOKS = (
    "Matt Mark Luke John Acts Rom 1Cor 2Cor Gal Eph Phil Col 1Thess 2Thess "
    "1Tim 2Tim Titus Phlm Heb Jas 1Pet 2Pet 1John 2John 3John Jude Rev"
).split()
WORD_OR_NOTE = re.compile(r"<(/?note|w)\b([^>]*)>", re.I)
ATTRIBUTE = re.compile(r"""([\w-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')""")
STRONGS = re.compile(r"(?:strong:)?G0*([0-9]+)", re.I)
SCHEMA = """
CREATE TABLE greek_source (
  source_code TEXT PRIMARY KEY, title TEXT NOT NULL, source_url TEXT NOT NULL,
  source_revision TEXT NOT NULL, sha256 TEXT NOT NULL, rights TEXT NOT NULL
);
CREATE TABLE greek_verses (
  block_id INTEGER PRIMARY KEY, text TEXT NOT NULL
);
CREATE TABLE greek_words (
  block_id INTEGER NOT NULL REFERENCES greek_verses(block_id),
  word_index INTEGER NOT NULL, form TEXT NOT NULL, strongs_number INTEGER NOT NULL,
  morphology TEXT NOT NULL, grammar TEXT NOT NULL,
  PRIMARY KEY (block_id, word_index)
) WITHOUT ROWID;
CREATE TABLE greek_phrase_words (
  block_id INTEGER NOT NULL, phrase_index INTEGER NOT NULL,
  strongs_number INTEGER NOT NULL, word_index INTEGER NOT NULL,
  PRIMARY KEY (block_id, phrase_index, strongs_number, word_index),
  FOREIGN KEY (block_id, word_index) REFERENCES greek_words(block_id, word_index)
) WITHOUT ROWID;
"""


def letters(value):
    return "".join(
        ch.casefold() for ch in unicodedata.normalize("NFD", value) if ch.isalpha()
    )


def strongs_number(value):
    match = STRONGS.fullmatch(value or "")
    return int(match[1]) if match else None


def parse_source(source_file):
    data = source_file.read_bytes()
    if hashlib.sha256(data).hexdigest() != SOURCE_SHA:
        raise ValueError("Unexpected Scrivener source SHA-256")
    by_ref = {}
    for row in json.loads(data):
        reference = (
            40 + BOOKS.index(row["book_name_osis"]), row["chapter"], row["verse"]
        )
        verse = unicodedata.normalize("NFC", row["greek_text"])
        words = [
            (
                unicodedata.normalize("NFC", word["greek"]).strip(".,;·:!?()[]‘“”"),
                word["strong"], word["grammar"], word["grammar_human"],
            )
            for word in row["words"]
        ]
        if reference in by_ref or not words or letters(verse) != "".join(
            letters(word[0]) for word in words
        ):
            raise ValueError(f"Invalid Greek source verse {reference}")
        by_ref[reference] = (verse, words)
    return by_ref


def markup_words(markup):
    # The reader counts every non-self-closing <w>, even tags inside notes.
    # Only visible text is a lookup target.
    phrase_index = 0
    note_depth = 0
    for name, raw in WORD_OR_NOTE.findall(markup or ""):
        name = name.lower()
        if name == "/note":
            note_depth = max(0, note_depth - 1)
        if raw.endswith("/"):
            continue
        if name == "note":
            note_depth += 1
        if name != "w":
            continue
        phrase_index += 1
        if note_depth:
            continue
        attrs = {key: double or single for key, double, single in ATTRIBUTE.findall(raw)}
        lemmas = attrs.get("lemma", "").split()
        forms = [letters(value[9:]) for value in lemmas if value.startswith("lemma.TR:")]
        numbers = [number for value in lemmas if (number := strongs_number(value)) is not None]
        positions = attrs.get("src", "").split()
        if len(forms) != len(numbers):
            continue
        # Preserve paired lemma/Strong's IDs even when a src value is a note.
        for index, (form, number) in enumerate(zip(forms, numbers)):
            position = positions[index] if len(positions) == len(forms) else ""
            yield phrase_index, form, number, int(position) if position.isdecimal() else None


def build(source_file, baseline, output):
    source = parse_source(source_file)
    if output.exists():
        raise ValueError(f"Refusing to overwrite {output}")
    with sqlite3.connect(baseline.resolve().as_uri() + "?mode=ro", uri=True) as old:
        if old.execute("PRAGMA user_version").fetchone()[0] != BASE_VERSION:
            raise ValueError("Unexpected base Bible database version")
        with sqlite3.connect(output) as new:
            old.backup(new)

    with sqlite3.connect(output) as db:
        db.execute("PRAGMA foreign_keys=ON")
        blocks = db.execute(
            "SELECT id, book_number, chapter, block_index, html FROM bible_blocks "
            "WHERE book_number BETWEEN 40 AND 66 ORDER BY id"
        ).fetchall()
        if len(blocks) != len(source) or {
            (book, chapter, verse) for _, book, chapter, verse, _ in blocks
        } != source.keys():
            raise ValueError("Scrivener and KJV New Testament references differ")

        db.executescript(SCHEMA)
        db.execute("INSERT INTO greek_source VALUES (?, ?, ?, ?, ?, ?)", (
            "scrivener_1894", "Scrivener’s 1894 Textus Receptus", SOURCE_URL,
            SOURCE_REVISION, SOURCE_SHA, "Source data released without limits on use",
        ))
        tokens_by_block = collections.defaultdict(list)
        for row in db.execute(
            "SELECT t.rowid, t.block_id, t.ancient_text, t.strongs_canonical, "
            "t.strongs_number, t.morphology_tag FROM bible_tokens t "
            "JOIN bible_blocks b ON t.block_id=b.id WHERE b.book_number BETWEEN 40 AND 66"
        ):
            tokens_by_block[row[1]].append(row)

        stats = collections.Counter()
        for block, book, chapter, verse, html in blocks:
            text, words = source[book, chapter, verse]
            db.execute("INSERT INTO greek_verses VALUES (?, ?)", (block, text))
            db.executemany("INSERT INTO greek_words VALUES (?, ?, ?, ?, ?, ?)", (
                (block, i, *word) for i, word in enumerate(words, 1)
            ))
            stats["source_words"] += len(words)
            positions_by_word = collections.defaultdict(list)
            for index, (form, number, _, _) in enumerate(words, 1):
                positions_by_word[letters(form), number].append(index)

            links = set()
            for phrase, form, number, src in markup_words(html):
                stats["phrase_word_candidates"] += 1
                positions = positions_by_word[form, number]
                if src in positions:
                    links.add((block, phrase, number, src))
                elif len(positions) == 1:
                    links.add((block, phrase, number, positions[0]))
                else:
                    stats["phrase_words_without_verified_link"] += 1
            db.executemany("INSERT INTO greek_phrase_words VALUES (?, ?, ?, ?)", sorted(links))
            stats["phrase_word_links"] += len(links)

            updates = []
            for row_id, _, text, canonical, original, old_grammar in tokens_by_block[block]:
                positions = positions_by_word[letters(text or ""), strongs_number(canonical or original)]
                labels = {(words[p - 1][0], words[p - 1][2]) for p in positions}
                if len(labels) == 1:
                    (label, grammar), = labels
                    if (label, grammar) != (text, old_grammar):
                        updates.append((label, grammar, row_id))
            db.executemany(
                "UPDATE bible_tokens SET ancient_text=?, morphology_tag=? WHERE rowid=?",
                updates,
            )
            stats["interlinear_rows_upgraded"] += len(updates)

        db.execute(f"PRAGMA user_version={ASSET_VERSION}")
        if db.execute("PRAGMA foreign_key_check").fetchone():
            raise ValueError("Greek reference links failed validation")
        if db.execute("PRAGMA integrity_check").fetchone() != ("ok",):
            raise ValueError("Upgraded database failed integrity check")
        db.commit()
    return {"verses": len(source), **stats}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_json", type=Path)
    parser.add_argument("base_database", type=Path)
    parser.add_argument("output_database", type=Path)
    args = parser.parse_args()
    if args.output_database.exists():
        parser.error(f"Refusing to overwrite {args.output_database}")
    with tempfile.TemporaryDirectory(
        prefix=".scrivener-", dir=args.output_database.parent
    ) as scratch:
        staged = Path(scratch) / "bible_base.db"
        stats = build(args.source_json, args.base_database, staged)
        os.link(staged, args.output_database)
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
