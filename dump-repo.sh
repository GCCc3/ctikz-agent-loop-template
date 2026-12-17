#!/usr/bin/env bash
# Dump the repository tree and file contents into a single text file.
# Usage: ./dump-repo.sh [OUTPUT_FILE]
# Default output: <repository root>/repo-dump.txt
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT="${1:-$ROOT_DIR/repo-dump.txt}"
if [[ "$OUTPUT" != /* ]]; then
  OUTPUT="$PWD/$OUTPUT"
fi
mkdir -p "$(dirname "$OUTPUT")"

TMP_OUT="$(mktemp)"
trap 'rm -f "$TMP_OUT"' EXIT

# Collect repository files. In a git work tree, tracked and untracked files are
# included while .gitignore'd runtime/vendor state is skipped. Otherwise fall
# back to find with common generated-directory exclusions.
REL_FILES=()
if git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  while IFS= read -r -d '' path; do
    abs="$ROOT_DIR/$path"
    [[ "$abs" == "$OUTPUT" ]] && continue
    case "$path" in
      *.swp|*.swo|*~|.DS_Store) continue ;;
    esac
    [[ -f "$abs" ]] && REL_FILES+=("$path")
  done < <(git -C "$ROOT_DIR" ls-files -z --cached --others --exclude-standard)
else
  while IFS= read -r -d '' path; do
    abs="$ROOT_DIR/$path"
    [[ "$abs" == "$OUTPUT" ]] && continue
    case "$path" in
      *.swp|*.swo|*~|.DS_Store) continue ;;
    esac
    REL_FILES+=("$path")
  done < <(cd "$ROOT_DIR" && find . -type f \
    \( -path './.git/*' -o -path './.venv/*' -o -path '*/__pycache__/*' \
       -o -path './current/*' -o -path './current-control/*' \
       -o -path './iterations/*' -o -path './iterations-control/*' \
       -o -path './logs/*' -o -path './tmp/*' \) -prune \
    -o -type f -printf '%P\0')
fi

if ((${#REL_FILES[@]} > 0)); then
  mapfile -t REL_FILES < <(printf '%s\n' "${REL_FILES[@]}" | LC_ALL=C sort -u)
fi

{
  printf 'REPOSITORY DUMP\n'
  printf 'Root: %s\n' "$ROOT_DIR"
  printf 'Generated: %s\n\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"

  printf '============================================================\n'
  printf 'DIRECTORY TREE\n'
  printf '============================================================\n'
  printf '.\n'
  if ((${#REL_FILES[@]} > 0)); then
    printf '%s\n' "${REL_FILES[@]}" | awk -F/ '
      {
        n = split($0, parts, "/")
        for (i = 1; i <= n; i++) {
          key = ""
          for (j = 1; j <= i; j++) {
            key = key (j > 1 ? "/" : "") parts[j]
          }
          if (!(key in seen)) {
            seen[key] = 1
            indent = ""
            for (j = 1; j < i; j++) indent = indent "  "
            print indent parts[i] (i < n ? "/" : "")
          }
        }
      }'
  fi

  for path in "${REL_FILES[@]+"${REL_FILES[@]}"}"; do
    abs="$ROOT_DIR/$path"
    printf '\n============================================================\n'
    printf 'FILE: %s\n' "$path"
    printf '============================================================\n'
    if [[ -s "$abs" ]] && ! LC_ALL=C grep -Iq . "$abs"; then
      printf '[binary file omitted: %s bytes]\n' "$(wc -c < "$abs" | tr -d ' ')"
    else
      cat "$abs"
      if [[ -s "$abs" && -n "$(tail -c 1 "$abs")" ]]; then
        printf '\n'
      fi
    fi
  done
} > "$TMP_OUT"

mv "$TMP_OUT" "$OUTPUT"
trap - EXIT
printf 'Wrote repository dump to %s (%s files)\n' "$OUTPUT" "${#REL_FILES[@]}"
