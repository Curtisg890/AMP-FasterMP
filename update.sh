#!/bin/bash
# Updates the FasterMP server next to this script. AMP runs it for Update; launch.sh runs "--check".
#   update.sh           install the latest release if it's newer (the server must be stopped),
#                       or set up a new server if there isn't one here yet
#   update.sh --check   only say so if there's a newer one
# This file comes from the template and is replaced on every update, so changes made here are lost.
# Only releases signed with FasterMP's own key are installed. Any problem leaves the current version alone.
set -euo pipefail
ROOT=https://fastermp.app/downloads
BIN=sixm-server-linux-x86_64
PUBKEY=4ff860b1fac61cad8bddc5d74929ec740df2a81506e20d71ad8309efe26e0377
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd); srv=$here/server
check=; [[ ${1:-} == --check ]] && check=1
say() { echo "FasterMP update: $*"; }
fresh=; [[ -s $srv/sixm-server ]] || fresh=1
die() { if [[ $fresh ]]; then say "$* FasterMP isn't installed yet; press Update to try again."; else say "$* The current version was left as it is."; fi; exit 1; }
[[ ! $fresh || ! $check ]] || exit 0
[[ -w $here ]] || die "can't write to $here."
[[ $(uname -m) == x86_64 ]] || die "FasterMP needs a 64-bit Intel or AMD computer."
for t in curl openssl flock pgrep setsid tar; do command -v $t >/dev/null || die "the program '$t' is needed and isn't installed."; done
[[ $(openssl version) =~ ^OpenSSL\ ([3-9]|[1-9][0-9])\. ]] || die "OpenSSL 3 or newer is needed to check downloads, and this system has $(openssl version | cut -c1-30)."
[[ ! -f $here/launch.sh || -x $here/launch.sh ]] || chmod +x "$here/launch.sh"
unhex() { printf '%b' "$(sed 's/../\\x&/g' <<<"$1")"; }

# Runs a server program offline in a sandbox, with only a scratch folder to write to. Where there's no sandbox
# (such as in a container) it runs as it is; its signature has already been checked by then.
sandbox() { # folder option (--ro-bind or --bind), folder, program, its arguments
  local how=$1 dir=$2 exe=$3; shift 3
  local b=(bwrap --ro-bind /usr /usr --symlink usr/lib /lib --symlink usr/lib64 /lib64 --symlink usr/bin /bin
    --proc /proc --dev /dev --tmpfs /tmp --unshare-all --die-with-parent --new-session --cap-drop ALL
    --clearenv --setenv PATH /usr/bin --setenv HOME /tmp)
  if "${b[@]}" /usr/bin/true 2>/dev/null; then
    "${b[@]}" "$how" "$dir" /srv --ro-bind "$exe" /run/server --chdir /srv timeout 60 /run/server "$@" </dev/null
  else
    (cd "$dir" && env -i PATH=/usr/bin:/bin HOME="$W" timeout 60 "$exe" "$@" </dev/null)
  fi
}
box() { sandbox --ro-bind "$srv" "$@"; }
build_of() { box "$1" --version 2>/dev/null | grep -oiE 'build[ =:]*[0-9]+' | grep -oE '[0-9]+' | head -1; }

exec 9>"$here/.update.lock"; flock -n 9 || { [[ $check ]] || say "another update is already running."; exit 0; }
W=$(mktemp -d "$here/.update.XXXXXX"); trap 'rm -rf -- "$W"' EXIT
get() { curl --proto '=https' --proto-redir '=https' -fsSL --connect-timeout 15 --max-time "$2" --retry 2 -o "$W/$1" "$ROOT/$1" 2>"$W/err"; }

{ get update.json 30 && get update.sig 30; } || die "couldn't reach fastermp.app ($(head -c 150 "$W/err"))."
sig=$(tr -d '[:space:]' < "$W/update.sig")
[[ $sig =~ ^[0-9a-fA-F]{128}$ ]] || die "the release signature isn't readable."
unhex "$sig" > "$W/sig.bin"
unhex "302a300506032b6570032100$PUBKEY" > "$W/key.der"
openssl pkeyutl -verify -pubin -inkey "$W/key.der" -keyform DER -rawin -in "$W/update.json" -sigfile "$W/sig.bin" >/dev/null 2>&1 \
  || die "the release signature is WRONG, so it wasn't used."
# The file is signed, so reading it with simple patterns is safe
info=$(tr -d '[:space:]' < "$W/update.json")
new=$(grep -oE '"build":[0-9]+' <<<"$info" | sort -u | cut -d: -f2 || true)
sum=$(grep -oE '"servers":\{[^}]*\}' <<<"$info" | grep -oE "\"$BIN\":\"[0-9a-f]{64}\"" | cut -d'"' -f4 || true)
[[ $new =~ ^[0-9]+$ ]] || die "the release file isn't in the expected format."
[[ $sum =~ ^[0-9a-f]{64}$ ]] || die "the release file isn't in the expected format."

if [[ $fresh ]]; then
  say "installing build $new..."
  get "$BIN" 300 || die "the download failed ($(head -c 150 "$W/err"))."
  [[ $(sha256sum < "$W/$BIN") == "$sum "* ]] || die "the download doesn't match the signed release."
  chmod 755 "$W/$BIN"; mkdir -m 700 "$W/server"
  # the server writes its own default settings and resources, into a scratch folder first
  srv=$W/server
  [[ $(build_of "$W/$BIN") == "$new" ]] || die "it doesn't run on this machine."
  sandbox --bind "$srv" "$W/$BIN" init >"$W/init" 2>&1 && [[ -s $srv/server.toml ]] || { tail -5 "$W/init"; die "it couldn't write its default settings."; }
  srv=$here/server; [[ -d $srv ]] || mkdir -m 700 "$srv"
  tar -C "$W/server" -cf - . | tar -C "$srv" --skip-old-files -xf - || die "couldn't copy the files into place."
  mv -f "$W/$BIN" "$srv/sixm-server"
  say "installed build $new. Press Start to run it."; exit 0
fi
have=$(build_of "$srv/sixm-server" || true); have=${have:-0}
if [[ $(sha256sum < "$srv/sixm-server") == "$sum "* ]]; then [[ $check ]] || say "already on the latest version (build $new)."; exit 0; fi
((new >= have)) || { [[ $check ]] || say "the published build $new is older than yours ($have), so nothing was changed."; exit 0; }
if [[ $check ]]; then echo "[$(date +%T)] [INFO] A new server update is available! v$new (this server is on build $have; press Update in AMP)"; exit 0; fi

for p in $(pgrep -x sixm-server || true); do
  [[ $(stat -Lc %d:%i "/proc/$p/exe" 2>/dev/null) != "$(stat -c %d:%i "$srv/sixm-server")" ]] || die "stop the server first, then update."
done
say "downloading build $new (you have $have)..."
get "$BIN" 300 || die "the download failed ($(head -c 150 "$W/err"))."
[[ $(sha256sum < "$W/$BIN") == "$sum "* ]] || die "the download doesn't match the signed release."
chmod 755 "$W/$BIN"
[[ $(build_of "$W/$BIN") == "$new" ]] || die "the new version doesn't run on this machine."
box "$W/$BIN" --check-config >"$W/cfg" 2>&1 || { tail -5 "$W/cfg"; die "the new version doesn't accept your server.toml."; }

mkdir -p "$here/update-backups"; chmod 700 "$here/update-backups"
tar -C "$here" -czf "$W/old.tgz" server || die "the backup failed."
mv "$W/old.tgz" "$here/update-backups/build-$have-$(date +%Y%m%d-%H%M%S).tar.gz"
ls -1t "$here"/update-backups/build-*.tar.gz | tail -n +4 | xargs -r -d '\n' rm --
mv -f "$W/$BIN" "$srv/sixm-server"
say "updated from build $have to build $new. The previous version is in update-backups."
