#!/bin/sh
# podman-registry-check.sh: prüft, ob das in Podman gespeicherte Token für eine Registry noch gilt.
#
# Gedacht als topgrade-pre_command. Das Skript meldet nicht selbst an, sondern gibt bei einem
# abgelehnten Token nur den passenden Einzeiler aus. Es endet immer mit Exit-Code 0, damit
# topgrade nicht abbricht.
#
# Ablauf:
#   1. Zugangsdaten für die Registry aus auth.json lesen (REGISTRY_AUTH_FILE, sonst
#      ~/.config/containers/auth.json); ohne Eintrag gibt es den Hinweis.
#   2. Token-Endpoint der Registry aus dem WWW-Authenticate-Header von /v2/ ermitteln.
#   3. Mit den gespeicherten Zugangsdaten ein Pull-Token anfordern: HTTP 401 heißt abgelaufen
#      oder widerrufen. Andere Antworten (zum Beispiel keine Verbindung) werden nur gemeldet.
#
# Registry, 1Password-Referenz und Benutzer überschreibbar mit REGISTRY_HOST, REGISTRY_OP_REF,
# REGISTRY_USER. Das Token wird nie auf der Kommandozeile übergeben.

REGISTRY_HOST="${REGISTRY_HOST:-registry.iteragit.iteratec.de}"
REGISTRY_OP_REF="${REGISTRY_OP_REF:-op://Employee/iteragit/CLI access token}"
REGISTRY_USER="${REGISTRY_USER:-ubarthel}"
AUTH_FILE="${REGISTRY_AUTH_FILE:-$HOME/.config/containers/auth.json}"

hint() {
    echo "podman-registry: $1"
    echo "  Neu anmelden mit:"
    echo "  op read \"$REGISTRY_OP_REF\" | podman login $REGISTRY_HOST --username $REGISTRY_USER --password-stdin"
}

[ -f "$AUTH_FILE" ] || { hint "keine Zugangsdaten gespeichert ($AUTH_FILE fehlt)"; exit 0; }

b64=$(tr -d ' \n\t' < "$AUTH_FILE" \
    | sed -n "s|.*\"$REGISTRY_HOST\":{\"auth\":\"\([^\"]*\)\".*|\1|p")
[ -n "$b64" ] || { hint "kein Login für $REGISTRY_HOST gespeichert"; exit 0; }

cred=$(printf '%s' "$b64" | { base64 -d 2>/dev/null || base64 -D 2>/dev/null; })
[ -n "$cred" ] || { echo "podman-registry: gespeicherte Zugangsdaten nicht lesbar" >&2; exit 0; }

challenge=$(curl -sI --max-time 10 "https://$REGISTRY_HOST/v2/" \
    | tr -d '\r' | grep -i '^www-authenticate:' | head -1)
realm=$(printf '%s' "$challenge" | sed -n 's|.*realm="\([^"]*\)".*|\1|p')
service=$(printf '%s' "$challenge" | sed -n 's|.*service="\([^"]*\)".*|\1|p')
if [ -z "$realm" ]; then
    echo "podman-registry: $REGISTRY_HOST nicht erreichbar oder ohne Bearer-Auth, Prüfung übersprungen"
    exit 0
fi

code=$(printf 'user = "%s"\n' "$cred" \
    | curl -s -o /dev/null -w '%{http_code}' --max-time 15 -K - \
        --get --data-urlencode "service=$service" "$realm")

case "$code" in
    200) echo "podman-registry: Token für $REGISTRY_HOST gültig" ;;
    401) hint "Token für $REGISTRY_HOST abgelehnt (abgelaufen oder widerrufen)" ;;
    *)   echo "podman-registry: Prüfung für $REGISTRY_HOST ergab HTTP $code, übersprungen" ;;
esac
exit 0
