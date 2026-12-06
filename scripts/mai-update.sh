#!/bin/sh
# mai-update.sh: startet "mai update --yes" mit dem GitLab-Token aus 1Password.
#
# Hintergrund: mai holt seine Releases aus einer privaten GitLab-Quelle und liest das Token dafür nur aus
# der Umgebung (GITLAB_TOKEN), nicht aus der Keychain. Ohne Token endet "mai update" mit HTTP 401.
# Die Datei ~/.config/topgrade.d/mai.toml schreibt der mai-Installer bei jedem Update neu, daher steht der
# Aufruf dieses Wrappers in ~/.config/topgrade.toml (überschreibt dort den Eintrag "mai").
#
# Ist GITLAB_TOKEN schon gesetzt, bleibt es unverändert. Sonst wird es mit "op read" geholt. Schlägt das
# fehl (1Password gesperrt), läuft mai update trotzdem und meldet den 401 selbst. Das Token wird nie
# ausgegeben und nie als Argument übergeben. Weitere Argumente gehen an "mai update" durch.
#
# 1Password-Referenz und mai-Binary überschreibbar mit MAI_OP_REF und MAI_BIN.

MAI_OP_REF="${MAI_OP_REF:-op://Employee/iteragit/CLI access token}"
MAI_BIN="${MAI_BIN:-$HOME/.local/bin/mai}"

if [ -z "${GITLAB_TOKEN:-}" ]; then
    if GITLAB_TOKEN=$(op read "$MAI_OP_REF" 2>/dev/null) && [ -n "$GITLAB_TOKEN" ]; then
        export GITLAB_TOKEN
    else
        unset GITLAB_TOKEN
        echo "mai-update: Token aus 1Password nicht lesbar ($MAI_OP_REF), 1Password entsperrt?" >&2
    fi
fi

exec "$MAI_BIN" update --yes "$@"
