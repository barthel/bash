#!/bin/sh
# mai-token-check.sh: prüft, ob das GitLab-Token für "mai update" noch gilt.
#
# Gedacht als topgrade-pre_command. Das Skript liest das Token mit "op read" aus 1Password (wie
# mai-update.sh) und fragt damit /api/v4/personal_access_tokens/self ab. HTTP 401, ein widerrufenes
# oder inaktives Token ergibt einen Hinweis; ein Token, das in weniger als WARN_DAYS Tagen abläuft,
# eine Vorwarnung. Das Skript endet immer mit Exit-Code 0, damit topgrade nicht abbricht.
#
# Das Token wird nie ausgegeben und nie als Argument übergeben (curl liest den Header aus stdin).
# Host, 1Password-Referenz und Vorwarnzeit überschreibbar mit MAI_GITLAB_HOST, MAI_OP_REF, WARN_DAYS.

MAI_GITLAB_HOST="${MAI_GITLAB_HOST:-iteragit.iteratec.de}"
MAI_OP_REF="${MAI_OP_REF:-op://Employee/iteragit/CLI access token}"
WARN_DAYS="${WARN_DAYS:-14}"

hint() {
    echo "mai-token: $1"
    echo "  Token in GitLab ($MAI_GITLAB_HOST, Benutzereinstellungen, Zugriffstoken) erneuern und im 1Password-Eintrag"
    echo "  \"$MAI_OP_REF\" ablegen; er gilt auch für podman login."
}

TOKEN="${GITLAB_TOKEN:-}"
if [ -z "$TOKEN" ]; then
    TOKEN=$(op read "$MAI_OP_REF" 2>/dev/null) || TOKEN=""
fi
if [ -z "$TOKEN" ]; then
    echo "mai-token: Token aus 1Password nicht lesbar ($MAI_OP_REF), 1Password entsperrt? Prüfung übersprungen"
    exit 0
fi

resp=$(printf 'header = "PRIVATE-TOKEN: %s"\n' "$TOKEN" \
    | curl -s --max-time 15 -K - -w '\n%{http_code}' \
        "https://$MAI_GITLAB_HOST/api/v4/personal_access_tokens/self")
unset TOKEN
code=$(printf '%s' "$resp" | tail -n 1)
body=$(printf '%s' "$resp" | sed '$d')

case "$code" in
    200) ;;
    401) hint "Token für $MAI_GITLAB_HOST abgelehnt (abgelaufen oder widerrufen)"; exit 0 ;;
    *)   echo "mai-token: Prüfung für $MAI_GITLAB_HOST ergab HTTP $code, übersprungen"; exit 0 ;;
esac

case "$body" in
    *'"revoked":true'*) hint "Token für $MAI_GITLAB_HOST ist widerrufen"; exit 0 ;;
    *'"active":false'*) hint "Token für $MAI_GITLAB_HOST ist nicht mehr aktiv"; exit 0 ;;
esac

expires=$(printf '%s' "$body" | sed -n 's|.*"expires_at":"\([0-9-]*\)".*|\1|p')
if [ -z "$expires" ]; then
    echo "mai-token: Token für $MAI_GITLAB_HOST gültig (ohne Ablaufdatum)"
    exit 0
fi

# BSD date (macOS) zuerst, dann GNU date
exp_s=$(date -j -f '%Y-%m-%d' "$expires" +%s 2>/dev/null || date -d "$expires" +%s 2>/dev/null)
if [ -z "$exp_s" ]; then
    echo "mai-token: Token für $MAI_GITLAB_HOST gültig bis $expires"
    exit 0
fi
left=$(( (exp_s - $(date +%s)) / 86400 ))
if [ "$left" -lt "$WARN_DAYS" ]; then
    hint "Token für $MAI_GITLAB_HOST läuft in $left Tagen ab ($expires)"
else
    echo "mai-token: Token für $MAI_GITLAB_HOST gültig bis $expires ($left Tage)"
fi
exit 0
