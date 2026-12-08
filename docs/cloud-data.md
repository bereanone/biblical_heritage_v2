# StudyBible data and source storage

The application source, small configuration manifests, tests, and restore tools
belong in GitHub. Large book payloads, databases, approved audio, model files,
source datasets, and locally built narration frameworks are saved in the private
Google Drive StudyBible2 project. OneDrive is for long-term archives.

## Current data checkpoint

- Date: November 2, 2026.
- Google Drive folder: https://drive.google.com/drive/folders/1jAkLH2eG_yXbag2imc2f45Ydhd7MZkGv
- Manifest: `data/cloud-data-20261102.json`.
- Contents: every regular asset and source-data file, local package sources and
  native frameworks, plus the large audit reports removed from Git.
- Identical contents are stored once in numbered ZIP archives and a small
  supplemental evidence archive.
- Each archive and each restored file has a SHA-256 checksum in the manifest.

The source commit removes large payloads from Git tracking without deleting the
working files. Existing approved recordings, live app data, and installed apps
are unaffected. Git history is not rewritten. These are build inputs, not a
backup of a device's current notes or app settings.

## Restore a fresh checkout

Download all numbered ZIP files from the private folder above to a local folder.
Keep the files needed for a build available offline. Then run from the checkout:

```sh
python3 tool/restore_cloud_data.py --archives /path/to/downloaded-archives
python3 tool/restore_cloud_data.py --verify-only
```

The restore tool checks the required archives before writing files and checks
each restored object. It skips files already matching the checkpoint and refuses
to overwrite differing local files. Use an empty checkout or preserve differing
files separately before restoring. It never downloads from an unauthenticated
public URL or changes sharing permissions.

Normal app updates should reuse verified unchanged library/audio backup data.
Save changed notes, annotations, settings, database WAL files, and reading
positions separately. Do not repeatedly copy a complete unchanged library.

After a verified upload, build payloads may be kept only in Google Drive. Restore
them before running builds or tests that read the shipped data. Installed apps
have their own bundled data and do not read payloads from the source checkout.


## Rebuild the Scrivener 1894 Greek Bible asset

The November 2 archive contains Bible reference version `20261005`. The app
now expects version `2026111503`, which adds the Hebrew source and dictionaries after Greek. After restoring and verifying the checkpoint,
build the derived asset from the pinned open Scrivener 1894 data revision.

```sh
git clone https://github.com/honza/textus-receptus /tmp/studybible-scrivener
git -C /tmp/studybible-scrivener checkout 2bac2dae4a0961c84d6d544a40cbef8b8d8c4e32
python3 tool/source_text_verification/build_scrivener_bible.py \
  /tmp/studybible-scrivener/data/gnt.flat.json \
  assets/databases/bible_base.db assets/databases/bible_base.next.db
mv assets/databases/bible_base.next.db assets/databases/bible_base.db
```

The importer checks the source digest and verse coverage, writes to a separate
database, and validates its integrity before it can replace the asset. The
Bible database records the source and revision in `greek_source`. The dataset
maintainer releases the data without limits on use. The checkout provides the
source, including accents and morphology. Bible verse IDs and KJV text remain
the same.


## Add the pointed Hebrew and Aramaic source

Starting with the Greek asset at version `20261115`, run the next importer to
generate version `2026111502`.

```sh
git clone https://github.com/openscriptures/morphhb /tmp/studybible-morphhb
git -C /tmp/studybible-morphhb checkout db6c5c9b46b8f39346f10915ddb1a70dcd429901
python3 tool/source_text_verification/build_pointed_hebrew_bible.py \
  /tmp/studybible-morphhb assets/databases/bible_base.db \
  assets/databases/bible_base.next.db && \
  mv assets/databases/bible_base.next.db assets/databases/bible_base.db
```

The text is the public-domain Westminster Leningrad Codex. Original work of
the Open Scriptures Hebrew Bible available at
https://github.com/openscriptures/morphhb. Source morphology and annotations
are licensed under https://creativecommons.org/licenses/by/4.0/. The
importer removes morpheme separators, preserves cantillation in the verse
text, records the written form and its traditional reading, and aligns
verified word forms to KJV phrases. Partial verse mappings and uncertain
word matches retain the existing word lookup.


## Enrich Strong’s Hebrew and Brown–Driver–Briggs entries

Starting with the pointed Hebrew asset at version `2026111502`, download the
two pinned public-source editions and build version `2026111503`.

```sh
git clone https://github.com/openscriptures/HebrewLexicon /tmp/studybible-hebrew-lexicon
git -C /tmp/studybible-hebrew-lexicon checkout 21c9add13bc727d3a951361778e97e3ff7afd1ce
git clone https://github.com/BibleAquifer/BDBHebrewLexicon /tmp/studybible-bdb
git -C /tmp/studybible-bdb checkout 09fbdf34f82c2e020f772cb578a2bcc0383f5a32
python3 tool/lexicon/enrich_hebrew_entries.py assets/databases/bible_base.db \
  /tmp/studybible-hebrew-lexicon/HebrewStrong.xml /tmp/studybible-bdb/eng/json \
  assets/databases/bible_base.next.db && \
  mv assets/databases/bible_base.next.db assets/databases/bible_base.db
```
