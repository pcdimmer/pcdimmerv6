# Projekte aus PC_DIMMER 4 übernehmen

**Öffnen** (oder die Datei auf das Fenster ziehen) nimmt auch alte Projekte an:
`.pcdproj` und die automatischen Sicherungen `.pcdbkup`. Die alte Datei wird nur gelesen. Das
Ergebnis ist ein neues, noch nicht gespeichertes Projekt.

Unterstützt sind Projekte aus PC_DIMMER 4.9 (Dateiversion 482 bis 491). Ältere Projekte einmal mit
PC_DIMMER 4.9 öffnen und speichern.

Nach dem Öffnen nennt ein Hinweis alles, was nicht übernommen wurde. Das DMX-Interface wird einmal
neu eingerichtet, denn es stand nie in der Projektdatei.

## Was wird woraus?

| PC_DIMMER 4 | Version 6 |
|---|---|
| Geräte mit Adresse, Position, Spiegelung, Dimmkurve | Geräte; passt ein Gerät der Bibliothek genau, wird dieses verwendet, sonst entsteht "… (importiert)" |
| Matrixgerät aus vielen Einzelgeräten | ein Gerät mit mehreren Zellen |
| Gerätegruppen, gemerkte Auswahlen | Gruppen |
| Geräteszenen, einfache Szenen, Preset-Szenen | Szenen |
| Automatikszenen | Szenen, aber nur wenn sie benutzt werden |
| Kanal ohne Gerät in einer einfachen Szene | neuer Dimmer mit dem Kanalnamen |
| Bewegungsszenen | Bewegungen mit eigener Figur |
| Effekte (Effektsequenzer) | Sequenzen |
| Kombinationsszenen | nur Szenen darin: eine gemeinsame Szene; sonst eine Cueliste mit einem Cue |
| Cuelisten | Cuelisten |
| Scannerkalibrierung | Bewegungsbereiche, nur wirklich eingestellte Speicherplätze |
| Audioszenen | Audioszenen; innerhalb von Zeitleisten entfallen sie |
| Audioeffektplayer, Timecodeplayer | Zeitleisten |
| Kontrollpanel, Submaster | Panelseiten; mehr als 12 × 10 Tasten verteilen sich auf mehrere Seiten |
| Knotensteuerung | Lichtpunkte |
| MIDI-Zuordnungen für Szenen, Submaster, Gesamthelligkeit, Takt, Alles-Stopp | MIDI-Zuordnungen |

Nicht übernommen werden Skripte, Mediacenter- und Pluginszenen, Partymodul, Data-In, Joystick,
Tastenkürzel, Softpatch, X-Touch- und Stream-Deck-Belegung, Befehle innerhalb von Szenen und die
Start- und Stoppszenen von Effekten.

## Was anders wirkt

- Früher blieb jeder Kanalwert stehen, bis ihn etwas überschrieb. In Version 6 läuft eine Szene, bis
  sie beendet oder ganz verdeckt wird. Sequenzschritte und Blöcke auf der Zeitleiste sind beim Import
  so ergänzt, dass dasselbe Bild entsteht.
- Die Wartezeit eines Effektschritts enthielt früher die Überblendung. Beides zusammen dauert so lang
  wie vorher, auch die Tempo-Einstellung ist eingerechnet.
- Zufällige Werte und Zeiten werden zu festen Werten; endlose Effekte bekommen dafür mehrere
  Durchgänge mit verschiedenen Werten.
- Musik, die im alten Projekt steckte, liegt danach im Ordner "… - Musik" neben der alten Datei.

## Technik

`PCD.Legacy` liest die Datei in einfache Records, `PCD.Import` macht daraus ein `TProject`. Beide
kennen keine Fenster. `tests\LegacyWriter.pas` erzeugt eine kleine Datei im alten Format.
