# Geräteeditor (Stufe 4)

Der Editor beschreibt nur, **was ein Gerät auf welchem Kanal in welchem Wertebereich tut**.
Bedienfeld, Effekte, Lichtpunkte, Assistent und später Web, MIDI und X-Touch entstehen daraus von
selbst. Er kommt deshalb vor der externen Bedienung an die Reihe.

## Was die vorhandenen Gerätedateien zeigen

Untersucht wurden alle 16 Dateien im Ordner `Devices`.

| Beobachtung | Beispiel | Folge |
|---|---|---|
| Mehrere Funktionen teilen sich einen Kanal | LED PAR 64: Dimmer 0–189, Strobe 190–250, beides auf `dimmer` | Funktionen gehören zu Bereichen, nicht zu ganzen Kanälen |
| Drehung hat drei getrennte Bereiche | Parsifal 500, Gobo 2: links 128–189, Stopp 192, rechts 194–255 | Links, Stopp und Rechts sind eigene Bereiche |
| Das alte Format reicht nicht immer | Parsifal 500, Gobo 1: links und rechts sind beide mit 129–255 eingetragen | Bereiche dürfen sich nicht überlappen, der Editor meldet das |
| Farb- und Goboräder haben Namen, Farbe, Bild und Bereich | `value`/`valueend` | Ein Radplatz ist ebenfalls nur ein Bereich |
| Feinkanäle sind teils nur am Namen erkennbar | „FocusFine" als `special1` | Feinkanal wird ausdrücklich zugeordnet |
| Shutter offen/zu steht auch bei Geräten ohne Shutter | LED PAR 64 | Beim Einlesen nur übernehmen, was der Kanal wirklich kann |
| Matrixgeräte wiederholen Kanäle je Feld | Pixelbar 18 Felder | Kanäle einmal beschreiben, Anzahl und Reihenfolge angeben |

**Dimmergrenze:** Liegen Dimmer und Strobe auf einem Kanal, bleibt der Dimmer in seinem Regelbereich.
Projekte, die vor dem Bereichsmodell gespeichert wurden, bekommen die Angaben beim Öffnen aus der
Gerätebibliothek, sofern dort dasselbe Gerät mit denselben Kanälen steht.

## Datenmodell

Ein Kanal ist eine Liste von Bereichen, Lücken sind erlaubt und werden angezeigt. Jeder Bereich hat:

- **von – bis** (Rohwerte 0–255)
- **Funktion**, zum Beispiel Dimmer, Shutter offen, Shutter zu, Strobe, Zufallsstrobe, Farbe
  (Radplatz), Farbwechsel, Gobo (Radplatz), Gobo-Shake, Drehung links, Stopp, Drehung rechts, Prisma,
  Zoom, Fokus, Frost, Iris, Programm, Reset, ohne Funktion
- **umgekehrt**, wenn es am Anfang des Bereichs schnell bzw. hell ist
- bei Radplätzen Name, Farbe oder Gobobild

Dazu je Kanal Name, Grundstellung, Feinkanal und „springt statt zu überblenden". Räder werden
durchnummeriert (Farbrad 1 und 2, Gobo 1 und 2), jedes mit eigener Drehung.

Bei Dimmer und Farben steht der gespeicherte Wert immer für 0 bis 100 % des Regelbereichs. Weitere
Funktionen desselben Kanals bekommen einen eigenen Wert (`dimmer.extra`, 0 = nicht benutzt). Bei allen
anderen Kanälen speichern Szenen den Kanalwert.

Bedient werden Funktionen über `TPCDEngine.SetAttribute`, zum Beispiel `strobe` (geräteübergreifend),
`gobo2rot:turn`, `gobo1:select`, `gobo1:tempo`. MIDI, X-Touch und Web sollen diese Namen benutzen.
Der Kern spricht dadurch Funktionen an
(„Strobe 50 %", „Gobo 2 dreht links 30 %", „Dimmer 80 %"), die Umrechnung in den Rohwert steht an
einer Stelle. Vorhandene `.pcddevc`-Dateien und Projekte werden beim Laden umgesetzt. Gespeichert wird
als lesbares JSON in `%APPDATA%\PC_DIMMER6\Devices` (`.pcd6dev`) und als Kopie im Projekt.

## Oberfläche

Aufruf im Geräteassistenten („Neues Gerät", „Kopieren und ändern") und bei einem Gerät im Projekt
(„Gerätetyp bearbeiten").

1. **Kopf:** Hersteller, Name, Bild, Felder waagerecht × senkrecht mit Reihenfolge.
2. **Kanalliste links:** Reihenfolge wie im Handbuch, mit Pfeiltasten änderbar. Neue Kanäle über
   Schnelltasten (Dimmer, Rot, Grün, Blau, Weiß, Pan, Pan fein, …) und Vorlagen („RGBW-PAR",
   „Moving Head").
3. **Bereiche rechts:** Der gewählte Kanal als farbiger Balken von 0 bis 255. Grenzen lassen sich
   ziehen oder als Zahl eingeben, darunter steht die Tabelle zum Abtippen aus dem Handbuch. Lücken und
   Überlappungen sind sofort markiert.
4. **Am echten Gerät testen:** Startadresse wählen, dann gibt der Editor den angeklickten Wert direkt
   aus. „Anfang hier" und „Ende hier" übernehmen den aktuellen Wert als Grenze. So lässt sich ein
   Gerät auch ohne Handbuch erfassen.
5. **Vorschau:** Das Bedienfeld, wie es später unter „Programmieren" erscheint.

## Noch offen

- Bei alten Gerätedateien steht nicht dabei, an welchem Ende eine Drehung schnell ist. Angenommen wird
  „zum Stopp hin langsamer"; im Editor lässt sich das umkehren.
- Ein Farb- oder Gobowunsch für mehrere verschiedene Gerätetypen gleichzeitig überträgt bei Gobos den
  Kanalwert, nicht das ähnlichste Gobo.

Später möglich: Einlesen von GDTF-Dateien der Hersteller. Das Bereichsmodell
ist dafür ähnlich genug aufgebaut.
