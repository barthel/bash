# scripts

Hilfsskripte, die topgrade auf dem Mac aufruft. Sie liegen hier im Repository und werden per Symlink nach `~/.local/bin/` eingehängt. Die Einträge stehen in `~/.config/topgrade.toml`.

| Skript | topgrade-Abschnitt | Zweck |
|---|---|---|
| `podman-registry-check.sh` | `[pre_commands]` | Prüft das in Podman gespeicherte Token für `registry.iteragit.iteratec.de`. Bei Ablauf gibt es den Login-Einzeiler als Hinweis aus. Endet immer mit Exit 0. |
| `mai-token-check.sh` | `[pre_commands]` | Prüft das GitLab-Token (1Password) per `personal_access_tokens/self`, warnt 14 Tage vor Ablauf und bei 401 oder Widerruf. Endet immer mit Exit 0. |
| `mai-update.sh` | `[commands]` | Startet `mai update --yes` mit `GITLAB_TOKEN` aus 1Password. |
| `port-update.sh` | `[commands]` | MacPorts-Upgrade mit Rückfrage, wenn für ein Update kein Binärarchiv existiert. |
| `podman-update.sh` | `[commands]` | Podman per GitHub-Release-Paket (5.x, Intel-Mac) und passende Machine-VM. |
| `rtk-update.sh` | `[commands]` | rtk per GitHub-Release-Binary statt Brew. |
| `npm-update.sh` | `[commands]` | Aktualisiert globale npm-Pakete, außer den gepinnten (Standard: `@anthropic-ai/claude-code`). |

Die Kopfkommentare der Skripte beschreiben Ablauf, Umgebungsvariablen und Pins im Detail.

## Installation

Einmal pro Rechner die Skripte nach `~/.local/bin/` verlinken (das Verzeichnis muss im `PATH` liegen):

```sh
D=~/sources/github.com/barthel/bash/scripts
mkdir -p ~/.local/bin
for s in podman-registry-check mai-token-check mai-update port-update podman-update rtk-update npm-update; do
    ln -sf "$D/$s.sh" ~/.local/bin/$s.sh
done
```

Voraussetzungen: `curl`, `base64` und `sed` (macOS-Standard), für `mai-update.sh` und den Login-Hinweis die 1Password-CLI `op` mit freigeschalteter Desktop-App-Integration.

## topgrade einbinden

In `~/.config/topgrade.toml`:

```toml
[misc]
# MacPorts ersetzt port-update.sh, daher den eingebauten Schritt abschalten
disable = ["macports"]

# läuft vor allen anderen Schritten
[pre_commands]
"Podman-Registry (Token-Prüfung)" = "~/.local/bin/podman-registry-check.sh"
"mai (Token-Prüfung)" = "~/.local/bin/mai-token-check.sh"

[commands]
"MacPorts (Archiv-Prüfung)" = "~/.local/bin/port-update.sh"
"rtk (GitHub Release)"      = "~/.local/bin/rtk-update.sh"
"podman (GitHub Release 5.x)" = "~/.local/bin/podman-update.sh"
# überschreibt den Eintrag "mai" aus topgrade.d/mai.toml (siehe unten)
"mai" = "~/.local/bin/mai-update.sh"
"Node Package Manager" = "~/.local/bin/npm-update.sh"
```

Wer schon eine `disable`-Liste hat, ergänzt `macports` dort, statt die Zeile zu ersetzen.

Prüfen, ohne etwas auszuführen:

```sh
topgrade --dry-run --only custom_commands
```

## Hinweise je Skript

### podman-registry-check.sh

- Läuft als `pre_command`, also vor dem Container-Schritt von topgrade. Schlägt dort der Pull mit "unable to retrieve auth token" fehl, steht der passende Hinweis schon weiter oben in der Ausgabe.
- Das Skript meldet nicht selbst an und greift nicht auf 1Password zu. Es liest nur `~/.config/containers/auth.json` (oder `REGISTRY_AUTH_FILE`) und fragt den Token-Endpoint der Registry ab. Bei HTTP 401, fehlendem Eintrag oder fehlender Datei gibt es den Einzeiler:

  ```sh
  op read "op://Employee/iteragit/CLI access token" | podman login registry.iteragit.iteratec.de --username ubarthel --password-stdin
  ```

- Bei Netzproblemen oder einer Registry ohne Bearer-Auth meldet das Skript nur "übersprungen".
- Andere Registry prüfen: `REGISTRY_HOST`, `REGISTRY_USER` und `REGISTRY_OP_REF` setzen, zum Beispiel als zweiter Eintrag in `[pre_commands]` mit `"REGISTRY_HOST=registry.example.org ~/.local/bin/podman-registry-check.sh"`.

### mai-token-check.sh

- Läuft als `pre_command` und liest das Token wie `mai-update.sh` per `op read` (oder aus `GITLAB_TOKEN`). Der Header geht über stdin an curl, das Token erscheint nie in der Prozessliste.
- Ausgabe: gültig mit Ablaufdatum, Vorwarnung unter `WARN_DAYS` (Standard 14), Hinweis bei HTTP 401, Widerruf oder inaktivem Token. Bei gesperrtem 1Password oder Netzproblemen nur "übersprungen".
- Es ist dasselbe Token wie für `podman login`; erneuert wird es in GitLab und im 1Password-Eintrag.
- `MAI_GITLAB_HOST`, `MAI_OP_REF` und `WARN_DAYS` überschreiben die Vorgaben.

### mai-update.sh

- `mai update` liest das Token für die private GitLab-Quelle nur aus der Umgebung (`GITLAB_TOKEN`), nicht aus der Keychain. Ohne Token endet es mit HTTP 401.
- Der Wrapper holt das Token per `op read`, exportiert es nur für den Aufruf und gibt es nirgends aus. Ein bereits gesetztes `GITLAB_TOKEN` bleibt unverändert. Ist 1Password gesperrt, kommt eine Warnung, und `mai update` meldet den 401 selbst.
- Warum der Eintrag in `topgrade.toml` steht und nicht in `~/.config/topgrade.d/mai.toml`: Den Inhalt von `topgrade.d/mai.toml` schreibt der mai-Installer bei jedem Update neu. Ein Eintrag mit demselben Namen `"mai"` in `topgrade.toml` überschreibt ihn dauerhaft; der Dry-Run zeigt `mai-update.sh` als Aufruf.
- Weitere Argumente gehen an `mai update` durch. `MAI_OP_REF` und `MAI_BIN` überschreiben die 1Password-Referenz und das Binary.

### port-update.sh

- Braucht `sudo` (fragt einmal am Anfang). Ohne Terminal kompiliert es nichts.
- Wartefrist: Fehlt für ein Update das Binärarchiv und ist die Portfile-Änderung jünger als 7 Tage, wartet der Port ohne Rückfrage. Erst danach kommt die Abfrage `[k]ompilieren, [w]arten, [a]lle übrigen warten`. Ist das Alter nicht ermittelbar (Portfile im Ports-Baum nicht gefunden), wird sofort gefragt.
- Frist ändern mit `PORT_WAIT_DAYS`, zum Beispiel `"PORT_WAIT_DAYS=14 ~/.local/bin/port-update.sh"` in topgrade. `PORT_WAIT_DAYS=0` schaltet die Frist ab.
- Trockenlauf ohne sudo: `PORT_UPDATE_DRY=1 ~/.local/bin/port-update.sh`.
- Den eingebauten topgrade-Schritt `macports` unter `disable` abschalten, sonst läuft MacPorts doppelt.

### podman-update.sh und rtk-update.sh

- Hintergrund: Podman 6.x unterstützt keine Intel-Macs, und Homebrew baut für Intel keine Bottles mehr. Die Skripte ziehen deshalb Release-Pakete von GitHub.
- Versions-Pin über `PODMAN_PIN` beziehungsweise `RTK_PIN`; Beispiele stehen in den Kopfkommentaren.
