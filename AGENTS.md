# StudyBible development instructions

## Automatic correction workflow

Whenever the user reports a text, pronunciation, narration, reader-navigation,
scroll-follow, or content-update defect, automatically start the cross-platform
correction workflow in `docs/content-correction-workflow.md` as part of that
same repair. Do not wait for a separate request to compare platforms.

Check iPhone, iPad, Android, Mac, and the Watch's applicable companion behavior.
A shared source-code fix does not establish that all installed platforms display
or play it correctly. Explicitly report any platform or runtime path not verified.

Preserve the user's originals, notes, annotations, bookmarks, reading positions,
settings, accepted narrator identities, and unrelated local changes. Never
uninstall an app or reset its data to make a correction appear successful.

Complete the already authorized repair while adding the workflow evidence.
Do not create recurring polling jobs or extra chats merely to follow this rule.

Audio repairs must match the user-approved narrator and surrounding delivery.
Do not introduce volume jumps, abrupt joins, altered surrounding pauses, or cue
misalignment. Keep existing surrounding timing intact; any unavoidable timing
change needs explicit review before promotion. Verify a before/repair/after
context sample, and keep automated measurements distinct from user listening.

## Update scope

For future updates, replace only the components that changed. Use the target
platform's supported signing and installation mechanisms, preserve saved data,
and reuse unchanged offline books, audio, and other assets already on the device.
Check the actual transfer size before starting an install.

On iPhone and iPad, use separate publisher content delivery for small app
updates once the device has a verified offline content store. Confirm offline
access after the transition. Get the user's approval before any full transfer
required for the one-time migration or an update that cannot use this path.

## Source and data storage

Keep source, tests, small manifests, and restore tools in GitHub. Large app data
is checksum-versioned in the private Google Drive project; see docs/cloud-data.md
and data/cloud-data-20261102.json. Restore required ignored inputs before builds
or data-dependent tests. OneDrive is for long-term archives. Verify cloud copies
before reclaiming local data, and preserve installed-app data and active workers.

## File size and complexity (required)

Run `./tool/check_code_health.sh` after Dart source changes and before builds or
declaring a source change ready, including direct Flutter/component-only builds.
Respond to early warnings by extracting focused responsibilities while changes
are small. The gate checks file/type/function length, decision complexity and
control-flow nesting; see `docs/code-health.md` for limits and scope.

Do not increase or regenerate `tool/code_health/baseline.json` to silence a
failure. It freezes only existing oversized/complex symbols, not entire files.
After reducing legacy debt, run `./tool/check_code_health.sh --ratchet` and
include the lowered baseline with the change. Verify each extraction's behavior;
do not split code mechanically or move long functions into new files unchanged.
The checker is deterministic and requires no LLM tokens or app-content downloads.
