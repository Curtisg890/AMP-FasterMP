#!/bin/bash
# Started by AMP. Runs the FasterMP server, in a sandbox where the system allows one: there it can use the
# network and change the "server" folder next to this script, nothing else. Extra arguments go to the server.
# This file comes from the template and is replaced on every update, so changes made here are lost.
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}

[[ -x $here/server/sixm-server ]] || { echo "launch.sh: FasterMP isn't installed here yet. Press Update in AMP first, then Start"; exit 1; }

# Settings from AMP. Most are the server's own options. The amp-... ones are on/off or percent
# settings, turned into options here. A value that makes no sense is skipped, not passed on.
args=(); mem=6
skip() { echo "launch.sh: AMP setting $1 = \"$2\" isn't valid, so it's ignored"; }
onoff() { # name in server.toml, value, normal value, option that changes it
  local v=${2,,}
  if [[ $v != true && $v != false ]]; then skip "$1" "$2"
  elif [[ $v != "$3" ]]; then args+=("$4")
  elif grep -qE "^$1 *= *$([[ $3 == true ]] && echo false || echo true)\b" "$here/server/server.toml" 2>/dev/null; then
    echo "launch.sh: server.toml sets $1 itself, so AMP's setting isn't used. Remove that line to use AMP's"
  fi
}
percent() { if [[ $2 =~ ^(100|[1-9]?[0-9])$ ]]; then args+=("--$1" "$(printf '%d.%02d' $(($2 / 100)) $(($2 % 100)))"); else skip "$1" "$2"; fi; }
while (($#)); do
  v=${2-}
  case $1 in
    --amp-wanted) onoff wanted "$v" true --no-wanted;;
    --amp-cops) onoff cops "$v" true --no-cops;;
    --amp-ambient) onoff ambient "$v" true --no-ambient;;
    --amp-nameplates) onoff nameplates "$v" true --no-nameplates;;
    --amp-npc-punches) onoff npc_punches "$v" false --npc-punches;;
    --amp-fuel-empty-stops-engine) onoff fuel_empty_stops_engine "$v" false --fuel-empty-stops-engine;;
    --amp-explosions) onoff explosions "$v" false --explosions;;
    --amp-script-explosions) onoff script_explosions "$v" false --script-explosions;;
    --amp-traffic) percent traffic "$v";;
    --amp-people) percent people "$v";;
    --amp-memory) if [[ $v =~ ^[0-9]{1,3}$ ]]; then mem=$((10#$v)); else skip "memory limit" "$v"; fi;;
    --time) if [[ $v =~ ^([01]?[0-9]|2[0-3]):[0-5][0-9]$ ]]; then args+=(--time "$v"); else skip time "$v"; fi;;
    --max-wanted) if [[ $v =~ ^[0-6]$ ]]; then args+=(--max-wanted "$v"); else skip max_wanted "$v"; fi;;
    --anticheat) if [[ $v =~ ^(off|log|kick)$ ]]; then args+=("--anticheat=$v"); else skip anticheat "$v"; fi;;
    --anticheat-ban) if [[ $v =~ ^[1-9][0-9]{0,3}[mhd]$ ]] && ! [[ $v == *d && ${v%d} -gt 3650 ]]; then args+=(--anticheat-ban "$v"); else skip anticheat_ban "$v"; fi;;
    --description|--tags) [[ -z $v ]] || args+=("$1=$v");;
    --no-open-port) args+=("$1"); shift; continue;;
    *) args+=("$1"); [[ $# -lt 2 ]] || args+=("$v");;
  esac
  shift; [[ $# -eq 0 ]] || shift
done
set -- "${args[@]}"

# Keep it from starving other programs. Needs systemd for this user; without it, it starts with no limit.
cap=()
if ((mem)); then
  cap=(systemd-run --user --scope --quiet --collect -p MemoryMax="${mem}G" -p TasksMax=512)
  "${cap[@]}" true 2>/dev/null || { echo "launch.sh: the memory limit isn't available on this system, starting without it"; cap=(); }
fi

# The sandbox (bubblewrap). Where it can't be used, such as inside a container, the server runs without it.
sandbox=(bwrap --ro-bind /usr /usr --symlink usr/lib /lib --symlink usr/lib64 /lib64 --symlink usr/bin /bin
  --ro-bind-try /etc/resolv.conf /etc/resolv.conf --ro-bind-try /etc/hosts /etc/hosts
  --ro-bind-try /etc/nsswitch.conf /etc/nsswitch.conf --ro-bind-try /etc/ssl/certs /etc/ssl/certs --ro-bind-try /etc/pki /etc/pki
  --proc /proc --dev /dev --tmpfs /tmp --bind "$here/server" /srv --chdir /srv
  --unshare-all --share-net --die-with-parent --new-session --cap-drop ALL
  --clearenv --setenv PATH /usr/bin --setenv HOME /srv --setenv LANG C.UTF-8)
if ! "${sandbox[@]}" /usr/bin/true 2>/dev/null; then
  echo "launch.sh: no sandbox available (bubblewrap is missing or not allowed here), starting without it"
  sandbox=(env -i PATH=/usr/bin:/bin HOME="$here/server" LANG=C.UTF-8)
fi

# AMP signals this script; pass that on to the server itself so it says goodbye and closes cleanly.
# (Signalling the sandbox around it would kill it outright.)
server_pid() {
  local p kids=("$box") next
  while ((${#kids[@]})); do
    next=()
    for p in "${kids[@]}"; do
      [[ $(cat "/proc/$p/comm" 2>/dev/null) == sixm-server ]] && { echo "$p"; return; }
      next+=($(pgrep -P "$p"))
    done
    kids=("${next[@]}")
  done
}
stopping=
stop() { stopping=1; local p; p=$(server_pid); if [[ $p ]]; then kill -TERM "$p"; else kill -TERM "$box" 2>/dev/null; fi; }
trap stop TERM INT HUP

exec 3<&0
cd "$here/server"
setsid "${cap[@]}" "${sandbox[@]}" ./sixm-server "$@" <&3 3<&- &
box=$!
exec 3<&-

# Looks for a new FasterMP build a minute after starting, then every 6 hours. AMP picks up the message.
( trap 'kill "$z" 2>/dev/null; exit' TERM; t=60
  while :; do sleep "$t" & z=$!; wait "$z"; bash "$here/update.sh" --check 2>/dev/null | grep -F '[INFO]'; t=21600; done ) </dev/null &
checker=$!
trap 'kill "$checker" 2>/dev/null' EXIT

wait "$box"; rc=$?
while kill -0 "$box" 2>/dev/null; do wait "$box"; rc=$?; done
[[ $stopping ]] && exit 0
exit "$rc"
