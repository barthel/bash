#!/bin/bash
# port-update.sh: MacPorts-Upgrade mit Rückfrage, wenn für ein Update noch kein Binärarchiv existiert.
#
# Ablauf: selfupdate, dann pro veraltetem Port prüfen, ob auf packages.macports.org ein Archiv für
# die neue Version liegt. Mit Archiv wird direkt aktualisiert (port -b). Ohne Archiv zeigt das Skript
# das Datum der Portfile-Änderung und fragt: [k]ompilieren, [w]arten oder [a]lle übrigen warten.
# Ist die Portfile-Änderung jünger als PORT_WAIT_DAYS Tage (Standard 7), wartet der Port ohne Rückfrage:
# Binärarchive erscheinen meist innerhalb weniger Tage. Erst danach kommt die Abfrage. Lässt sich das
# Alter nicht ermitteln, wird gefragt. PORT_WAIT_DAYS=0 schaltet die Wartefrist ab.
# Ohne Terminal (Cron, Pipe) wird nichts kompiliert.
#
# Aufruf aus topgrade: MacPorts-Schritt per disable abschalten, dieses Skript unter [commands] eintragen.
# Trockenlauf: PORT_UPDATE_DRY=1 (kein sudo, nur Anzeige).

set -u

PORT=${PORT_BIN:-/opt/local/bin/port}
DB=/opt/local/var/macports/registry/registry.db
PORTS_TREE=/opt/local/var/macports/sources/rsync.macports.org/macports/release/tarballs/ports
BASE=${PORT_ARCHIVE_BASE:-https://packages.macports.org}
PLATFORM="darwin_$(uname -r | cut -d. -f1).$(uname -m)"
DRY=${PORT_UPDATE_DRY:-0}
WAIT_DAYS=${PORT_WAIT_DAYS:-7}

run() { if [ "$DRY" = 1 ]; then echo "[Trockenlauf] $*"; else "$@"; fi; }

if [ "$DRY" != 1 ]; then sudo -v || exit 1; fi
run sudo "$PORT" selfupdate

# Zeilenformat von "port -q outdated": name  installiert < neu   (Version_Revision)
OUTDATED=()
while IFS= read -r line; do
  [ -n "$line" ] && OUTDATED+=("$line")
done < <("$PORT" -q outdated 2>/dev/null | awk 'NF>=4 {print $1 "|" $4}')
if [ "${#OUTDATED[@]}" -eq 0 ]; then
  echo "Keine veralteten Ports."
  run sudo "$PORT" -N reclaim
  exit 0
fi

archive_url() { # name version_revision
  local name=$1 vr=$2 variants arch plat
  variants=$(sqlite3 "$DB" "select variants from ports where name='$name' and state='installed' limit 1")
  arch=$(sqlite3 "$DB" "select archs from ports where name='$name' and state='installed' limit 1")
  plat=$PLATFORM
  [ "$arch" = noarch ] && plat=darwin_any.noarch
  echo "$BASE/$name/$name-$vr$variants.$plat.tbz2"
}

portfile_path() { # name; Subports (py314-x, p5.34-x) liegen unter py-x bzw. p5-x
  local base f
  base=$(echo "$1" | sed -E 's/^py[0-9]+-/py-/; s/^p5\.[0-9]+-/p5-/')
  for n in "$1" "$base"; do
    f=$(find "$PORTS_TREE" -path "*/$n/Portfile" -print -quit 2>/dev/null)
    [ -n "$f" ] && { echo "$f"; return 0; }
  done
}

portfile_date() { # name
  local f
  f=$(portfile_path "$1")
  [ -n "$f" ] && stat -f '%Sm' -t '%d.%m.%Y' "$f" || echo "unbekannt"
}

portfile_age_days() { # name; leer, wenn das Alter nicht ermittelbar ist
  local f mtime
  f=$(portfile_path "$1")
  [ -n "$f" ] || return 0
  mtime=$(stat -f '%m' "$f" 2>/dev/null) || return 0
  echo $(( ($(date +%s) - mtime) / 86400 ))
}

READY=()
WAIT=()
COMPILE=()
SKIP_ALL=0

for entry in "${OUTDATED[@]}"; do
  name=${entry%%|*}
  vr=${entry#*|}
  url=$(archive_url "$name" "$vr")
  code=$(curl -sI -m 20 -o /dev/null -w '%{http_code}' "$url")
  if [ "$code" = 200 ]; then
    READY+=("$name")
    continue
  fi
  echo
  echo "$name $vr: kein Binärarchiv (HTTP $code). Portfile zuletzt geändert am $(portfile_date "$name")."
  age=$(portfile_age_days "$name")
  if [ -n "$age" ] && [ "$age" -lt "$WAIT_DAYS" ]; then
    echo "  -> wartet (Portfile $age Tage alt, Frist $WAIT_DAYS Tage)"
    WAIT+=("$name")
    continue
  fi
  if [ "$SKIP_ALL" = 1 ] || [ ! -t 0 ]; then
    echo "  -> übersprungen"
    WAIT+=("$name")
    continue
  fi
  printf '  [k]ompilieren, [w]arten, [a]lle übrigen warten? [w] '
  read -r ans
  case "$ans" in
    k|K) COMPILE+=("$name") ;;
    a|A) SKIP_ALL=1; WAIT+=("$name") ;;
    *)   WAIT+=("$name") ;;
  esac
done

echo
echo "Archiv vorhanden : ${READY[*]:-keine}"
echo "Kompilieren      : ${COMPILE[*]:-keine}"
echo "Wartet           : ${WAIT[*]:-keine}"

if [ "${#READY[@]}" -gt 0 ]; then
  run sudo "$PORT" -b -u upgrade "${READY[@]}" || echo "Hinweis: Upgrade mit Archiv teilweise fehlgeschlagen."
fi
for name in ${COMPILE[@]+"${COMPILE[@]}"}; do
  run sudo "$PORT" -s -u upgrade "$name"
done

run sudo "$PORT" -N reclaim
