import hashlib
import json
import sqlite3
from pathlib import Path
import tempfile
import unittest

from tool.stage_publisher_content import INDEX, audio_packages, check_top_shelf_audio, stage


class PublisherStagingTest(unittest.TestCase):
    def test_first_install_repeat_and_changed_book(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            source = root / "source"

            def write(key, data):
                path = source / key
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(data)
                return hashlib.sha256(data).hexdigest()

            def manifest(book):
                library = "assets/bundled_library/"
                sha = write(library + "files/example", book)
                resources = [{"asset": library + "files/example", "sha256": sha, "bytes": len(book)}]
                catalog = library + "catalog.db"
                write(library + "manifest.json", json.dumps({
                    "catalog_asset": catalog, "catalog_sha256": write(catalog, b"catalog"),
                    "resources": resources}).encode())
                write(library + "audio.json", b'{"packages":[]}')
                write(library + "word_timings.json", b'{"fingerprints":{}}')
                write("assets/audio/qwen_bible/catalog.json", b'{"chapters":[]}')

            write(INDEX, b'{"schema":1,"mode":"bundled"}')
            write("AssetManifest.bin", b"preserved")
            manifest(b"original")
            def run(label, bridge=False):
                return stage(source, root / label, root / "objects", "https://example.invalid/content/", bridge)
            self.assertEqual(run("bridge", True)["new_objects"], 2)
            self.assertTrue((root / "bridge/assets/bundled_library/files/example").exists())
            self.assertEqual(run("split")["new_object_bytes"], 0)
            self.assertFalse((root / "split/assets/bundled_library/files/example").exists())
            manifest(b"revised")
            self.assertEqual(run("changed")["new_object_bytes"], len(b"revised"))
            write("assets/bundled_library/files/example", b"tampered")
            with self.assertRaisesRegex(ValueError, "catalog mismatch"):
                run("invalid")
            self.assertFalse((root / "invalid").exists())


    def test_only_a_pinned_audio_package_can_be_replaced(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            library = root / "assets/bundled_library"
            library.mkdir(parents=True)
            (library / "audio.json").write_text(
                json.dumps({"packages": [{"id": "book", "sha256": "previous"}]})
            )
            overlay = library / "top_shelf_audio.json"
            replacement = {"id": "book", "sha256": "updated", "replaces_sha256": "previous"}
            overlay.write_text(json.dumps({"packages": [replacement]}))
            self.assertEqual(audio_packages(root), [replacement])
            overlay.write_text(json.dumps({"packages": [{**replacement, "replaces_sha256": "wrong"}]}))
            with self.assertRaisesRegex(ValueError, "Invalid Top Shelf recording replacement"):
                audio_packages(root)


    def test_full_shelf_requires_complete_recordings_for_exact_editions(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            library = root / "assets/bundled_library"
            library.mkdir(parents=True)
            with sqlite3.connect(library / "catalog.db") as db:
                db.execute("CREATE TABLE library_items(id TEXT, title TEXT, file_hash TEXT)")
                db.executemany("INSERT INTO library_items VALUES (?, ?, ?)", [
                    ("one", "First Book", "a" * 64),
                    ("two", "Second Book", "b" * 64),
                ])

            def store(name, data):
                pin = hashlib.sha256(data).hexdigest()
                key = "assets/bundled_library/files/" + pin
                path = root / key
                path.parent.mkdir(exist_ok=True)
                path.write_bytes(data)
                return {"asset": key, "sha256": pin, "name": name, "bytes": len(data)}

            def package(book, source_hash, chapter=1):
                audio = store("chapter.mp3", book.encode())
                manifest = store("audio-manifest.json", json.dumps({
                    "requires_source_sha256": source_hash,
                    "total_chapters": 1,
                    "tracks": [{"chapter": chapter, "file": audio["name"], "sha256": audio["sha256"]}],
                }).encode())
                return {"id": book, "delivery": "assets", "requires_source_sha256": source_hash,
                        "sha256": manifest["sha256"], "files": [manifest, audio]}

            def file_info(key):
                path = root / key
                if path.is_file():
                    content = path.read_bytes()
                    return (hashlib.sha256(content).hexdigest(), len(content))
                return None

            first = package("one", "a" * 64)
            (library / "audio.json").write_text(json.dumps({"packages": [first]}))
            catalog = {"catalog_asset": "assets/bundled_library/catalog.db", "top_shelf": ["one", "two"]}
            supplement = library / "top_shelf_audio.json"
            def check():
                check_top_shelf_audio(root, catalog, audio_packages(root), file_info)
            with self.assertRaisesRegex(ValueError, "Second Book.*exact edition"):
                check()
            wrong_edition = package("two", "c" * 64)
            supplement.write_text(json.dumps({"packages": [wrong_edition]}))
            with self.assertRaisesRegex(ValueError, "Second Book.*exact edition"):
                check()
            supplement.write_text(json.dumps({"packages": [package("two", "b" * 64, chapter=2)]}))
            with self.assertRaisesRegex(ValueError, "incomplete recording chapters"):
                check()
            second = package("two", "b" * 64, chapter=0)
            supplement.write_text(json.dumps({"packages": [second]}))
            check()
            (root / second["files"][1]["asset"]).unlink()
            with self.assertRaisesRegex(ValueError, "Second Book.*missing or damaged"):
                check()


if __name__ == "__main__":
    unittest.main()
