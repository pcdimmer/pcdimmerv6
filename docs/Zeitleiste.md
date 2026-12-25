# Zeitleiste (Stufe 6)

Ersetzt den Audioeffektplayer und den Timecodeplayer. Zu finden unter „Abläufe“, „Neu“, „Zeitleiste
mit Musik“. Sie liegt unter der Bühne und lässt sich an der Trennlinie höher ziehen.

## In fünf Schritten

1. „Musik“ anklicken oder eine Musikdatei aus dem Explorer auf die Zeitleiste ziehen.
2. Rechts neben den Spuren stehen alle Szenen und Abläufe. Auf eine Lichtspur ziehen, oder
   doppelklicken: Dann landet der Block am Abspielstrich auf der markierten Spur. Das Suchfeld darunter
   findet Name, Kategorie und Art (z. B. „sequenz“); Esc leert es.
3. Die runden Anfasser oben an einem Block nach innen ziehen: Das ist die Ein- und Ausblenddauer.
   Die Schräge im Block zeigt, wie hell er an jeder Stelle ist.
4. „Takt erkennen“ (rechts oben) misst das Tempo. Danach rasten Blöcke auf Schlägen und Takten ein,
   und Sequenzen „im Takt“ folgen der Musik.
5. Leertaste spielt ab.

## Maus und Tasten

| Aktion | Wirkung |
|---|---|
| Block ziehen | verschieben, auch auf andere Spuren; Alt schaltet das Einrasten vorübergehend aus |
| Rand ziehen | Anfang oder Ende ändern |
| Runder Anfasser oben | Ein- oder Ausblenddauer |
| Klick auf das Zeitlineal | dorthin springen, ziehen spult |
| Schmaler Streifen über dem Lineal | Bereich für die Wiederholung aufziehen |
| Mausrad | Zoom; mit Umschalt waagerecht, mit Strg senkrecht |
| Rechte Maustaste | Menü; gedrückt ziehen verschiebt die Ansicht |
| Strg+Klick, Rahmen ziehen | mehrere Blöcke markieren |
| Spurname ziehen, Unterkante ziehen | Reihenfolge, Höhe |
| S, M, Entf, Pos1 | teilen, Marke setzen, löschen, zum Anfang |
| Strg+C, X, V, D | kopieren, ausschneiden, einfügen, verdoppeln |

Während des Ziehens passiert am Projekt noch nichts; jede Bewegung ist ein Schritt für Strg+Z.
Änderungen wirken sofort, auch während die Zeitleiste läuft.

## Regeln der Mischung

- Beliebig viele Spuren. Die oberste Lichtspur hat Vorrang. Bewegungen werden immer addiert.
- Liegt ein neuer Block teilweise auf einem anderen, entsteht eine Überblendung. Ganz verdeckte
  Blöcke entfallen.
- Folgt ein Block lückenlos auf einen anderen, blendet das Licht direkt über. Geräte, die in beiden
  leuchten, bleiben hell, auch wenn der erste Block eine Ausblenddauer hat.
- Pause hält das Licht. „Beenden“ blendet Licht und Musik aus.
- Läuft daneben eine Szene von Hand, liegt sie über der Zeitleiste. Diese läuft weiter.

## Aufnahme

Roter Punkt drücken und Szenen oder Abläufe starten (Fernbedienung, MIDI, linke Liste, Bereich
„Show“). Daraus werden Blöcke auf der markierten Spur; was gleichzeitig läuft, bekommt eine Spur
darüber. Vorhandene Blöcke werden überschrieben. Die ganze Aufnahme ist ein Schritt für Strg+Z.

## Musik

MP3, M4A, AAC, WMA, WAV und FLAC, gelesen mit den Bordmitteln von Windows. Die Musik steckt nicht im
Projekt, gespeichert wird nur der Ort der Datei. Fehlt sie dort, sucht das Programm im Ordner des
Projekts. Am sichersten liegt sie also neben der Projektdatei oder in einem Unterordner. Fehlende
Dateien sind rot; das Menü der rechten Maustaste ordnet eine andere zu.

Ausgabegerät und „Licht früher (ms)“ stehen rechts unten in den Eigenschaften und gelten für den
Rechner, nicht für das Projekt. „Licht früher“ gleicht träge Scheinwerfer oder Verzögerungen der
Tonanlage aus.

## MIDI-Timecode

1. Unter „Fernbedienung“ den MIDI-Eingang einschalten (frei belegen oder Bedienpult).
2. In der Zeitleiste „Folgt MIDI-Timecode“ einschalten und eintragen, welcher Timecode dem Anfang
   entspricht. Viele Geräte beginnen bei 1:00:00.
3. Zeitleiste starten. Sie wartet, bis Timecode ankommt, und folgt ihm auch bei Sprüngen. Steht er,
   bleibt das Licht stehen.

Unterstützt werden 24, 25, 29,97 und 30 Bilder je Sekunde. Eigene Musik läuft mit und passt ihre
Geschwindigkeit um höchstens 0,5 % an. LTC (Timecode als Tonsignal) wird nicht gelesen.

## Technik

| Unit | Aufgabe |
|---|---|
| `PCD.Items` | `TTimeline`, `TTrack`, `TClip`: Daten und alle Bearbeitungsschritte |
| `PCD.Clock` | `TShowClock` (Uhr einer Zeitleiste) und `TTimecode` (MTC-Empfänger) |
| `PCD.Timeline` | mischt die Blöcke im Kernel |
| `PCD.Media` | Musik entpacken (Media Foundation), ausgeben (WASAPI), Takt erkennen |
| `App.Timeline` | Ansicht, Werkzeugleiste, kleine Leiste für die anderen Bereiche |

Was zu sehen ist, hängt nur von der Stelle auf der Zeitleiste ab. Beim Springen rechnet
`TKernelLayer` Sequenzen und Effekte vom Anfang ihres Blocks an nach. Läuft Musik, gibt die
Soundkarte die Zeit vor, das Licht folgt ihr. Fällt sie aus, läuft das Licht ohne Ton weiter.

Musik wird beim ersten Gebrauch ganz entpackt und liegt danach in einer temporären Datei, etwa 11 MB
je Minute, die Windows beim Beenden löscht.
