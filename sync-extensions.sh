#!/usr/bin/env bash
set -euo pipefail

# Synchronisiert ausgewählte Beispiel-Extensions aus dem pi-Paket nach agent/extensions/.
#   ./sync-extensions.sh

[[ $# -eq 0 ]] || { echo "Usage: $0" >&2; exit 2; }

PKG_NAME="@earendil-works/pi-coding-agent"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_DIR="$SCRIPT_DIR/agent/extensions"

find_upstream() {
  local cand bin dir
  while IFS= read -r cand; do
    [[ -n "$cand" && -d "$cand/examples/extensions" ]] && { printf '%s\n' "$cand/examples/extensions"; return 0; }
  done < <(pnpm list -g --parseable 2>/dev/null | grep "/$PKG_NAME\$" || true)

  cand="$(npm root -g 2>/dev/null || true)"
  [[ -n "$cand" && -d "$cand/$PKG_NAME/examples/extensions" ]] && { printf '%s\n' "$cand/$PKG_NAME/examples/extensions"; return 0; }

  bin="$(command -v pi || true)"
  if [[ -n "$bin" ]]; then
    dir="$(dirname "$(readlink -f "$bin")")"
    while [[ "$dir" != "/" ]]; do
      if [[ -f "$dir/package.json" ]] && grep -q "\"name\"[[:space:]]*:[[:space:]]*\"$PKG_NAME\"" "$dir/package.json"; then
        [[ -d "$dir/examples/extensions" ]] && { printf '%s\n' "$dir/examples/extensions"; return 0; }
      fi
      dir="$(dirname "$dir")"
    done
  fi
  return 1
}

UPSTREAM="$(find_upstream)" || {
  echo "Fehler: $PKG_NAME/examples/extensions nicht gefunden." >&2
  pnpm list -g --parseable >&2 2>/dev/null || true
  exit 1
}

echo "Quelle: $UPSTREAM"
echo "Ziel:   $LOCAL_DIR"

mapfile -t available < <(cd "$UPSTREAM" && ls -1 -- *.ts 2>/dev/null | sort)
(( ${#available[@]} )) || { echo "Fehler: keine *.ts in $UPSTREAM" >&2; exit 1; }

state_of() {
  local src="$UPSTREAM/$1" dst="$LOCAL_DIR/$1"
  if [[ ! -e "$dst" ]]; then printf 'neu'
  elif cmp -s -- "$src" "$dst"; then printf 'aktuell'
  else printf 'geändert'; fi
}

n_new=0; n_chg=0; n_cur=0
for name in "${available[@]}"; do
  case "$(state_of "$name")" in
    neu)      n_new=$((n_new+1)) ;;
    geändert) n_chg=$((n_chg+1)) ;;
    aktuell)  n_cur=$((n_cur+1)) ;;
  esac
done
echo "Stand: $n_new neu, $n_chg geändert, $n_cur aktuell (von ${#available[@]} verfügbar)"

selected=()

if command -v fzf >/dev/null 2>&1; then
  mapfile -t selected < <(
    printf '%s\n' "${available[@]}" |
      fzf --multi --height=80% --prompt='Extensions > ' \
          --header='TAB markieren · CTRL-A alle · ENTER übernehmen · ESC abbrechen' \
          --bind 'ctrl-a:select-all'
  )
  (( ${#selected[@]} )) || { echo "Abgebrochen."; exit 0; }
else
  echo
  i=1
  for name in "${available[@]}"; do
    printf '  %2d) %-32s [%s]\n' "$i" "$name" "$(state_of "$name")"
    i=$((i+1))
  done
  printf '\nNummern (z.B. "1 3 5"), "a" = alle, "q" = abbrechen\n'
  read -r -p '> ' answer || true
  answer="${answer:-}"
  case "${answer,,}" in
    q)  echo "Abgebrochen."; exit 0 ;;
    a)  selected=("${available[@]}") ;;
    "") echo "Nichts ausgewählt."; exit 0 ;;
    *)
      for n in $answer; do
        if [[ "$n" =~ ^[0-9]+$ ]] && (( n >= 1 && n <= ${#available[@]} )); then
          selected+=("${available[$((n-1))]}")
        else
          echo "Ungültige Nummer: $n" >&2
        fi
      done
      ;;
  esac
  (( ${#selected[@]} )) || { echo "Nichts ausgewählt."; exit 0; }
fi

mapfile -t selected < <(printf '%s\n' "${selected[@]}" | sort -u)

mkdir -p "$LOCAL_DIR"
same=0; changed=(); new=(); missing=()
for ext in "${selected[@]}"; do
  src="$UPSTREAM/$ext"; dst="$LOCAL_DIR/$ext"
  [[ -f "$src" ]] || { missing+=("$ext"); continue; }
  if [[ ! -e "$dst" ]]; then
    new+=("$ext")
    cp -- "$src" "$dst"
  elif cmp -s -- "$src" "$dst"; then
    same=$((same+1))
  else
    changed+=("$ext")
    cp -- "$src" "$dst"
  fi
done

echo
echo "ausgewählt:  ${#selected[@]}"
echo "aktuell:     $same"
(( ${#changed[@]} )) && echo "geändert:    ${changed[*]}"
(( ${#new[@]} ))     && echo "neu:         ${new[*]}"
(( ${#missing[@]} )) && echo "FEHLT:       ${missing[*]}"

(( ${#missing[@]} )) && exit 1