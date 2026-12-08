#!/usr/bin/env python3
"""Stage an isolated core Android candidate; never rewrite the source checkout.

The core build keeps the Bible, its recorded audio, loop cues, narration voices
and study databases. Top Shelf books, their recordings and bundled captures are
left out; they arrive through the in-app Get actions instead.

Usage: python3 tool/prepare_android_core_candidate.py /absolute/new/directory
Then, in that directory (test signing and the isolated test package only):
  ORG_GRADLE_PROJECT_testBedDebugSigning=true \
  ORG_GRADLE_PROJECT_playAssetDelivery=true \
  ORG_GRADLE_PROJECT_usbTestApplicationId=com.deanbowen.bibleappmac.ministrytest \
  flutter build appbundle --release
"""
import json
import subprocess
import sys
from pathlib import Path
import shutil

CORE_PACKS = ('bible_audio_1', 'bible_audio_2', 'reader_voices')
ALL_PACKS = CORE_PACKS + ('library_audio_1', 'library_audio_2')
EXCLUDED_ASSETS = ('bundled_library/', 'scans/', 'databases/eLibrary.db',
                   'databases/Databases/',
                   'databases/Graphics/', 'databases/PDFs/', 'databases/ePubs/',
                   'databases/download_reports/')


def replace_once(path: Path, old: str, new: str) -> None:
    text = path.read_text()
    if text.count(old) != 1:
        raise SystemExit(f'Expected one match in {path}: {old[:60]!r}')
    path.write_text(text.replace(old, new))


def main() -> None:
    source = Path(__file__).resolve().parents[1]
    destination = Path(sys.argv[1]).resolve()
    if destination.exists():
        raise SystemExit('Choose a new, nonexistent staging directory.')
    if destination == source or source in destination.parents:
        raise SystemExit('Staging must be outside the source checkout.')
    destination.mkdir(parents=True)
    # Working-tree snapshot: tracked and untracked, unignored files as they are
    # now, so uncommitted work is built exactly without being committed.
    listed = subprocess.check_output(
        ['git', 'ls-files', '-co', '--exclude-standard', '-z'], cwd=source)
    for name in filter(None, listed.decode().split('\0')):
        if name.startswith('assets/'):
            continue
        origin = source / name
        if not origin.is_file():
            continue  # Deleted in the working tree.
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(origin, target)
    excludes = [f'--exclude=/{item}' for item in EXCLUDED_ASSETS]
    subprocess.run(['rsync', '-a', '--exclude=.DS_Store', *excludes,
                    f'{source}/assets/', f'{destination}/assets/'], check=True)
    (destination / 'assets/publisher_delivery.json').write_text(
        json.dumps({'schema': 1, 'mode': 'core'}, separators=(',', ':')))

    pubspec = destination / 'pubspec.yaml'
    lines = pubspec.read_text().splitlines(keepends=True)
    kept = [line for line in lines
            if line.strip() != '- assets/databases/eLibrary.db'
            and not line.strip().startswith(('- assets/bundled_library/',
                                             '- assets/scans/'))]
    if len(lines) - len(kept) != 12:
        raise SystemExit(f'Unexpected asset list: removed {len(lines) - len(kept)}')
    pubspec.write_text(''.join(kept))

    quoted = ', '.join(f'"{name}"' for name in ALL_PACKS)
    replace_once(destination / 'android/settings.gradle.kts', f'listOf({quoted})',
                 'listOf(' + ', '.join(f'"{n}"' for n in CORE_PACKS) + ')')
    replace_once(destination / 'android/app/build.gradle.kts',
                 'setOf(' + ', '.join(f'":{n}"' for n in ALL_PACKS) + ')',
                 'setOf(' + ', '.join(f'":{n}"' for n in CORE_PACKS) + ')')
    stager = destination / 'tool/stage_play_asset_packs.py'
    replace_once(stager, "PACKS = ('bible_audio_1', 'bible_audio_2', 'reader_voices', "
                 "'library_audio_1', 'library_audio_2')", f'PACKS = {CORE_PACKS!r}')
    replace_once(stager, '    library = json.loads((source / "assets/bundled_library/'
                 'manifest.json").read_text())\n', '')
    replace_once(stager, '    check_top_shelf_audio(source, library, audio_packages(source), '
                 'file_info)\n', '')
    replace_once(stager, "    library = [p for p in (source / 'assets/bundled_library/files')"
                 ".rglob('*') if p.is_file()]\n", '    library = []\n')

    local = source / 'android/local.properties'
    if local.exists():
        # SDK paths only; no signing keys or credentials are copied.
        sdk = [line for line in local.read_text().splitlines()
               if line.startswith(('sdk.dir=', 'flutter.sdk='))]
        (destination / 'android/local.properties').write_text('\n'.join(sdk) + '\n')
    head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=source).decode()
    status = subprocess.check_output(['git', 'status', '--short'], cwd=source).decode()
    (destination / 'ANDROID_CORE_CANDIDATE_SOURCE.txt').write_text(
        f'HEAD {head}Working-tree snapshot (uncommitted files included):\n{status}'
        f'Excluded assets: {", ".join(EXCLUDED_ASSETS)}\nPacks: {", ".join(CORE_PACKS)}\n')
    print(destination)


if __name__ == '__main__':
    main()
