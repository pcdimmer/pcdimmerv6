# Schnittstellen: KI, eigene Programme und OSC

Andere Programme können die Bühne lesen, Licht steuern und Szenen oder Effekte anlegen. Alles ist nach
der Installation ausgeschaltet. Eingeschaltet wird es im Fenster „Fernbedienung“ (Handy-Symbol) auf den
Seiten „KI“ und „OSC“.

## Vorbereitung: die Bühne beschreiben

Eine KI sieht die Bühne nicht. Je mehr hier stimmt, desto besser das Ergebnis:

1. „Einrichten“, kein Gerät ausgewählt: rechts Breite, Tiefe und Höhe der Bühne eintragen. Die Geräte behalten
   ihren Abstand zur Bühnenmitte.
2. Geräte in der Bühnenansicht an ihren Platz ziehen oder rechts die Lage eintippen: links/rechts und
   hinten/vorne in Metern ab der Bühnenmitte (links und hinten negativ, vom Publikum aus gesehen).
3. Höhe eintragen, auch für mehrere Geräte zugleich. Bewegtscheinwerfer ab 1 m gelten als hängend,
   darunter als stehend.
4. Aufgabe wählen: Vorderlicht, Deckenlicht, Gegenlicht, Seitenlicht oder Effektlicht.
5. Für jeden Bewegtscheinwerfer die Bühnenkalibrierung einstellen (`docs\Kalibrierung.md`). Ohne sie kann
   eine KI ihn weder richten noch bewegen; eigene Bereiche benutzt sie dafür nicht.
6. Wer es genauer mag: „Strahl und Winkel …“ gibt an, wohin fest montierte Scheinwerfer strahlen. Sonst
   nimmt PC_DIMMER die übliche Richtung der Aufgabe an, zum Beispiel Gegenlicht schräg zum Publikum.

## Claude Desktop

1. Seite „KI“ → „In Claude Desktop einrichten“. Das schaltet den Zugang ein und öffnet die Erweiterung
   `PC_DIMMER.mcpb` aus dem Programmordner.
2. In Claude Desktop „Installieren“ wählen. Geht die Datei nicht von selbst auf: in Claude Desktop unter
   Einstellungen > Erweiterungen hineinziehen.
3. PC_DIMMER muss laufen. Dann zum Beispiel schreiben: „Lege für unsere Band drei Stimmungen an: ruhiger
   Anfang in Blau, kräftiger Refrain mit kreisenden Moving Heads, warmes Licht für die Ansagen.“

Claude Desktop fragt vor einem Befehl nach Erlaubnis; das lässt sich dort je Befehl auf „immer“ stellen.

## Andere KI-Programme

„MCP-Eintrag kopieren“ legt diesen Eintrag in die Zwischenablage. Er gehört in die Konfiguration des
Programms, zum Beispiel in den Abschnitt `mcpServers` von `settings.json` der Gemini CLI oder in `mcp.json`
von LM Studio:

    { "mcpServers": { "pc-dimmer": { "command": "C:\\…\\PCDimmerMcp.exe", "args": [] } } }

`PCDimmerMcp.exe` liest Port und Schlüssel selbst aus `settings.ini`. Programme, die nur Server im
Internet erreichen, können PC_DIMMER nicht steuern. PC_DIMMER dafür ins Internet zu stellen ist nicht
vorgesehen.

## Was geschützt ist

- Zugang nur mit Schlüssel und nur von diesem PC, das Heimnetz ist ein eigener Haken. Aufrufe aus
  Webseiten werden abgewiesen. Die Verbindung im Heimnetz ist nicht verschlüsselt.
- Geändert und gelöscht werden nur Elemente der Kategorie „KI“, also was über die Schnittstelle entstanden
  ist. Wer so ein Element selbst behalten will, gibt ihm eine andere Kategorie.
- Jede Änderung ist ein Schritt für „Rückgängig“ und heißt dort „KI: …“. Der Befehl `undo` nimmt nur solche
  Schritte zurück.
- Strobe, Nebel und Blinken schneller als 300 ms brauchen eine eigene Freigabe. Reset ist immer gesperrt.
- Ist ein Programm verbunden, steht unten „KI verbunden · Trennen“. Ein Klick schaltet den Zugang aus.
- Solange ein Fenster wie der Geräteassistent offen ist, wird nichts angelegt.

## Befehle

Drei Stufen, wählbar unter „Was erlaubt ist“:

| Stufe | Befehle |
|---|---|
| ansehen | `get_stage` `get_look` `list_items` `get_item` |
| bedienen | `set_light` `clear_light` `run` |
| anlegen | `create_scene` `create_effect` `create_sequence` `create_cuelist` `delete_item` `undo` |

`get_stage` beschreibt Bühne, Geräte und was jeder Gerätetyp kann, `get_look` was gerade leuchtet.
Farben sind `#RRGGBB`, Helligkeiten Prozent, Zeiten Millisekunden, Orte Meter ab der Bühnenmitte.

### Pixel, Richtungen und Rückmeldung

- **Ganzes Gerät oder Pixel:** `lights` gilt für das ganze Gerät. Mit `pixels` (ab 1 gezählt) gilt es für einzelne
  Pixel, mit `colors` entsteht ein Farbverlauf über alle Pixel der genannten Geräte zusammen.
- **Lauflicht:** `create_effect` mit `chase` läuft über alle Pixel aller Geräte, von selbst von links nach rechts.
  `per_pixel`, `order`, `width` und `backwards` ändern das. Das Ziel `pixels` steht für alle Geräte mit Pixeln.
- **Richten:** `aim` nennt einen Punkt im Raum: `x` und `y` ab der Bühnenmitte, `z` über dem Boden. Ohne `z` gilt bei
  hängenden Geräten der Boden, bei stehenden die Decke. Wände und Publikum gehen auch.
- **Rückmeldung:** `aimed` nennt je Gerät, wo der Strahl auftrifft und auf welcher Fläche (Boden, Decke, Wand,
  Publikum). Erreicht ein Gerät den Punkt nicht, strahlt es so nah heran wie möglich und `notes` sagt es.
  `get_look` nennt dasselbe unter `points_at` für das laufende Licht.
- **Von unten nach oben** kann heißen: stehende Geräte strahlen hinauf (Ziel `heads_standing`), oder der
  Lichtfleck wandert eine Wand hinauf (Sequenz mit wachsendem `z`). Beides steht in der Anleitung für die KI.

    {"name":"Lauflicht","effect":"chase","targets":["pixels"],"color1":"#FF8000","cycle_ms":3000}

### HTTP

Mit Schlüssel („Schlüssel kopieren“) in der Kopfzeile. `GET /api/v1` liefert alle Befehle mit ihren Angaben.
In PowerShell:

    $k = @{ Authorization = 'Bearer SCHLÜSSEL' }
    Invoke-RestMethod http://127.0.0.1:8090/api/v1/get_stage -Headers $k
    $b = '{"name":"Abendrot","lights":[{"targets":["back"],"color":"#FF5020","brightness":80}],"fade_ms":3000}'
    Invoke-RestMethod http://127.0.0.1:8090/api/v1/create_scene -Method Post -Headers $k -Body ([Text.Encoding]::UTF8.GetBytes($b))

Lesen geht mit GET, alles andere mit POST. Fehler kommen als `{"error":"…"}` in ganzen Sätzen: 400 falsche
Angabe, 401 Schlüssel, 403 fremde Webseite, 404 unbekannter Befehl.

### MCP

Unter `/mcp` (Streamable HTTP, derselbe Schlüssel) und über `PCDimmerMcp.exe` (stdio). Beide verstehen die
Fassung 2026-07-28 und den früheren Beginn mit `initialize`: Claude Desktop benutzt für Programme wie
`PCDimmerMcp.exe` noch den früheren (Stand Dezember 2026).

## OSC

Für TouchOSC, QLab, Ableton Live und ähnliche Programme, UDP, Port 8000. OSC kennt kein Passwort, also nur
im eigenen Netz einschalten. In Namen stehen Kleinbuchstaben, `_` statt Leerzeichen, `ae` statt `ä`. Die Seite
„OSC“ zeigt die zuletzt empfangene Adresse. Rückmeldungen an das andere Programm gibt es nicht.

| Adresse | Wert | Wirkung |
|---|---|---|
| `/pcdimmer/master` | 0..1 | Gesamthelligkeit |
| `/pcdimmer/blackout` | 0 oder 1 | Blackout |
| `/pcdimmer/tempo` | 20..400 | Takt einstellen (nur beim internen Takt) |
| `/pcdimmer/tap` `/stopall` `/clear` | | Takt antippen, alles beenden, direkte Werte löschen |
| `/pcdimmer/item/<name>/start` `/stop` `/toggle` | | Szene oder Ablauf schalten |
| `/pcdimmer/item/<name>/level` | 0..1 | Stärke |
| `/pcdimmer/item/<name>/go` `/back` `/jump` | Nummer bei `jump` | Cueliste |
| `/pcdimmer/fixture/<name>/<eigenschaft>` | 0..1 | Gerät, z. B. `dimmer`, `pan`, `zoom` |
| `/pcdimmer/group/<name>/<eigenschaft>` | 0..1 | Gruppe, `all` = alle Geräte |
| `…/color` | drei Zahlen 0..1 | Farbe für Gerät oder Gruppe |

Eine Taste, die beim Loslassen 0 sendet, löst nur beim Drücken aus. OSC-Befehle sind Bedienung wie am
Kontrollpanel: Die Einschränkungen der Seite „KI“ gelten dort nicht.

## Aufbau

| Datei | Aufgabe |
|---|---|
| `PCD.Tools` | Liste der Befehle mit Beschreibung und erlaubten Angaben (JSON-Schema) |
| `App.Api` | führt die Befehle aus (`TLightApi`), HTTP-Server (`TApiServer`) |
| `PCD.Mcp` | übersetzt MCP-Nachrichten in Befehle |
| `src\mcp\PCDimmerMcp.dpr` | Verbindungsprogramm für Claude Desktop, kennt keine Lichttechnik |
| `App.Osc` | OSC-Empfang |

Neuer Befehl: Eintrag in `PCD.Tools`, Ausführung in `TLightApi.Call`, Test in `Tests.Api`. HTTP und MCP kennen
ihn dann von selbst. Die Angaben werden vor der Ausführung gegen das Schema geprüft.

## Noch nicht im echten Einsatz geprüft

Die Steuerung über Claude Desktop ist vom Nutzer bestätigt, die Befehle für Pixel und Richtungen im Raum aber
noch nicht. Ungeprüft sind außerdem andere KI-Programme, TouchOSC, QLab und Ableton Live.
