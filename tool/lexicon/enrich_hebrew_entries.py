#!/usr/bin/env python3
"""Add expanded Strong's Hebrew definitions and indexed BDB articles."""

import argparse
from collections import Counter, defaultdict
from hashlib import sha256
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import re
import sqlite3
import tempfile
from xml.etree import ElementTree as ET

BASE_VERSION = 2026111502
ASSET_VERSION = 2026111503
STRONG_SHA = "a628f4f89f8bdaf2483fd3faf1abc8653cc6717758dfc9f24beb7571d9bdd0c4"
STRONG_REVISION = "21c9add13bc727d3a951361778e97e3ff7afd1ce"
BDB_SHA = "1afa84c7d204e078c7f44889b579404a1417bac8aa923c4ca7484caf38ed2ddf"
BDB_REVISION = "09fbdf34f82c2e020f772cb578a2bcc0383f5a32"
BDB_ID = re.compile(r"^\[Str\s*0*(\d+)\]\s*", re.I)
SEE = re.compile(r"^[\u0590-\u05ff\[\]†‡\s]+\bv\.\s")
BIBLE_REF = re.compile(r"\d{8}")


class BdbParagraphs(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.depth = 0
        self.ref = None
        self.parts = []
        self.refs = set()
        self.results = []

    def handle_starttag(self, name, attrs):
        if name == "blockquote":
            self.depth += 1
            if self.depth == 1:
                self.parts = []
                self.refs = set()
        elif self.depth and name in ("p", "li", "div", "br"):
            self.handle_data(" ")
        elif self.depth and name == "data":
            attributes = dict(attrs)
            start = attributes.get("data-start-ref", "")
            if "bible-ref" in attributes.get("class", "").split():
                if start == attributes.get("data-end-ref") and BIBLE_REF.fullmatch(start):
                    self.ref = start
            if (
                "resource-ref" in attributes.get("class", "").split()
                and attributes.get("data-resource-code") == "BDBHebrewLexicon"
            ):
                self.refs.add(attributes.get("data-content-id", ""))

    def handle_endtag(self, name):
        if name == "blockquote" and self.depth:
            if self.depth == 1:
                self.results.append((self.parts, self.refs))
            self.depth -= 1
        elif self.depth and name in ("p", "li", "div"):
            self.handle_data(" ")
        elif name == "data":
            self.ref = None

    def handle_data(self, text):
        if not self.depth:
            return
        if self.parts and self.parts[-1][1] == self.ref:
            self.parts[-1][0] += text
        else:
            self.parts.append([text, self.ref])


def plain(element):
    if element is None:
        return ""
    return " ".join("".join(element.itertext()).split())


def read_strong(path, known):
    data = path.read_bytes()
    if sha256(data).hexdigest() != STRONG_SHA:
        raise ValueError("Unexpected Strong’s Hebrew XML digest")
    for entry in ET.fromstring(data).iterfind(".//{*}entry"):
        value = entry.attrib.get("id", "")
        if not re.fullmatch(r"H\d+", value):
            continue
        key = f"H{int(value[1:]):04d}"
        if key not in known:
            continue
        fields = {
            "definition": plain(entry.find("{*}meaning")),
            "renderings": plain(entry.find("{*}usage")),
            "origin": plain(entry.find("{*}source")),
        }
        if fields["definition"] or fields["renderings"]:
            yield ("strong_hebrew", key, value, json.dumps(fields, ensure_ascii=False))


def reference_key(ref):
    return int(ref[:2]), int(ref[2:5]), int(ref[5:8])


def read_bdb(root, known, verse_ids, occurrences, shifted_refs):
    files = sorted(root.glob("*.content.json"))
    digest = sha256()
    candidates = defaultdict(list)
    for file in files:
        data = file.read_bytes()
        digest.update(file.name.encode() + b"\0" + sha256(data).digest())
        for article in json.loads(data):
            parser = BdbParagraphs()
            parser.feed(article["content"])
            for raw, target_ids in parser.results:
                text = " ".join("".join(chunk for chunk, _ in raw).split())
                number = BDB_ID.match(text)
                if number is None:
                    continue
                key = f"H{int(number[1]):04d}"
                if key not in known:
                    continue
                body = text[number.end():]
                if not body:
                    continue
                parts = []
                for segment, reference in raw:
                    if not segment.strip() and not parts:
                        continue
                    segment = re.sub(r"\s+", " ", segment)
                    if not parts:
                        segment = BDB_ID.sub("", segment.lstrip())
                    if not segment:
                        continue
                    part = {"text": segment}
                    if reference is not None:
                        ref = reference_key(reference)
                        block = verse_ids.get(ref)
                        # Link only exact single-verse matches, with positive
                        # evidence this Strong's ID occurs in the KJV verse.
                        if block in occurrences[key] and ref not in shifted_refs:
                            part["block_id"] = block
                    parts.append(part)
                alias = bool(SEE.match(body)) and len(body) < 120 and not any(r for _,r in raw)
                candidates[key].append((article["content_id"], body, parts, target_ids if alias else set()))
    if len(files) != 23 or digest.hexdigest() != BDB_SHA:
        raise ValueError("Unexpected Brown–Driver–Briggs source digest")

    for key, entries in candidates.items():
        seen = set()
        articles = []
        article_ids = {item[0] for item in entries}
        for article, text, parts, alias_targets in entries:
            if alias_targets & (article_ids - {article}) or text in seen:
                continue
            seen.add(text)
            articles.append({"article_id": article, "text": text, "parts": parts})
        if articles:
            yield ("bdb", key, articles[0]["article_id"], json.dumps({
                "text": articles[0]["text"], "articles": articles,
            }, ensure_ascii=False))


def build(base, strong, bdb, output):
    with sqlite3.connect(base.resolve().as_uri() + "?mode=ro", uri=True) as previous:
        if previous.execute("PRAGMA user_version").fetchone() != (BASE_VERSION,):
            raise ValueError("Expected the pointed Hebrew Bible asset")
        with sqlite3.connect(output) as db:
            previous.backup(db)
    with sqlite3.connect(output) as db:
        db.execute("PRAGMA foreign_keys=ON")
        known = {key for key, in db.execute(
            "SELECT strongs_canonical FROM strongs_dictionary WHERE language='H'"
        )}
        verse_ids = {
            (book, chapter, verse): block for block, book, chapter, verse in db.execute(
                "SELECT id, book_number, chapter, block_index FROM bible_blocks WHERE book_number<40"
            )
        }
        from_bible = defaultdict(set)
        for key, block in db.execute(
            "SELECT strongs_canonical, block_id FROM bible_tokens WHERE strongs_canonical LIKE 'H%'"
        ):
            from_bible[key].add(block)
        # BDB's verse labels sometimes follow Hebrew verse numbering.
        # Leave those citations in source form when the two editions differ.
        book_codes = {code: book for book,code in enumerate(
            "Gen Exod Lev Num Deut Josh Judg Ruth 1Sam 2Sam 1Kgs 2Kgs 1Chr 2Chr Ezra Neh "
            "Esth Job Ps Prov Eccl Song Isa Jer Lam Ezek Dan Hos Joel Amos Obad Jonah "
            "Mic Nah Hab Zeph Hag Zech Mal".split(), 1
        )}
        shifted = set()
        for ref, book, chapter, verse, alignment in db.execute(
            "SELECT source_ref, book_number, chapter, block_index, alignment "
            "FROM hebrew_block_verses JOIN hebrew_verses USING (source_id) "
            "JOIN bible_blocks ON bible_blocks.id=hebrew_block_verses.block_id"
        ):
            code, source_chapter, source_verse = ref.split(".")
            source = (book_codes[code], int(source_chapter), int(source_verse))
            kjv = book, chapter, verse
            if source != kjv or alignment != "full":
                shifted.update((source, kjv))

        strong_rows = list(read_strong(strong, known))
        bdb_rows = list(read_bdb(bdb, known, verse_ids, from_bible, shifted))
        if len(strong_rows) < 8600 or len(bdb_rows) < 5900:
            raise ValueError("Hebrew lexicon coverage is incomplete")
        old_bdb = {s for s, in db.execute(
            "SELECT strongs_canonical FROM lexicon_entries WHERE source_code='bdb'"
        )}
        db.execute("INSERT INTO lexicon_sources VALUES (?,?,?,?,?,?)", (
            "strong_hebrew", "James Strong’s Hebrew Dictionary",
            "https://github.com/openscriptures/HebrewLexicon", STRONG_REVISION,
            "Strong’s text public domain; Open Scriptures XML CC BY 4.0",
            f"Open Scriptures Hebrew Bible Project; HebrewStrong.xml SHA-256 {STRONG_SHA}; "
            "extracted definition, KJV renderings and derivation; normalized whitespace.",
        ))
        db.execute("UPDATE lexicon_sources SET method_note=? WHERE source_code='bdb'", (
            f"Explicit leading Strong’s numbers; retained distinct articles, omitted documented "
            f"cross-references to matched articles, and linked verified KJV citations. "
            f"23 JSON file hash list SHA-256 {BDB_SHA}; source revision {BDB_REVISION}.",
        ))
        sql = "INSERT OR REPLACE INTO lexicon_entries VALUES (?,?,?,?)"
        db.executemany(sql, strong_rows)
        db.executemany(sql, bdb_rows)
        db.execute(f"PRAGMA user_version={ASSET_VERSION}")
        if db.execute("PRAGMA foreign_key_check").fetchone():
            raise ValueError("Broken reference relationships")
        if db.execute("PRAGMA integrity_check").fetchone() != ("ok",):
            raise ValueError("Built reference DB did not pass integrity check")
        db.commit()
    return {
        "expanded_strong_entries": len(strong_rows),
        "indexed_bdb_entries": len(bdb_rows),
        "new_bdb_ids": sum(row[1] not in old_bdb for row in bdb_rows),
        "bdb_ids_with_distinct_articles": sum(len(json.loads(row[3])["articles"])>1 for row in bdb_rows),
    }


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ("base", "strong_xml", "bdb_json", "output"):
        parser.add_argument(name, type=Path)
    args=parser.parse_args()
    if args.output.exists():
        parser.error(f"Refusing to overwrite {args.output}")
    with tempfile.TemporaryDirectory(prefix=".hebrew-lexicon-",dir=args.output.parent) as scratch:
        staged=Path(scratch)/"bible_base.db"
        stats=build(args.base,args.strong_xml,args.bdb_json,staged)
        os.link(staged,args.output)
    print(json.dumps(stats,indent=2))


if __name__=="__main__":
    main()
