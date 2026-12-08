# Webster’s 1828 in the Journal and eLibrary

Select a word or short phrase in a Quarterly lesson or eLibrary book and
choose **Define** in Range Actions. The definition opens over the reading
view. The lookup uses bundled data offline.
It tries the selected headword first, then a few common inflections. It
shows the matched headword when the spelling differs from the selection.

The source is Noah Webster’s *An American Dictionary of the English
Language* (1828), from the [Akai Tsurugi transcription](https://github.com/akaitsurugi/webster1828)
at commit `b52403774b5b24d01377bbab29f642be226e9bb4`. The historical text is
public domain. The transcription and the adapted data asset are available
under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/).
The asset converts definition markup to plain paragraphs, normalizes
headword keys, and groups distinct entries under the same headword.
The source transcription is a work in progress.

To reproduce the dictionary asset from the repository root:

```sh
git clone https://github.com/akaitsurugi/webster1828 /tmp/webster-1828-source
git -C /tmp/webster-1828-source checkout b52403774b5b24d01377bbab29f642be226e9bb4
python3 tool/lexicon/build_webster_1828.py /tmp/webster-1828-source/webster1828.csv \\
  assets/journal/webster_1828.json.gz
```

The build checks the original CSV digest and records the generated asset digest.
Repeat this step after restoring an asset checkpoint that predates the dictionary.
