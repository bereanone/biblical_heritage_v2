#!/usr/bin/env python3
"""Stage publisher media separately from a compiled Flutter asset directory.

Use a fresh app-assets destination, before signing. Keep the objects directory
between releases. Its HTTPS URL serves immutable files named by their SHA-256.
Bridge builds keep the media embedded and seed the same on-device store offline.
"""
import argparse
import hashlib
import json
import os
import sqlite3
from pathlib import Path
import shutil
import tempfile
from urllib.parse import urlsplit


INDEX = Path("assets/publisher_delivery.json")


def managed(key):
    return (key.startswith("assets/bundled_library/files/") or
            key.startswith("assets/bundled_library/word_timings/") or
            key == "assets/bundled_library/catalog.db" or
            (key.startswith("assets/audio/") and key.endswith((".m4a", ".mp3", ".wav", ".onnx", ".bin"))))


def digest(path):
    with path.open("rb") as stream:
        digest = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
        return digest.hexdigest()


def audio_packages(source):
    library = source / "assets/bundled_library"
    base = json.loads((library / "audio.json").read_text())["packages"]
    packages = {package["id"]: package for package in base}
    if len(packages) != len(base):
        raise ValueError("Recording catalog contains duplicate package IDs")
    shelf = library / "top_shelf_audio.json"
    if shelf.is_file():
        included = set()
        for package in json.loads(shelf.read_text())["packages"]:
            key = package["id"]
            previous = packages.get(key)
            replacement = package.get("replaces_sha256")
            if key in included or (
                replacement is not None if previous is None
                else replacement != previous["sha256"]
            ):
                raise ValueError(f"Invalid Top Shelf recording replacement: {key}")
            included.add(key)
            packages[key] = package
    return list(packages.values())

def check_top_shelf_audio(source, library, packages, file_info):
    """Require every explicitly published shelf book to have complete audio."""
    shelf_ids = library.get("top_shelf", [])
    if not shelf_ids:
        return
    catalog = source / library["catalog_asset"]
    with sqlite3.connect(f"{catalog.resolve().as_uri()}?mode=ro", uri=True) as db:
        books = {
            book_id: (title, source_hash)
            for book_id, title, source_hash in db.execute(
                "SELECT id, title, file_hash FROM library_items"
            )
        }
    errors = []
    for book_id in shelf_ids:
        if book_id not in books:
            errors.append(f"{book_id}: book is missing from the catalog")
            continue
        title, source_hash = books[book_id]
        matches = [
            package for package in packages
            if package.get("delivery") == "assets"
            and (
                package.get("requires_source_sha256") == source_hash
                if source_hash
                else package.get("library_item_id") == book_id
                and not package.get("requires_source_sha256")
            )
        ]
        if len(matches) != 1:
            errors.append(f"{title}: expected one included recording for the exact edition")
            continue
        package = matches[0]
        members = {member["name"]: member for member in package["files"]}
        manifest = members.get("audio-manifest.json")
        if len(members) != len(package["files"]) or not manifest or manifest["sha256"] != package["sha256"]:
            errors.append(f"{title}: recording manifest identity is invalid")
            continue
        missing = [
            name for name, member in members.items()
            if file_info(member["asset"]) != (member["sha256"], member["bytes"])
        ]
        if missing:
            errors.append(f"{title}: missing or damaged recording asset {missing[0]}")
            continue
        recorded = json.loads((source / manifest["asset"]).read_text())
        if (recorded.get("requires_source_sha256") != source_hash if source_hash
                else recorded.get("library_item_id") != book_id):
            errors.append(f"{title}: the recording manifest names a different edition")
            continue
        tracks = recorded.get("tracks", [])
        # An edition can include a recorded introduction as chapter zero.
        first = tracks[0].get("chapter") if tracks else None
        if (first not in (0, 1) or len(tracks) != recorded.get("total_chapters")
                or [track["chapter"] for track in tracks] != list(range(first, first + len(tracks)))
                or len({track["file"] for track in tracks}) != len(tracks)
                or any(
                    not track["file"].lower().endswith((".mp3", ".wav"))
                    or track["file"] not in members
                    or track["sha256"] != members[track["file"]]["sha256"]
                    for track in tracks
                )):
            errors.append(f"{title}: incomplete recording chapters")
    if errors:
        raise ValueError("Top Shelf recordings are incomplete:\n- " + "\n- ".join(errors))


def check_catalogs(source, files):
    """Every resource the signed catalogs promise must be in this build."""
    def read(key):
        return json.loads((source / key).read_text())

    def check(key, expected, size=None):
        actual = files.get(key)
        if not actual or actual[0] != expected or (size is not None and actual[1] != size):
            raise ValueError(f"Publisher catalog mismatch: {key}")

    library = read("assets/bundled_library/manifest.json")
    check(library["catalog_asset"], library["catalog_sha256"])
    referenced = list(library["resources"])
    packages = audio_packages(source)
    for package in packages:
        if package.get("delivery") == "assets":
            referenced.extend(package["files"])
    for timings in read("assets/bundled_library/word_timings.json")["fingerprints"].values():
        referenced.extend(timings)
    for row in referenced:
        check(row["asset"], row["sha256"], row["bytes"])
    check_top_shelf_audio(source, library, packages, lambda key: tuple(files.get(key, ())))
    for chapter in read("assets/audio/qwen_bible/catalog.json")["chapters"]:
        check(chapter["asset"], chapter["audioSha256"])


def stage(source, output, objects, base_url, bridge):
    url = urlsplit(base_url)
    if url.scheme != "https" or not url.hostname or url.query or url.fragment or url.username or url.password:
        raise ValueError("Use the HTTPS directory URL for published objects")
    source, output, objects = (path.resolve() for path in (source, output, objects))
    for a, b in ((source, output), (source, objects), (objects, output)):
        if a == b or a in b.parents or b in a.parents:
            raise ValueError("Source, staged assets, and objects must be separate directories")
    if not (source / "AssetManifest.bin").is_file() or output.exists():
        raise ValueError("Expected compiled Flutter assets and a fresh destination")
    previous_index = source / INDEX
    if not previous_index.is_file() or json.loads(previous_index.read_text()).get("mode") != "bundled":
        raise ValueError("Build the full app with publisher delivery support before staging")
    objects.mkdir(parents=True, exist_ok=True)
    output.parent.mkdir(parents=True, exist_ok=True)
    files = {}
    added_bytes = 0
    added_objects = 0
    total = 0
    # Rename only a complete directory into place. Publish the index after objects.
    with tempfile.TemporaryDirectory(dir=output.parent) as scratch:
        staged = Path(scratch) / "assets-tree"
        staged.mkdir()
        for src in sorted(source.rglob("*")):
            if not src.is_file():
                continue
            rel = src.relative_to(source)
            if rel == INDEX:
                continue
            size = src.stat().st_size
            if managed(rel.as_posix()) and size:
                sha = digest(src)
                files[rel.as_posix()] = [sha, size]
                total += size
                target = objects / sha
                if target.exists():
                    if target.stat().st_size != size or digest(target) != sha:
                        raise ValueError(f"Corrupt published object {sha}")
                else:
                    # Store independent bytes. Incremental builds can rewrite input files.
                    with tempfile.NamedTemporaryFile(dir=objects, delete=False) as part:
                        temporary = Path(part.name)
                    try:
                        shutil.copyfile(src, temporary)
                        if digest(temporary) != sha:
                            raise ValueError(f"Input changed during packaging: {rel}")
                        temporary.chmod(0o644)
                        os.replace(temporary, target)
                    finally:
                        temporary.unlink(missing_ok=True)
                    added_bytes += size
                    added_objects += 1
                if not bridge:
                    continue
            dst = staged / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dst)
        check_catalogs(source, files)
        if not files:
            raise ValueError("No publisher content found")
        config = {"schema": 1, "mode": "bridge" if bridge else "split",
                  "base": base_url.rstrip("/") + "/", "files": files}
        (staged / INDEX).parent.mkdir(parents=True, exist_ok=True)
        (staged / INDEX).write_text(json.dumps(config, separators=(",", ":")) + "\n")
        staged.rename(output)
    return {"files": len(files), "content_bytes": total, "new_objects": added_objects,
            "new_object_bytes": added_bytes}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("source", "output", "objects"):
        parser.add_argument(arg, type=Path)
    parser.add_argument("--base-url", required=True)
    parser.add_argument("--bridge", action="store_true")
    args = parser.parse_args()
    print(json.dumps(stage(args.source, args.output, args.objects, args.base_url, args.bridge)))
