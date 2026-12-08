#!/usr/bin/env python3
"""Add pointed Hebrew and Aramaic to a copy of the Bible reference asset."""

import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
import hashlib
import json
import os
from pathlib import Path
import re
import sqlite3
import tempfile
import unicodedata
import xml.etree.ElementTree as ET

from build_scrivener_bible import ATTRIBUTE, WORD_OR_NOTE

BASE_VERSION = 20261115
ASSET_VERSION = 2026111502
REVISION = "db6c5c9b46b8f39346f10915ddb1a70dcd429901"
SOURCE_SHA = "de398a5267630a83d39a5be1818eda619b5bba21773a4c69fc1365cc020d2ed9"
SOURCE_URL = "https://github.com/openscriptures/morphhb"
ATTRIBUTION = f"Original work of the Open Scriptures Hebrew Bible available at {SOURCE_URL}"
BOOKS = (
    "Gen Exod Lev Num Deut Josh Judg Ruth 1Sam 2Sam 1Kgs 2Kgs 1Chr 2Chr Ezra Neh "
    "Esth Job Ps Prov Eccl Song Isa Jer Lam Ezek Dan Hos Joel Amos Obad Jonah "
    "Mic Nah Hab Zeph Hag Zech Mal"
).split()
STRONGS = re.compile(r"(?:strong:)?H0*([0-9]+)", re.I)
LEMMA = re.compile(r"(\d+)(?:\s+[a-z]+)?")
CANTILLATION = re.compile(r"[\u0591-\u05af\u05bd]")
SCHEMA = """
CREATE TABLE hebrew_source (
  source_code TEXT PRIMARY KEY, title TEXT NOT NULL, source_url TEXT NOT NULL,
  source_revision TEXT NOT NULL, sha256 TEXT NOT NULL, rights TEXT NOT NULL,
  attribution TEXT NOT NULL, license_url TEXT NOT NULL, changes TEXT NOT NULL
);
CREATE TABLE hebrew_verses (
  source_id INTEGER PRIMARY KEY, source_ref TEXT NOT NULL UNIQUE, text TEXT NOT NULL
);
CREATE TABLE hebrew_block_verses (
  block_id INTEGER NOT NULL, source_id INTEGER NOT NULL REFERENCES hebrew_verses(source_id),
  alignment TEXT NOT NULL CHECK (alignment IN ('full', 'partial')),
  PRIMARY KEY (block_id, source_id)
) WITHOUT ROWID;
CREATE TABLE hebrew_words (
  source_id INTEGER NOT NULL REFERENCES hebrew_verses(source_id), word_index INTEGER NOT NULL,
  form TEXT NOT NULL, morphology TEXT NOT NULL, grammar TEXT NOT NULL,
  strongs_ids TEXT NOT NULL, reading TEXT NOT NULL DEFAULT '',
  PRIMARY KEY (source_id, word_index)
) WITHOUT ROWID;
CREATE TABLE hebrew_phrase_words (
  block_id INTEGER NOT NULL, phrase_index INTEGER NOT NULL, strongs_number INTEGER NOT NULL,
  source_id INTEGER NOT NULL, word_index INTEGER NOT NULL,
  PRIMARY KEY (block_id, phrase_index, strongs_number),
  FOREIGN KEY (source_id, word_index) REFERENCES hebrew_words(source_id, word_index),
  FOREIGN KEY (block_id, source_id) REFERENCES hebrew_block_verses(block_id, source_id)
) WITHOUT ROWID;
"""


@dataclass(frozen=True)
class Word:
    form: str
    morphology: str
    grammar: str
    numbers: tuple[int, ...]
    reading: str


def tag(element):
    return element.tag.rsplit("}", 1)[-1]


def surface(value):
    return unicodedata.normalize("NFC", value.replace("/", "")).strip()


def pointing(value):
    return CANTILLATION.sub("", value)


def consonants(value):
    return "".join(
        char for char in unicodedata.normalize("NFKD", value or "") if "\u05d0" <= char <= "\u05ea"
    )


def source_word(element, grammar, reading=""):
    morph = element.get("morph", "")
    numbers = tuple(sorted({
        int(match[1]) for part in element.get("lemma", "").split("/")
        if (match := LEMMA.fullmatch(part))
    }))
    return Word(
        pointing(surface(element.text or "")), morph, grammar.get(morph, ""),
        numbers, reading,
    )


def parse_verse(element, grammar):
    children = list(element)
    words = []
    pieces = []
    for index, child in enumerate(children):
        if tag(child) == "w":
            form = surface(child.text or "")
            reading = ""
            if child.get("type") == "x-ketiv" and index + 1 < len(children):
                following = children[index + 1]
                if tag(following) == "note" and following.get("type") == "variant":
                    qere = following.find("{*}rdg[@type='x-qere']")
                    if qere is not None:
                        reading = " ".join(
                            pointing(surface(word.text or "")) for word in qere.findall("{*}w")
                        )
            words.append(source_word(child, grammar, reading))
            pieces.append(form)
        elif tag(child) == "seg" and child.get("type") in {
            "x-maqqef", "x-sof-pasuq", "x-paseq", "x-reversednun",
        }:
            pieces.append(surface(child.text or ""))
    text = " ".join(pieces).replace(" ־", "־").replace("־ ", "־").replace(" ׃", "׃")
    return text, words


def read_source(root):
    source_files = sorted((root / "wlc").glob("*.xml")) + [root / "parsing/Oshm.xml"]
    digest = hashlib.sha256()
    for path in source_files:
        digest.update(path.relative_to(root).as_posix().encode() + b"\0")
        digest.update(hashlib.sha256(path.read_bytes()).digest())
    if digest.hexdigest() != SOURCE_SHA:
        raise ValueError("Unexpected digest for Open Scriptures Hebrew Bible sources")
    grammar = {
        entry.attrib["n"]: re.sub(r"\s+", " ", "".join(entry.itertext())).strip()
        for entry in ET.parse(source_files[-1]).iterfind(".//{*}entryFree")
    }
    verses = {}
    for book in BOOKS:
        for verse in ET.parse(root / "wlc" / f"{book}.xml").iterfind(".//{*}verse"):
            reference = verse.attrib["osisID"]
            if reference in verses:
                raise ValueError(f"Duplicate source verse {reference}")
            text, words = parse_verse(verse, grammar)
            if not text or not words:
                raise ValueError(f"Empty source verse {reference}")
            verses[reference] = (text, words)
    mapped = defaultdict(dict)
    referenced = set()
    for item in ET.parse(root / "wlc/VerseMap.xml").iterfind(".//{*}verse"):
        source = item.get("wlc", "").split("!")[0]
        destination = item.get("kjv", "").split("!")[0]
        if source:
            referenced.add(source)
        if source in verses and destination:
            old = mapped[destination].get(source)
            mapped[destination][source] = (
                "full" if item.get("type") == "full" and old != "partial" else "partial"
            )
    return verses, mapped, referenced


def number(value):
    match = STRONGS.fullmatch(value or "")
    return int(match[1]) if match else None


def markup_numbers(markup):
    # Match the reader's ordinal for non-self-closing <w> elements.
    phrase_index = note_depth = 0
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
        for lemma in sorted(set(attrs.get("lemma", "").split())):
            if (strong := number(lemma)) is not None:
                yield phrase_index, strong


def choose_word(options, words):
    # Different inflections of a repeated Strong's number need more evidence.
    if options and len({words[index - 1] for index in options}) == 1:
        return options[0]
    return None


def build(source, baseline, output):
    verses, explicit, referenced = read_source(source)
    with sqlite3.connect(baseline.resolve().as_uri() + "?mode=ro", uri=True) as old:
        if old.execute("PRAGMA user_version").fetchone()[0] != BASE_VERSION:
            raise ValueError("Build the Scrivener Greek asset before importing Hebrew")
        with sqlite3.connect(output) as new:
            old.backup(new)

    stats = Counter()
    with sqlite3.connect(output) as db:
        db.execute("PRAGMA foreign_keys=ON")
        db.executescript(SCHEMA)
        db.execute("INSERT INTO hebrew_source VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", (
            "oshb_wlc", "Westminster Leningrad Codex", SOURCE_URL, REVISION, SOURCE_SHA,
            "WLC scripture text is public domain; OSHB annotations CC BY 4.0",
            ATTRIBUTION, "https://creativecommons.org/licenses/by/4.0/",
            "Removed morpheme separators, retained cantillation in the verse text, "
            "and aligned verified words to existing English KJV links.",
        ))
        ids = {}
        for source_id, (ref, (text, words)) in enumerate(verses.items(), 1):
            ids[ref] = source_id
            db.execute("INSERT INTO hebrew_verses VALUES (?, ?, ?)", (source_id, ref, text))
            db.executemany("INSERT INTO hebrew_words VALUES (?, ?, ?, ?, ?, ?, ?)", (
                (source_id, index, word.form, word.morphology, word.grammar,
                 " ".join(map(str, word.numbers)), word.reading)
                for index, word in enumerate(words, 1)
            ))
            stats["source_words"] += len(words)
            stats["aramaic_words"] += sum(word.morphology.startswith("A") for word in words)
            stats["traditional_readings"] += sum(bool(word.reading) for word in words)

        tokens = defaultdict(list)
        for row in db.execute(
            "SELECT t.rowid, t.block_id, t.ancient_text, t.strongs_canonical, "
            "t.strongs_number, t.morphology_tag FROM bible_tokens t "
            "JOIN bible_blocks b ON t.block_id=b.id WHERE b.book_number BETWEEN 1 AND 39"
        ):
            tokens[row[1]].append(row)

        blocks = db.execute(
            "SELECT id, book_number, chapter, block_index, html FROM bible_blocks "
            "WHERE book_number BETWEEN 1 AND 39 ORDER BY id"
        ).fetchall()
        for block, book, chapter, verse, html in blocks:
            ref = f"{BOOKS[book - 1]}.{chapter}.{verse}"
            mappings = explicit.get(ref)
            if not mappings and ref in ids and ref not in referenced:
                mappings = {ref: "full"}
            if not mappings:
                stats["kjv_blocks_without_source_mapping"] += 1
                continue
            db.executemany("INSERT INTO hebrew_block_verses VALUES (?, ?, ?)", (
                (block, ids[key], alignment) for key, alignment in mappings.items()
            ))
            if len(mappings) != 1 or next(iter(mappings.values())) != "full":
                stats["kjv_blocks_with_partial_mapping"] += 1
                continue
            stats["kjv_blocks_with_full_mapping"] += 1
            source_ref = next(iter(mappings))
            words = verses[source_ref][1]
            by_number = defaultdict(list)
            for index, word in enumerate(words, 1):
                for strong in word.numbers:
                    by_number[strong].append(index)

            links = set()
            for phrase, strong in markup_numbers(html):
                stats["phrase_word_candidates"] += 1
                selected = choose_word(by_number[strong], words)
                if selected is not None:
                    links.add((block, phrase, strong, ids[source_ref], selected))
            db.executemany("INSERT INTO hebrew_phrase_words VALUES (?, ?, ?, ?, ?)", sorted(links))
            stats["phrase_word_links"] += len(links)

            for row_id, _, old_form, canonical, original, old_morph in tokens[block]:
                options = by_number[number(canonical or original)]
                old_letters = consonants(old_form)
                exact = [index for index in options if consonants(words[index - 1].form) == old_letters]
                selected = choose_word(exact or options, words)
                if selected is None:
                    continue
                word = words[selected - 1]
                # The source distinguishes the written form from the reading.
                # Use the written form here and retain the reading in the source table.
                if (word.form, word.morphology) == (old_form, old_morph):
                    continue
                if consonants(word.form) == old_letters:
                    db.execute(
                        "UPDATE bible_tokens SET ancient_text=?, morphology_tag=? WHERE rowid=?",
                        (word.form, word.morphology, row_id),
                    )
                else:
                    # Existing respellings describe the old form (often the headword).
                    db.execute(
                        "UPDATE bible_tokens SET ancient_text=?, morphology_tag=?, "
                        "transliteration='', pronunciation='' WHERE rowid=?",
                        (word.form, word.morphology, row_id),
                    )
                stats["interlinear_rows_upgraded"] += 1

        if stats["kjv_blocks_with_full_mapping"] < 23000 or len(verses) < 23000:
            raise ValueError("Hebrew verse coverage is incomplete")
        db.execute(f"PRAGMA user_version={ASSET_VERSION}")
        if db.execute("PRAGMA foreign_key_check").fetchone():
            raise ValueError("Hebrew reference links failed validation")
        if db.execute("PRAGMA integrity_check").fetchone() != ("ok",):
            raise ValueError("Upgraded database failed integrity check")
        db.commit()
    return {"source_verses": len(verses), **stats}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_checkout", type=Path)
    parser.add_argument("base_database", type=Path)
    parser.add_argument("output_database", type=Path)
    args = parser.parse_args()
    if args.output_database.exists():
        parser.error(f"Refusing to overwrite {args.output_database}")
    with tempfile.TemporaryDirectory(
        prefix=".pointed-hebrew-", dir=args.output_database.parent
    ) as scratch:
        staged = Path(scratch) / "bible_base.db"
        stats = build(args.source_checkout, args.base_database, staged)
        os.link(staged, args.output_database)
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
