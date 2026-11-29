#!/usr/bin/env bash
# Bienwald-Marathon 2027 - Startplatzboerse-Waechter (GitHub Actions)
# Prueft die raceresult-Liste der Startplatzboerse und schickt neue Eintraege per ntfy aufs Handy.
set -euo pipefail

PAGE_URL='https://bienwald-marathon.de/startplatzboerse/'
EVENT=416007

if [ -z "${NTFY_TOPIC:-}" ]; then
  echo 'Secret NTFY_TOPIC fehlt'
  exit 1
fi

notify() { # Titel, Text, Klick-Link
  curl -fsS -H "Title: $1" -H 'Priority: urgent' -H 'Tags: runner' -H "Click: $3" \
    --data-binary "$2" "https://ntfy.sh/$NTFY_TOPIC" > /dev/null
}

if [ "${TEST:-false}" = 'true' ]; then
  notify 'Test: Startplatzboerse-Waechter (GitHub)' 'Wenn du das liest, funktioniert die Pruefung in der Cloud.' "$PAGE_URL"
  echo 'Testnachricht gesendet'
  exit 0
fi

# Bei Stoerungen der Seite einfach beim naechsten Lauf erneut versuchen
cfg=$(curl -fsS "https://my.raceresult.com/$EVENT/boerse/config?lang=de&sanitize=false") || { echo 'Abruf config fehlgeschlagen'; exit 0; }
key=$(jq -r '.key' <<<"$cfg")
srv=$(jq -r '.server // "my.raceresult.com"' <<<"$cfg")
list=$(curl -fsS "https://$srv/$EVENT/boerse/list?key=$key&listname=08_Startplatzb%C3%B6rse%7CB_Startplatzb%C3%B6rse_DE&page=boerse&contest=0&r=all&l=0&openedGroups=%7B%7D&term=") || { echo 'Abruf Liste fehlgeschlagen'; exit 0; }

# Zeilen einsammeln: "data" ist ein Array von Zeilen oder nach Wettbewerb gruppiert ({"#1_Marathon": [...]}).
# DataFields: BIB, ID, FIRSTNAME, "> Kaufen", Datum, Kauf-Link
rows=$(jq -c '[.data | paths as $p | getpath($p) as $v
  | select(($v | type) == "array" and ($v | length) > 0 and ((($v[0] | type) == "array" or ($v[0] | type) == "object") | not))
  | {group: ([$p[] | strings] | last // "" | sub("^#[0-9]+_"; "")), row: $v}]' <<<"$list")

seen=$(cat seen.json 2>/dev/null || echo '[]')
new=$(jq -c --argjson seen "$seen" '[.[] | select((.row[1] | tostring) as $id | $seen | any(. == $id) | not)]' <<<"$rows")
echo "Eintraege: $(jq length <<<"$rows"), neu: $(jq length <<<"$new")"

if [ "$(jq length <<<"$new")" -gt 0 ]; then
  text=$(jq -r '.[] | (if .group != "" then .group + ": " else "" end) + "\(.row[2]) (eingestellt \(.row[4]))"' <<<"$new")
  buy=$(jq -r '.[0].row[-1] | tostring' <<<"$new")
  [[ "$buy" == https://* ]] || buy="$PAGE_URL"
  notify "Bienwald 2027: Startplatz in der Boerse! ($(jq length <<<"$new") neu)" "$text" "$buy"
fi

# Nur aktuell gelistete IDs merken, damit ein wieder eingestellter Platz erneut meldet
jq -c '[.[].row[1] | tostring]' <<<"$rows" > seen.json
