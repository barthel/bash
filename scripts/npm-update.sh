#!/bin/sh
# npm-update.sh: aktualisiert globale npm-Pakete, außer den gepinnten.
#
# Hintergrund: `npm update --location=global` hebt alle Pakete auf die neueste
# Version. Der claude-CLI-Pin (OLP braucht 2.1.283) ginge dabei verloren.
# Dieses Skript aktualisiert nur Pakete, die nicht in der Ausschlussliste stehen.
#
# Aufruf aus topgrade: siehe [commands] in ~/.config/topgrade.toml
#
# Ausschlussliste: Umgebungsvariable NPM_UPDATE_EXCLUDE, durch Leerzeichen getrennt
# (Standard: @anthropic-ai/claude-code).
#
# Voraussetzung für die Neuinstallation gepinnter Pakete mit Postinstall-Skript:
#   npm config set allow-scripts=@anthropic-ai/claude-code --location=user

set -e

export PATH="/opt/local/bin:/usr/local/bin:$PATH"
EXCLUDE="${NPM_UPDATE_EXCLUDE:-@anthropic-ai/claude-code}"

pkgs=$(npm ls -g --depth=0 --parseable | tail -n +2 | sed 's|.*/node_modules/||')
for x in $EXCLUDE; do
    pkgs=$(printf '%s\n' "$pkgs" | grep -vx "$x" || true)
done

if [ -z "$pkgs" ]; then
    echo "npm: keine Pakete zu aktualisieren"
    exit 0
fi

echo "npm: aktualisiere $(echo $pkgs) (ausgenommen: $EXCLUDE)"
# shellcheck disable=SC2086
npm update --location=global $pkgs
