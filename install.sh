#!/usr/bin/env bash
# Installs / removes the mod on a Linux gaming PC over SSH (key login).
#   HOST=<pc> ./install.sh            install (stops if the game is running)
#   HOST=<pc> ./install.sh --wait     wait until the game has ended, then install
#   HOST=<pc> ./install.sh --remove   remove the mod
# Optional: VODKA_DIR (relative to the home directory on the PC)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
MODE=${1:-install}
case $MODE in install|--wait|--remove) ;; *) sed -n '2,6p' "$0"; exit 2 ;; esac
[[ -n ${HOST:-} ]] || { sed -n '2,6p' "$0"; exit 2; }
VODKA_DIR=${VODKA_DIR:-VODKA/v0.9.2/vodka}
SSH=(ssh -o BatchMode=yes -o ServerAliveInterval=30 "$HOST")

if [[ $MODE != --remove ]]; then
    SUMS=$(sha256sum plugins/sleep_mod.asi scripts/sleep_mod.luau scripts/sleep_mod/motel.png | awk '{print $1}' | paste -sd' ')
    TMP=$("${SSH[@]}" 'mkdir -p ~/.cache && mktemp -d ~/.cache/sleep_mod.XXXXXX')
    scp -q -o BatchMode=yes plugins/sleep_mod.asi scripts/sleep_mod.luau scripts/sleep_mod/motel.png "$HOST:$TMP/"
fi

"${SSH[@]}" bash -s -- "$MODE" "$VODKA_DIR" "${TMP:--}" ${SUMS:-} <<'R'
set -euo pipefail
mode=$1 dir=$HOME/$2 tmp=$3
[[ $tmp == - ]] || trap 'rm -rf -- "$tmp"' EXIT
running() { pgrep -x main >/dev/null; }          # name of the game process under Proton
[[ -d $dir/plugins && -d $dir/scripts ]] || { echo "VISE folders missing: $dir"; exit 1; }
if running; then
    [[ $mode == --wait ]] || { echo "The game is still running. Quit it first, or use --wait."; exit 3; }
    echo "Game is running, waiting for it to end ..."
    while running; do sleep 5; done
    sleep 5
    running && { echo "The game was restarted right away, nothing installed."; exit 3; }
fi
# "ausruhen" was the name before 1.2.0; both versions together would show every prompt twice
old=("$dir/plugins/ausruhen.asi" "$dir/scripts/ausruhen.luau")
if [[ $mode == --remove ]]; then
    rm -fv -- "$dir/plugins/sleep_mod.asi" "$dir/scripts/sleep_mod.luau" "$dir/scripts/sleep_mod/motel.png" "${old[@]}"
    rmdir -- "$dir/scripts/sleep_mod" 2>/dev/null || true
    exit 0
fi
read -r a b c < <(cd "$tmp" && sha256sum sleep_mod.asi sleep_mod.luau motel.png | awk '{print $1}' | paste -sd' ')
[[ $a == "$4" && $b == "$5" && $c == "$6" ]] || { echo "Checksum mismatch after the transfer"; exit 1; }
data=$HOME/.local/share/vodka
bak=$data/backups/before-sleep_mod-$(date +%Y%m%d-%H%M%S).tgz
mkdir -p "$data/backups"
tar -C "$data" -czf "$bak" data && tar -tzf "$bak" >/dev/null
echo "Saves backed up: $bak"
install -m 644 "$tmp/sleep_mod.asi" "$dir/plugins/sleep_mod.asi"
install -D -m 644 "$tmp/motel.png" "$dir/scripts/sleep_mod/motel.png"
install -m 644 "$tmp/sleep_mod.luau" "$dir/scripts/sleep_mod.luau"
rm -fv -- "${old[@]}"
echo "Installed: $dir/plugins/sleep_mod.asi, $dir/scripts/sleep_mod.luau, $dir/scripts/sleep_mod/motel.png"
R
