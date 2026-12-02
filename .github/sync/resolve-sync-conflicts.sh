#!/usr/bin/env bash
# Auto-resolve the conflict classes this fork has actually seen when merging
# upstream/master. Anything outside those classes fails the job with the file
# list, so the failure stays actionable instead of being silently dropped.
#
# Run from the repository root with a conflicted merge in progress, right after
# `git merge upstream/master` failed. The script commits the merge when every
# conflict was resolved.
set -euo pipefail

menu_test='apps/desktop/tests/main-startup.spec.ts'
menu_patch='.github/sync/desktop-linux-menu-tests.patch'

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT

mapfile -t conflicts < <(git diff --name-only --diff-filter=U)
if [ "${#conflicts[@]}" -eq 0 ]; then
  echo "no conflicts to resolve"
  exit 0
fi

echo "conflicts:"
printf '  %s\n' "${conflicts[@]}"

failed=0
for file in "${conflicts[@]}"; do
  case "$file" in
    .gitignore)
      # Both sides only append at the end of the file; keep both blocks.
      git show ":2:${file}" > "$tmpdir/ours"
      git show ":1:${file}" > "$tmpdir/base"
      git show ":3:${file}" > "$tmpdir/theirs"
      git merge-file --union "$tmpdir/ours" "$tmpdir/base" "$tmpdir/theirs" || true
      cp "$tmpdir/ours" "$file"
      git add "$file"
      echo "  resolved by union: $file"
      ;;
    apps/desktop/tests/main-startup.spec.ts)
      # Upstream owns this spec; re-apply the fork's Linux menu expectations on top.
      git checkout --theirs -- "$file"
      if git apply --3way "$menu_patch"; then
        git add "$file"
        echo "  resolved by patch: $file"
      else
        echo "::error::auto-resolution patch failed for ${file}; resolve locally and update ${menu_patch}"
        failed=1
      fi
      ;;
    README.md|README.zh.md|README.i18n.yaml|*/README.md|*/README.zh.md|*/README.i18n.yaml)
      # Bilingual package docs are generated upstream; the fork no longer edits them.
      git checkout --theirs -- "$file"
      git add "$file"
      echo "  resolved by taking upstream: $file"
      ;;
    *)
      echo "::error::unhandled conflict: ${file}"
      failed=1
      ;;
  esac
done

if [ "$failed" -ne 0 ]; then
  echo "::error::unresolved conflicts remain:"
  git diff --name-only --diff-filter=U || true
  exit 1
fi

if [ -n "$(git diff --name-only --diff-filter=U)" ]; then
  echo "::error::unresolved conflicts remain:"
  git diff --name-only --diff-filter=U
  exit 1
fi

git commit --no-edit
echo "merge committed: $(git log --oneline -1)"
