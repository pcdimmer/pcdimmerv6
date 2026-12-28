# PC_DIMMER 6: Arbeitsgrundlage für Claude Code

Lichtsteuerung (DMX, Art-Net) für Windows 10/11 64 Bit, Neufassung des GPL-Programms PC_DIMMER.
Delphi 10.4, VCL, ohne Fremdkomponenten. Stand: 28.12.2026, alle geplanten Stufen und Ergänzungen umgesetzt.

Aufbau, Dateiliste, Projektdatei und Grundregeln stehen im README und werden hier nicht wiederholt:

@README.md

## Der Nutzer und seine Ziele

- Zielgruppe: Hobbytechniker, kleine Theater, Privatpersonen. LED-PARs und Moving Heads einfach einrichten, kleine Shows.
- **Leitlinie: mit wenigen Mausklicks zu einem guten Ergebnis.** Nicht jede denkbare Möglichkeit abbilden.
- Echte Projekte und Einstellungen des Nutzers (`%APPDATA%\PC_DIMMER6`, alte `.pcdproj`) nur lesen, nie ändern.
- An den PC kann ein echtes DMX-Interface angeschlossen sein: in Tests nichts daran senden, wenn es nicht darum geht.

## Bauen und testen

Kein Python, Node oder .NET-SDK vorhanden. Es gibt PowerShell 5.1, Git Bash und perl.

| Befehl | Zweck |
|---|---|
| `.\build.ps1 -NoTests` | übersetzen, unter 2 Minuten; `PCDimmer6.exe` darf dabei nicht laufen |
| `bin\PCDTests.exe -exit:Continue -run:Tests.Flow` | eine Testgruppe |
| `bin\UiTest.exe "examples\Kleine Bühne.pcd6" build\ui 11 fr` | ein Teil des Oberflächentests in einer Sprache |
| `.\build.ps1` | alles, etwa 3 Minuten: im Hintergrund starten |
| `.\tests\WebTest.ps1` | Weboberfläche in unsichtbarem Edge, nicht in `build.ps1` enthalten |
| `.\package.ps1` | Setup und ZIP in `dist\`, erst nach fehlerfreiem Build |

- Testgruppen: Files, Kernel, Flow, Output, App, Devices, Remote, Api, Aim, Timeline, Import, Serial, Usb, Lang. `Timeline` misst
  echte Zeiten und muss ohne andere Last laufen, die übrigen gehen gleichzeitig.
- Teile von UiTest: 1 Einrichten/Programmieren/Show, 2 Abläufe und Kontrollpanel, 3 Geräteeditor, 4 Fernbedienung,
  6 Zeitleiste, 7 Import, 9 Kanäle/Kalibrierung/Audioszene, 10 Pixel/Szenen/fertige Effekte, 11 Takt und Zeitsteuerung.
  5 und 8 sind keine Tests: 5 stellt die Webseite bereit (Port 8099, braucht `WebTest.ps1`), 8 macht Bilder eines anderen Projekts (viertes Argument), auch in 3D.
- UiTest legt Bilder in `build\ui` ab, mit angegebener Sprache in einem Unterordner. **Nach Änderungen an der Oberfläche ansehen**, auch
  bei 200 % und auf Französisch (längste Texte). `ZU BREIT` in der Ausgabe = Beschriftung passt nicht.
- Konsolenausgaben sind CP850: `| iconv -c -f CP850 -t UTF-8`.
- `PC_DIMMER_DATA` (Umgebungsvariable) lenkt Einstellungen in einen anderen Ordner, wenn das Programm selbst getestet wird.
- Tests ohne Hardware: `SilentDevice` für Ton und Takteingang, nachgebildetes USB in UiTest, `TPCDEngine.OnClock` als Uhr,
  `Kernel.Tick(Zeit)` statt Kernel-Thread.
- Neue Testgruppen und UiTest-Teile in den Listen in `build.ps1` ergänzen.

**Reihenfolge nach einer Änderung:** `-NoTests` → betroffene Gruppen und UiTest-Teile → Bilder ansehen → voller Build →
WebTest (wenn Web berührt) → `package.ps1` → Doku in `docs\`, README und diese Datei nachziehen.

## Fallstricke

- Git-Bash-`sed` macht aus CRLF nur LF. Danach alle Quelltexte wieder auf BOM und CRLF bringen:
  `find src tests tools -name '*.pas' -o -name '*.dpr' | while read f; do perl -pi -e 's/\r?\n/\r\n/; s/^(\xEF\xBB\xBF)?/\xEF\xBB\xBF/ if $.==1; close ARGV if eof' "$f"; done`
- Fenster entstehen im Code mit `CreateNew`, `.dfm`-Dateien gibt es bewusst nicht (der Quelltext wird nur noch durch KI bearbeitet).
  `TPcdForm.ScaleForPPI` löscht `ScalingFlags`, sonst wächst bei 200 % nur der Inhalt und nicht das Fenster. Die Größe ändert sich,
  bevor `FCurrentPPI` gilt: eigene Aufteilung nach dem Skalieren wiederholen (`TMainForm.ArrangePanels`).
- Neue Units der Oberfläche in `src\app\PCDimmer6.dpr` eintragen; Units aus `src\core` findet der Compiler selbst.
- Lokale Prozeduren lassen sich nicht in anonymen Methoden verwenden (E2555). `Vcl.ComCtrls` bringt ein eigenes `bsNormal`
  mit, dann `App.Controls.bsNormal` schreiben.
- Eigene Testprogramme außerhalb des Projekts mit `-NU<Ordner>` übersetzen, sonst landen `.dcu` in `src`.
- Texte: neue Zeile `de | en | fr` in `src\lang\Texte.txt`, vorher nach dem deutschen Schlüssel suchen. Ein deutscher Text
  hat genau eine Übersetzung: „Wiederholen“ ist schon „Redo“, für eine andere Bedeutung anders formulieren.
  Französisch braucht geschützte Leerzeichen vor `: ? ! ;` und in `« »`. `Tests.Lang` prüft Vollständigkeit und Platzhalter.
- Rückgängig speichert das ganze Projekt und lädt es neu. Nach `BeginEdit`, `Undo`, `Redo` oder Laden keine alten
  Objektzeiger benutzen. Beim Ziehen eines Reglers einen gleichbleibenden `MergeKey` angeben, damit es ein Schritt bleibt.
- `TPCDEngine` nur aus dem Hauptthread aufrufen. Threads der Tonaufnahme und Ausgabe nie beenden, während die Sperre
  des Kernels gehalten wird.
- Projektdateien müssen ladbar bleiben: neue Felder mit Standardwert lesen, `ProjectFormatVersion` (1) nur bei echtem Bruch erhöhen.

## Entwurfsentscheidungen

- **Elemente** (`TShowItem` in `PCD.Items`): Szene, Sequenz, Effekt, Lichtpunkte, Cueliste, Zeitleiste, Audioszene, Zeitsteuerung.
  Für eine neue Art alle `array [TItemKind]` erweitern (suchen), dazu `ItemClass`, `KeepItems`, `TController.ItemInfo`, Menü „Neu“,
  einen Bereich in `App.Flow` und die Gruppenliste in `src\web\index.html`.
- **Alle Bedienwege** (Fenster, Kontrollpanel, Web, MIDI, X-Touch, Stream Deck) rufen dieselben Methoden von `TController`
  und `TPCDEngine` auf. Neue Funktionen dort einbauen, nicht im Fenster.
- **Takt:** `TBeatSettings` gehört zum Projekt, der gewählte Eingang zum PC (`settings.ini`, `[Ton] TaktEingang`). Bei „Soundkarte“ und
  „Von Hand“ ist der Kernel im Schrittbetrieb (`SetStepped`): `BeatHit` zählt weiter, dazwischen gleitet der Takt höchstens bis
  kurz vor den nächsten Schlag. Erkannt wird mit Bandpass und Hüllkurve, die FFT dient nur der Anzeige. Zeitleisten haben
  einen eigenen Takt.
- **Zeitsteuerung:** `TSchedule` berechnet nur Zeitpunkte, `TPCDEngine.UpdateSchedules` schaltet einmal je Sekunde an den Übergängen.
  Von Hand Beendetes startet deshalb nicht gleich wieder. `Enabled` steht im Projekt, wird von Rückgängig aber nicht geändert.
- **Schnittstellen:** Alle Befehle für KI und andere Programme stehen in `PCD.Tools` und laufen durch `TLightApi`; HTTP und MCP
  enthalten keine Lichttechnik. Ändern und löschen dürfen sie nur Elemente der Kategorie „KI“. Orte dort in Metern ab Bühnenmitte,
  intern ab der Ecke hinten links. MCP bleibt in zwei Fassungen, weil Claude Desktop für EXE-Server noch `initialize` benutzt.
- **Kalibrierung:** `TFixture.Calibration` ist `NoArea` (-1), `StageAreaIndex` (-2, `StageArea`, immer da) oder ein eigener Bereich ab 0; immer
  `CurrentArea` aus `PCD.Aim` benutzen, wenn es auf die Stellung ankommt (`GetArea` kennt die Umgebung der Bühne nicht). Innerhalb des
  Vierecks rechnet der Kernel bilinear, außerhalb mit dem Gitter `TCalibration.Beyond` (aufgeklappter Raum: Wände, Publikum in Kopfhöhe).
  `PCD.Aim` schätzt aus fünf oder zehn Punkten (`SecondArea`, freiwillig) Drehwinkel, wirkliche Lage und Schräghang.
  Beim Kalibrieren gelten rohe Stellungen (`AimFixture`, `IsRawAim`); Anzeigen müssen das an `BeamOf` weitergeben.
  KI richtet und bewegt nur mit Bühnenkalibrierung: hängend = Boden, stehend = Decke.
- **Pixel:** Lauflichter sind ein Effekt (`esChase`), keine Sequenz. Ohne echten Dimmer hat jeder Pixel einen eigenen (`dimmer@n`).
- **USB-Interfaces** laufen direkt über HID (`PCD.Output.Usb`), serielle ohne Hersteller-DLL (`PCD.Output.Serial`).
- **Import** (`PCD.Legacy`, `PCD.Import`) nur für das Projektformat 491 des alten Programms.

Einzelheiten zu jedem Bereich: `docs\` (Geräteeditor, Effekte, Zeitleiste, Takt und Zeitsteuerung, Kalibrierung,
Fernbedienung, Schnittstellen, DMX-Interfaces, Import, Sprachen, Installation). Vor Änderungen dort zuerst nachlesen.

## Was an echter Hardware geprüft ist

| Bestätigt | Noch ohne Rückmeldung |
|---|---|
| Art-Net-Ausgabe | serielle Interfaces, FX5, Nodle U1, R4S |
| DE-Interface über HID, auch Neuverbinden, am Scheinwerfer | Touchscreen mit mehreren Fingern |
| Mithören der PC-Wiedergabe als Takt (künstliche Schläge) | Takt mit echter Musik, Mikrofon, Line-In |
| | MIDI, X-Touch, Stream Deck, MIDI-Timecode |
| | Kalibrierung, Geräteeditor-Test und Drehrichtung am Moving Head |
| Steuerung über Claude Desktop (Grundfunktion) | fertige Effekte, Pixelbar und Pixel-Lauflicht an echten Lampen |
| | Bühnenkalibrierung, Zielen im Raum und 3D-Ansicht am echten Aufbau, OSC-Programme |
