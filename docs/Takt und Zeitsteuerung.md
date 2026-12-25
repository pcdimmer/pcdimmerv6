# Takt und Zeitsteuerung

## Woher der Takt kommt

Im Bereich „Abläufe“ unten links steht die Quelle des Takts. Ihm folgen Sequenzen „im Takt“ und Effekte
im Takt. Die Auswahl gehört zum Projekt.

| Quelle | Wirkung |
|---|---|
| Interner Takt | läuft gleichmäßig; Tempo eingeben oder „Tippen“ drücken |
| Soundkarte | jeder erkannte Bassschlag schaltet weiter |
| Von Hand | jeder Druck auf „Nächster Schlag“ schaltet weiter |

Bei „Soundkarte“ und „Von Hand“ wartet das Licht, solange kein Schlag kommt. Langsame Effekte laufen zwischen
den Schlägen im zuletzt gemessenen Tempo weiter.

Die Taste **T** entspricht dem Tippen (nicht in Textfeldern). Bei „Von Hand“ steht in „Show“ und auf der Webseite
fürs Handy eine große Taste „Takt“. Auch die Aktion „Takt“ auf Kontrollpanel, Stream Deck, X-Touch und MIDI zählt.

Zeitleisten mit eigener Musik haben ihren eigenen Takt und bleiben davon unberührt.

### Soundkarte einstellen

„Einstellen …“ öffnet ein Fenster mit den Tönen, die gerade ankommen.

- **Eingang**: Mikrofon, Line-In oder „Mithören“. Mithören wertet aus, was dieser PC selbst abspielt, ohne Kabel.
  Der Eingang gilt für diesen PC, nicht für das Projekt.
- **Bereich**: Nur Töne zwischen den beiden Grenzen zählen. 40 bis 120 Hz passt für die Bassdrum.
- **Empfindlichkeit**: höher bei leiser Bassdrum, niedriger bei zu vielen Schlägen.

Der Ton wird nur ausgewertet, nicht gespeichert.

## Zeitsteuerung

„Neu“, „Zeitsteuerung (Datum und Uhrzeit) …“, dann auswählen, was laufen soll. Sie startet und beendet Szenen und
alle anderen Abläufe: einmal an einem Tag, jeden Tag oder an bestimmten Wochentagen.

- „Starten“ und „Beenden“ lassen sich einzeln abschalten.
- Liegt das Ende bei Wiederholungen vor dem Start, gilt es für den nächsten Tag (22:00 bis 02:00).
- PC_DIMMER muss laufen und das Projekt geöffnet haben. Solange etwas ansteht, geht der PC nicht von selbst in den
  Ruhezustand.
- Wird das Projekt mitten in der eingestellten Zeit geöffnet, startet das Licht sofort (nur mit Start und Ende).
- Von Hand Beendetes bleibt bis zum nächsten Start aus.
- Ob die Zeitsteuerung eingeschaltet ist, steht in der Projektdatei. „Beenden“ in der Kopfzeile lässt sie eingeschaltet.
- Eine Kopie ist zunächst ausgeschaltet.

## Technik

| Datei | Aufgabe |
|---|---|
| `PCD.Beat` | Tonaufnahme, Bandpass, Erkennen der Schläge, Spektrum für die Anzeige |
| `PCD.Wasapi` | Schnittstellen von Windows für Soundkarten |
| `PCD.Kernel` | `SetStepped`, `BeatHit`: Takt von außen |
| `PCD.Items` | `TBeatSettings`, `TSchedule` mit den Schaltzeiten |
| `PCD.Engine` | `BeatChanged`, `UpdateSchedules` |
| `App.Beat` | Fenster „Takt von der Soundkarte“ |

Die Schläge erkennt ein Bandpass mit Hüllkurve statt einer FFT: Er reagiert nach wenigen Millisekunden, eine FFT
bräuchte für tiefe Töne rund 50 ms. Die FFT zeichnet nur das Spektrum.
