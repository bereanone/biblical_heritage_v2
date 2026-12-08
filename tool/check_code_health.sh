#!/bin/sh
# A local deterministic check: no LLM calls, app build, or media downloads.
set -eu
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project_root=$(CDPATH= cd -- "$script_dir/.." && pwd)
cd "$script_dir/code_health"
exec "${STUDYBIBLE_DART:-dart}" run bin/check.dart --root "$project_root" "$@"
