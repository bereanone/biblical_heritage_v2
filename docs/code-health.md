# File size and complexity guard

Run `./tool/check_code_health.sh` from the project root after Dart changes.
This deterministic development tool uses no LLM tokens and adds no code or
dependencies to the installed app. Its separate Dart package uses the analyzer
parser without resolving Flutter imports, building the app or fetching media.

| Metric | Early warning above | Failure above |
| --- | ---: | ---: |
| Physical lines per file, including comments and blank lines | 400 | 600 |
| Lines per class, mixin, enum or extension | 250 | 400 |
| Lines per function, method, constructor or callback | 40 | 80 |
| Decision complexity per executable | 10 | 15 |
| Nested control-flow depth per executable | 3 | 5 |

Warnings are a prompt to extract a focused responsibility while the change is
still small. Hard-limit violations fail with a nonzero exit code. Fix behavior
and verify each extraction rather than splitting mechanically to meet a count.
These metrics catch growth; they cannot prove that a design is simple or bug-free.

## Scope and measurement

All app Dart under `lib/`, including `part` files, plus the monitor's own
`tool/code_health/lib/` and `bin/` are scanned. Tests, vendor packages and build
outputs are outside this production-source check. Only explicit generated
suffixes `.g.dart`, `.freezed.dart`, `.mocks.dart`, `.gr.dart` are excluded.
Missing source roots, syntax errors and a missing baseline fail the check.

Executable length includes signatures and constructor initializers. Decision
complexity starts at 1 and adds one for each if, loop (including collection
if/for), catch, non-default switch statement case, switch expression case,
case guard, ternary, `&&`, `||`, `??` and `??=`. Control-flow depth counts nested
if/loop/switch/catch/ternary nodes. Nested callbacks are measured individually
and contribute to their enclosing executable. Strings/comments do not introduce
decisions. This is a conservative syntax-based metric, not a behavioral proof.

The console shows regressions, early warnings and the six largest files. The
complete machine-readable report is `.dart_tool/code_health/report.json`.

## Existing oversized code

The initial `tool/code_health/baseline.json` captures the current worktree on
December 1, 2026, including previously authorized work in progress. It freezes
each existing violation by file, symbol and metric. It does not approve that
debt or exempt an entire file: new long/complex functions still fail, and each
existing over-limit measurement may only stay level or decrease.

After reducing existing debt, run:

```sh
./tool/check_code_health.sh --ratchet
```

This removes or lowers old allowances; it cannot bless any increased or new
violation. Commit the tightened baseline with the extraction. Never increase
allowances or regenerate the baseline to silence a failure. CI also compares
the baseline with the prior push or PR base and rejects new/increased allowances.

## Automatic gates

The local Mac build wrapper runs the gate before invoking Xcode. Install the
local commit gate with `./tool/install_code_health_hook.sh`; it preserves Git
LFS hooks and refuses to overwrite an existing custom pre-commit hook. The hook
checks the working tree, so keep changes coherent when committing. Both can be
run with `STUDYBIBLE_DART=/absolute/path/to/dart` if Dart is not on PATH.

The checked-in GitHub Actions workflow runs the checker and its tests on relevant
pushes and pull requests. It uses a source-only checkout and installs only the
small checker package, not the Flutter app dependencies or publisher content.
The workflow will become active when these changes are pushed. Making its job
a required merge check is a repository administrator setting, not performed here.

Fresh checkout dependency setup and monitor tests:

```sh
cd tool/code_health
dart pub get --enforce-lockfile
dart analyze
dart test
```

Developer automation must run this gate before declaring a source change ready,
including builds made by direct Flutter commands rather than the Mac wrapper.
