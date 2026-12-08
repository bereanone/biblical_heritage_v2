# Cross-platform content correction workflow

Start this workflow automatically for every reported content or reader defect.
Its purpose is to make a correction reach every applicable display, narration,
and update path, rather than fixing only the path where it was first observed.

1. Identify the exact defect and the user's expected result. Record the work,
   edition/source digest, stable reference, paragraph/block/cue identity, app
   version, device, selected audio package, and displayed reader implementation.
   Verify the intended wording against an appropriate source. Keep that source
   and the original defective assets intact.
2. Trace every representation of the affected passage: original EPUB/HTML,
   direct-file reader output (both text and markup), canonical document blocks,
   legacy/search/reference copies, speech input, prerecorded audio, cue metadata,
   caches, source-hash gates, manifests, and package selection. A corrected
   canonical database does not prove that the direct EPUB reader is corrected.
3. Maintain an evidence matrix for iPhone, iPad, Android, Mac, and Watch.
   For each applicable platform record display path, narration path, installed
   content version, correction delivery, and proof level. Mark unsupported Watch
   capabilities not applicable and unavailable device checks unverified. Inspect
   connected authorized devices where practical. Do not substitute build success,
   a simulator, an asset hash, ASR, or another platform for physical or audible
   proof. Follow the user's current installation scope.
4. Correct the narrow shared cause and any platform-specific consumers. Preserve
   stable paragraph/navigation identities, reference codes, reading positions,
   and user annotations. Separate published corrections from untouched original
   source evidence; retain a reversible record of changed content rows/assets.
   Protect user-modified content and unrecognized editions from blanket rewrites.
5. Match repaired audio to the user-approved voice, wording, loudness, natural
   delivery, and surrounding pauses. Preserve existing cue times and surrounding
   pauses. Any unavoidable timing change must be explicitly reviewed before
   promotion and every dependent timing reference updated; never introduce an
   unreviewed timing shift. Provide a context sample
   containing the unchanged passages before and after the repair. State whether
   automated transcription or the user actually verified the sound.
6. Make app updates replace stale managed text and audio automatically. Check
   both old and new installed data, direct reader parsing, idempotent startup
   corrections, reimport, hash/version changes, cached recordings, optional
   packages, interrupted installs, and selection precedence. Verify replacements
   completely before selecting them; retain the prior working package on failure.
   Never require a user to clear data, delete a book, reimport, reset settings,
   or reinstall from scratch to receive a published correction.
7. Add focused regression checks for the actual failed path and update behavior.
   Exercise the actual affected source when available. Validate shipped manifests,
   asset digests, source compatibility, and cue alignment. Include negative checks
   for unrelated editions and user data. Keep release build numbers synchronized
   across phone, tablet, Android, Mac, and Watch components when preparing a release.
8. Install only within the user's authorized device scope, after a verified data
   backup. Reuse existing verified copies of unchanged library databases and audio;
   do not transfer those large files again for routine app updates. Check the exact
   device identity and saved file size/modification metadata before reusing a
   database base file, and verify the retained local digest. Save changed user data,
   database WAL files, settings, and reading positions separately. Keep one stored
   copy of each identical backup file while preserving complete restore records.
   Test the installed updated app, not just a staged package. Compare
   the affected visible passage and selected recording; confirm expected controls.
   Distinguish installed/selected assets, actual visual or playback observations,
   and human acceptance. Record unavailable checks as remaining work.
9. Before releasing to everyone, rehearse an in-place update over an older
   affected installation on each applicable available platform and verify user
   data preservation and automatic content replacement. Do not claim seamless
   all-platform delivery while applicable platform/update checks remain unverified.
   Local user testing may proceed before release readiness; store submission
   remains subject to the user's existing authorization boundary.

Keep a compact incident receipt with the evidence matrix, changed assets/paths,
backups, validation, installed targets, human acceptance, and outstanding checks.
Report what is actually fixed without requiring the user to interpret build logs.

## Android USB test delivery

The connected Samsung is a test vehicle. Do not upload or publish to Google Play
without the user explicitly authorizing that action. Compare actual source and
packaged assets; a build number does not establish whether corrections are present.

The Play-installed app and the existing USB test app have different signing keys.
Preserve both applications and their data. Use the guarded `usbTestApplicationId`
option with `com.deanbowen.bibleappmac.ministrytest`, explicit test signing, and an
Android update counter greater than the installed test app when updating over USB.
Never uninstall the Play app to bypass a signature mismatch.

Install-time packs retain original Flutter asset paths. Include both library audio
packs alongside Bible audio and reader voices; verify every compiled asset occurs
exactly once and matches its digest. Verify every generated APK remains below the
Android signature parser size limit before installing. Confirm the actual installed
AssetManager can open the approved recordings; archive checks alone do not prove it.

## Book-player reading-speed standard

On Mac, iPhone, iPad, and Android, book playback exposes a labeled `Speed` control
near Play. On Mac, separate it from the transport cluster toward the center of
the row. Narrow screens may place it directly beneath the transport. Reading
speed must be accessible without opening scrolling settings. Show the current
multiplier and label 1.0× as Normal in the menu. Use the shared
`ReadingSpeedButton` for recorded and generated narration.

Keep speed, silent autoscrolling, and playback-follow scrolling independent.
Changing speed while paused must leave playback paused and preserve the selected
word/location. Save the preference and apply it to the player actually producing
the audio. When the Watch owns the phone player, send the speed change to that
player and reflect its reported rate; never start a second player.

The current supported range is 0.75×–1.5×. Speed changes do not regenerate or
replace approved audio. Any future redesign must retain an obvious, labeled
speed control and a Normal reset on each applicable platform.

Audio Off is a saved playback preference. Saving it stops narration and hides
Play and Speed, including prerecorded playback. Text selection, chapter changes,
stale callbacks, repeat actions, and Watch commands must not turn Audio back on.
Turning Audio On restores paused controls without starting speech. Silent
autoscrolling remains available independently of the audio preference.

## Default book timing and saved narration

Every shipped recorded book must include acoustic word anchors for its exact
recording and source paragraphs. Word timings are enabled automatically; there
is no opt-in setting. Play from here uses the selected word when verified,
otherwise the nearest reliable earlier word, then the paragraph or chapter
opening. Never estimate a word seek from paragraph percentage or jump forward.
Preserve narration bytes, pace, loudness, text, reference codes and user data.
Map source words across equivalent whitespace, poetry and printed page markers.
Only apply supplements after exact recording and cue-fingerprint validation;
an incomplete or unrelated supplement must leave existing playback usable.

The app plays saved audio on every platform. Whole-book synthesis is disabled,
including cache-miss, scrolling and remote-command fallbacks. Only a user note
save may request speech creation. Cache note chunks durably and reuse them for
normal playback, speed changes and loops; opening a presentation or encountering
a missing note recording must never start a synthesis job. Old notes without a
saved recording need save-time preparation, not on-demand playback synthesis.

## EGW narration voice

Ellen G. White books use the approved SC3 voice for all audible text, including
Bible quotations, Bible references, headings, and source dates. Never switch these
passages to the Bible narrator. A voice label alone does not prove perceptual
consistency: retain the actual conditioning-recording digest and generation
provenance, and treat any listener-reported voice drift as a rejected take.
Preserve printed text and clickable citation links when changing speech input.


## Acceptance for every recorded book

Apply the established corrections to every Top Shelf title through the shared
reader and narration preparation paths. Validate the actual saved recording;
changing speech preparation does not repair an existing audio file.

- Expand source dates into full month names and natural day/year wording.
  October and November must never be spoken as phonetic abbreviations.
- Expand every Bible citation, including subsequent chapters, verse lists and
  ranges, with full book names and the words chapter, verse/verses and through.
  Preserve the printed text, clickable links and verified paginated ref codes.
- Keep each approved narrator throughout that author's text, Bible quotations,
  headings and references. Preserve the two approved author voices in Lessons
  on Faith; use SC3 throughout EGW books and Baritone1 throughout Cross.
- Align word anchors to the final encoded recording. Play from here starts at
  the reliable selected word or nearest reliable earlier word/sentence, with
  the paragraph or chapter opening as the final fallback. Never skip forward.
- Preserve natural delivery, complete word boundaries and matched volume at
  every repair join. Keep the approved question/answer rhythm where applicable.
- Clear stale playback errors after successful playback or navigation; titles
  and author blocks fall back to their recorded chapter opening.
- Cover the installed Mac, iPhone, iPad and Android paths and the applicable
  Watch/phone controls. Preserve personal data and update corrected packages
  in place. Recheck publication gates after any audio replacement.

Automated recognition differences are review leads, not confirmed speech errors.
Resolve them against the exact source and audio; do not silently waive flags or
rewrite historical text to match an inaccurate recording. Keep installed human
acceptance separate from source, build, package and automated-check evidence.


## Published references and verified continuations

Keep every established published reference code unchanged. When a scan-verified
continuation is typeset as a separate heading or text block without its own
published paragraph number, attach a StudyBible continuation locator to its
published parent: for example, `WOR 101.1.1` extends `WOR 101.1`. Record
`reference_origin: studybible_continuation`, the published parent, and the
continuation index separately; never present the extension as publisher-assigned.
Use the existing Show/Hide Ref Codes setting and omit these locators from speech.
Do not increment later paragraph numbers, merge source blocks, change stable
identities, alter selection offsets, or shift existing audio timing.

Only apply continuation metadata and restored typography to verified source
editions and passages. Preserve centered continuation headings and bold run-in
headings as printed; a run-in heading remains part of its original paragraph.
The verified Chapter 6 continuation “Union with Christ” is distinct from the
Chapter 7 article with the same title.
