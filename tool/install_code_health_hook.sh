#!/bin/sh
# Preserve LFS hooks and any pre-existing custom pre-commit hook.
set -eu
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$script_dir/.."
hook=$(git rev-parse --git-path hooks/pre-commit)
if [ -e "$hook" ]; then
  if grep -q 'StudyBible code-health gate' "$hook"; then
    exit 0
  fi
  printf '%s\n' "Existing pre-commit hook preserved: $hook" >&2
  printf '%s\n' 'Add tool/check_code_health.sh --quiet to that hook manually.' >&2
  exit 1
fi
mkdir -p "$(dirname -- "$hook")"
cat > "$hook" <<'HOOK'
#!/bin/sh
# StudyBible code-health gate; no changes to the existing Git LFS hooks.
set -eu
root=$(git rev-parse --show-toplevel)
exec "$root/tool/check_code_health.sh" --quiet
HOOK
chmod +x "$hook"
printf '%s\n' "Installed code-health gate: $hook"
