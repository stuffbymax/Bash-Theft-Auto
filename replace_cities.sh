#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="."
DRY_RUN=0
INCLUDE_SAVES=0
INCLUDE_PLUGINS=0
BACKUP=1

usage() {
  cat <<'EOF'
Usage: ./replace_cities.sh [options] [repo_dir]

Replaces GTA city names (and property prefixes) in Bash-Theft-Auto with real-world ones.

Options:
  --dry-run          Show what would change without modifying any files
  --include-saves    Also update files in saves/
  --include-plugins  Also update .sh files in plugins/
  --no-backup        Do not create .bak backup copies
  -h, --help         Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)         DRY_RUN=1; shift ;;
    --include-saves)   INCLUDE_SAVES=1; shift ;;
    --include-plugins) INCLUDE_PLUGINS=1; shift ;;
    --no-backup)       BACKUP=0; shift ;;
    -h|--help)         usage; exit 0 ;;
    -*)                echo "Unknown option: $1" >&2; usage; exit 1 ;;
    *)                 REPO_DIR="$1"; shift ;;
  esac
done

if [[ ! -d "$REPO_DIR" ]]; then
  echo "Error: directory not found: $REPO_DIR" >&2
  exit 1
fi

# Collect target files
targets=()
for script in bta.sh bta-beta.sh bta_testing.sh; do
  [[ -f "$REPO_DIR/$script" ]] && targets+=("$REPO_DIR/$script")
done

if (( INCLUDE_PLUGINS )) && [[ -d "$REPO_DIR/plugins" ]]; then
  while IFS= read -r -d '' f; do
    targets+=("$f")
  done < <(find "$REPO_DIR/plugins" -maxdepth 1 -type f -name '*.sh' -print0)
fi

if (( INCLUDE_SAVES )) && [[ -d "$REPO_DIR/saves" ]]; then
  while IFS= read -r -d '' f; do
    targets+=("$f")
  done < <(find "$REPO_DIR/saves" -type f ! -name '*.bak' -print0)
fi

if (( ${#targets[@]} == 0 )); then
  echo "Error: no Bash-Theft-Auto game scripts found in '$REPO_DIR'." >&2
  exit 1
fi

# Build sed replacement script (POSIX ERE)
SED_SCRIPT="$(mktemp)"
trap 'rm -f "$SED_SCRIPT"' EXIT

cat > "$SED_SCRIPT" <<'EOF'
# Main cities & regions
# (Also covers "Port of Los Santos", "Los Santos International Airport", etc.)
s/Los Santos/Los Angeles/g
s/San Fierro/San Francisco/g
s/Las Venturas/Las Vegas/g
s/Vice City/Miami/g
s/Liberty City/New York City/g
s/Blaine County/Imperial County/g

# Property prefixes in available_properties (e.g., "LS Luxury Car Showroom" -> "LA Luxury Car Showroom")
# Anchored so Bash commands/variables like "ls" or "LS_FOO" are untouched.
s/(^|["'=[:space:]])LS ([A-Z])/\1LA \2/g
s/(^|["'=[:space:]])LC ([A-Z])/\1NYC \2/g
s/(^|["'=[:space:]])VC ([A-Z])/\1MIA \2/g
s/(^|["'=[:space:]])BC ([A-Z])/\1IC \2/g

# Optional: uncomment if you also want GTA neighborhoods/landmarks replaced
# s/Vinewood Hills/Hollywood Hills/g
# s/Grand Senora Desert/Sonoran Desert/g
# s/Alamo Sea/Salton Sea/g
# s/Mount Chiliad/Mount San Jacinto/g
# s/Fort Zancudo/March Air Base/g
# s/Sandy Shores/Bombay Beach/g
# s/Alderney/New Jersey/g
# s/Hove Beach/Brighton Beach/g
# s/South Bohan/South Bronx/g
EOF

for file in "${targets[@]}"; do
  tmp="$(mktemp)"
  sed -E -f "$SED_SCRIPT" "$file" > "$tmp"

  if cmp -s "$file" "$tmp"; then
    echo "No changes: $file"
    rm -f "$tmp"
    continue
  fi

  if (( DRY_RUN )); then
    echo "=== Dry run diff: $file ==="
    diff -u "$file" "$tmp" || true
    rm -f "$tmp"
  else
    if (( BACKUP )) && [[ ! -f "${file}.bak" ]]; then
      cp -p "$file" "${file}.bak"
    fi
    # Preserve original permissions when replacing
    chmod --reference="$file" "$tmp" 2>/dev/null || true
    mv "$tmp" "$file"
    echo "Updated: $file"

    # Syntax-check shell scripts
    if [[ "$file" == *.sh ]]; then
      if bash -n "$file"; then
        echo "  Syntax OK: $file"
      else
        echo "  WARNING: syntax check failed for $file" >&2
      fi
    fi
  fi
done

if (( ! DRY_RUN )); then
  echo
  echo "Checking for any remaining (case-insensitive) GTA city mentions..."
  grep -niE 'Los Santos|San Fierro|Las Venturas|Vice City|Liberty City|Blaine County' "${targets[@]}" \
    || echo "None found."
fi
