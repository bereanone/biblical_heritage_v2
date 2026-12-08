#!/usr/bin/env python3
"""Build the Journal's offline Webster 1828 data from the pinned transcription."""

import argparse
import csv
import gzip
import hashlib
from html.parser import HTMLParser
import io
import json
from pathlib import Path
import re

SOURCE_SHA = "5ba9750ae13e3938441721d00677f8eacf45b63bd631639de247155892e54fb0"
END_PUNCTUATION = re.compile(r"""^[\s.,!?;:"'“”()\[\]{}…]+|[\s.,!?;:"'“”()\[\]{}…]+$""")
HEADWORD = re.compile(r"[a-z]+(?:['-][a-z]+)*(?: [a-z]+(?:['-][a-z]+)*){0,2}")
PUNCTUATION = str.maketrans({ "’": "'", "‘": "'", "‐": "-", "‑": "-", "–": "-" })
PARAGRAPHS = {"p", "div", "li", "ol", "ul", "blockquote", "hr", "h1", "h2", "h3"}


class DefinitionText(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.chunks = []

    def handle_starttag(self, tag, attrs):
        if tag == "br" or tag in PARAGRAPHS:
            self.chunks.append("\n")

    def handle_endtag(self, tag):
        if tag in PARAGRAPHS:
            self.chunks.append("\n")

    def handle_data(self, data):
        self.chunks.append(data)

    def content(self):
        lines = (" ".join(line.split()) for line in "".join(self.chunks).splitlines())
        return "\n\n".join(line for line in lines if line)


def build(source, result):
    data = source.read_bytes()
    if hashlib.sha256(data).hexdigest() != SOURCE_SHA:
        raise ValueError("Unexpected Webster 1828 transcription SHA-256")
    entries = {}
    skipped = 0
    for headword, markup in csv.reader(io.StringIO(data.decode("utf-8"))):
        word = END_PUNCTUATION.sub("", " ".join(headword.lower().translate(PUNCTUATION).split()))
        if not HEADWORD.fullmatch(word):
            skipped += 1
            continue
        parser = DefinitionText()
        parser.feed(markup)
        parser.close()
        text = parser.content()
        if not text:
            skipped += 1
            continue
        variants = entries.setdefault(word, [])
        if text not in variants:
            variants.append(text)
    if len(entries) < 62000 or "1 Corinthians 10:11" not in entries["admonition"][0]:
        raise ValueError("Dictionary coverage or edition check failed")
    serial = {word: "\n\n".join(variants) for word, variants in sorted(entries.items())}
    payload = json.dumps(serial, ensure_ascii=False, separators=(",", ":")).encode()
    result.write_bytes(gzip.compress(payload, mtime=0))
    return len(entries), skipped


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    count, skipped = build(args.csv, args.output)
    print(f"{count} Webster 1828 lookup terms; {skipped} excluded source rows")
    print(f"Asset SHA-256 {hashlib.sha256(args.output.read_bytes()).hexdigest()}")


if __name__ == "__main__":
    main()
