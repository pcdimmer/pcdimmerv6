![PC_DIMMER](logo/PCDIMMER_Logo_darkgray.png)

# PC_DIMMER 6

Neufassung von PC_DIMMER für Windows 10/11 (64 Bit), gebaut mit Delphi 10.4 ohne
Fremdkomponenten.

    .\build.ps1            alles übersetzen und alle Tests ausführen (etwa 3 Minuten)
    .\build.ps1 -NoTests   nur übersetzen

Programm starten: `bin\PCDimmer6.exe`. Beispielprojekt: `examples\Kleine Bühne.pcd6`.
Alles Nötige liegt in diesem Ordner. Geräte und Bilder sucht das Programm neben sich und bis zu
drei Ebenen darüber, findet sie also auch von `bin` aus.

## Stand

| Stufe | Inhalt | Stand |
|---|---|---|
| 1 | Kern: Fließkomma-Kernel, Projektdatei, Art-Net | fertig, an Hardware bestätigt |
| 2 | Hauptfenster, Geräteassistent, Bühnenansicht, Geräteszenen, DE-Interface | fertig, DE-Interface an Hardware bestätigt |
| 3 | Sequenzer, Cueliste, Bewegungen, Knotensteuerung, Kontrollpanel | fertig, Touchscreen an Hardware zu prüfen |
| 4 | Geräteeditor, siehe `docs\Geräteeditor.md` | fertig, Test am Gerät an Hardware zu prüfen |
| 5 | Weboberfläche, MIDI, X-Touch, Stream Deck, siehe `docs\Fernbedienung.md` | fertig, an Hardware zu prüfen |
| 6 | Zeitleiste: Musik, Licht auf beliebig vielen Spuren, MIDI-Timecode, siehe `docs\Zeitleiste.md` | fertig, an Hardware zu prüfen |
| 7 | Import alter Projekte (siehe `docs\Import.md`), serielle Interfaces (`docs\DMX-Interfaces.md`), Installation (`docs\Installation.md`) | fertig, serielle Interfaces an Hardware zu prüfen |

Nach Stufe 7 ergänzt: Kalibrierung für Bewegtscheinwerfer, Kanalübersicht, Audioszenen, wählbare Taktquelle
und Zeitsteuerung (`docs\Takt und Zeitsteuerung.md`), siehe
`docs\Kalibrierung.md`. Bühne in 3D: ebenfalls dort. Lauflicht über Pixel, fertige Effekte und das Schloss am Gerät:
`docs\Effekte.md`.
Steuerung durch KI und andere Programme (HTTP, MCP, OSC): `docs\Schnittstellen.md`.
Sprachen (Deutsch, Englisch, Französisch): `docs\Sprachen.md`.

## Aufbau

    src\core     Kern ohne Oberfläche
      PCD.Kernel          Mischung und Überblendung, 40 Schritte/s in eigenem Thread
      PCD.Patch           Gerät und Eigenschaft <-> Kernelkanal
      PCD.Project         Projektmodell und Datei
      PCD.Items           Szenen, Sequenzen, Effekte, Lichtpunkte, Cuelisten, Panelseiten (Daten)
      PCD.Flow            macht daraus fertige Abläufe für den Kernel, Lauflicht-Generator
      PCD.Timeline        mischt die Blöcke einer Zeitleiste; PCD.Clock = Uhr und MIDI-Timecode
      PCD.Media           Musik lesen, ausgeben, Takt erkennen
      PCD.Wasapi          Soundkarten von Windows
      PCD.Beat            Schläge aus dem Toneingang
      PCD.FixtureType     Gerätetypen, liest .pcddevc
      PCD.DeviceLibrary   Suche in den Geräteordnern
      PCD.Aim             wohin ein Scheinwerfer im Raum strahlt, Pan und Tilt für einen Punkt, Umgebung der Bühne
      PCD.Color           Farbwunsch -> Kanäle, Kanalwerte -> sichtbare Farbe
      PCD.Output*         Treiber mit eigenem Thread und automatischer Neuverbindung
      PCD.Output.Usb      DE-Interface, FX5, Nodle U1 und R4S direkt über HID
      PCD.Output.Serial   DMX4ALL, Enttec, Eurolite, MiniDMX am COM-Anschluss
      PCD.Legacy          liest Projekte aus PC_DIMMER 4; PCD.Import überträgt sie
      PCD.Engine          verbindet alles; einziger Zugang zum Licht
      PCD.Http            kleiner HTTP-Server für die Weboberfläche
      PCD.Tools           Befehle für andere Programme und KI; PCD.Mcp = Nachrichten für KI-Programme
      PCD.Lang            Übersetzung der Texte (Tabelle: src\lang\Texte.txt)
    src\mcp      PCDimmerMcp: verbindet Claude Desktop und andere KI-Programme mit PC_DIMMER
    src\app      Oberfläche
      App.Controller      Auswahl, Rückgängig, Szenen, Abläufe, Panel-Aktionen (ohne Fenster, testbar)
      App.MainForm        Hauptfenster: Einrichten, Programmieren, Abläufe, Show
      App.Moods           Auswahl der fertigen Effekte (Feuer, Gewitter …)
      App.Flow            Bearbeiten von Sequenz, Effekt, Lichtpunkten, Cueliste; Lauflicht-Assistent
      App.Timeline        Zeitleiste mit der Maus bearbeiten
      App.Calibration     Bewegungsbereich mit fünf Punkten einstellen, Gerät fährt mit
      App.Channels        Kanalübersicht in Kacheln
      App.Beat            Takt von der Soundkarte einstellen
      App.DeviceEditor    Geräteeditor mit Vorschau und Test am Gerät
      App.Panel           Kontrollpanel und Cue-Leiste
      App.StageView       Bühnenansicht (Direct2D); App.Stage3D = räumliche Darstellung mit Gobos
      App.BeamDialog      Strahlrichtung, Öffnungswinkel und Drehbereich
      App.ControlPanel    Bedienfeld, entsteht aus den Kanälen der Geräte
      App.Controls        eigene Bedienelemente
      App.Dialogs         Geräteassistent, Ausgänge, Szeneneigenschaften
      App.Remote          verbindet die Fernbedienungen, MIDI-Zuordnungen; App.RemoteDialog = Fenster
      App.Web             Weboberfläche (Seite: src\web\index.html)
      App.Api             führt Befehle anderer Programme und KI aus; App.Osc = OSC
      App.Surface         Bedienpult-Logik; App.Xctl = X-Touch im Netzwerk, App.Midi = MIDI-Anschluss
      App.StreamDeck      Elgato Stream Deck über USB; App.QrCode = QR-Code
    tests        PCDTests (Kern, Steuerklasse), UiTest (bedient das Fenster,
                 Bilder in build\ui)
                 WebTest.ps1 bedient die Weboberfläche in einem unsichtbaren Edge (etwa 20 s)
    Devices      mitgelieferte Gerätedateien (.pcddevc, nur die Angaben, die Version 6 liest)
    Devicepictures  Gerätebilder in einer Größe (128 Pixel), verkleinert wird beim Zeichnen; Gobos
    logo         Vorlagen des Logos; tools\MakeLogo.ps1 erzeugt daraus Programmsymbol und Bilder
    setup        Skript für Inno Setup, Programmsymbol; package.ps1 baut daraus dist\
    tools        ArtNetTest, MakeDemo (erzeugt das Beispielprojekt), CleanDevices (entfernt aus
                 alten Gerätedateien Fensteraufbau und Skript und prüft, dass das Gerät gleich bleibt),
                 MakeTestMp3.ps1 (erzeugt tests\data\klick.mp3)

## Regeln

- Quelltexte: UTF-8 mit BOM, Zeilenende CRLF.
- Jeder sichtbare Text steht deutsch in `Tr('…')` und mit allen Sprachen in `src\lang\Texte.txt`.
- Werte sind Fließkommazahlen von 0 bis 1, nur Pan und Tilt dürfen von -1 bis 2 gehen (über die Ecken der
  Kalibrierung hinaus, `ClampAim`). Universum und Adresse zählen intern ab 0, in Datei
  und Oberfläche ab 1.
- Licht wird nur über `TPCDEngine` gesteuert. Änderungen am Projekt laufen über
  `TController.BeginEdit`/`EndEdit`, dann funktioniert Rückgängig von selbst. Danach sind alle
  Projektobjekte neu: Ids merken, keine Objekte.
- Jede laufende Szene ist eine Ebene im Kernel, die direkte Bedienung liegt darüber. Bewegungen um
  die aktuelle Position liegen ganz oben und werden addiert.
- Was ein Kanal abschnittsweise tut, steht in `TFixtureChannel.Ranges`. Bedient werden Funktionen wie
  `strobe` oder `gobo2rot:turn`, nie feste Kanalwerte. Einzelheiten in `docs\Geräteeditor.md`.
- Sequenzen und Effekte laufen als `TKernelPlayer` im Kernel-Thread und kennen nur Kanalnummern.
  Nach Änderungen erzeugt `TPCDEngine.ItemsChanged` sie neu, sie laufen an derselben Stelle weiter.
- Ein neueres Element beendet verdeckte ältere. Sequenzen und Effekte beenden dabei keine Szenen,
  damit das Grundlicht nach dem Lauflicht wieder da ist.
- Ein Cue beschreibt, was dann läuft. Was schon läuft, läuft ohne Neustart weiter.
- Cuelisten schalten in `TPCDEngine.Update` weiter, das der Hauptthread regelmäßig aufruft.
- Netzwerk-, MIDI- und USB-Threads geben ihre Arbeit mit `TRemoteHub.Post` an den Hauptthread.
- JSON-Zahlen immer mit `.AsDouble` lesen (`TJSONNumber.Value` liefert deutsches Komma).
- ZIP-Einträge nie mit `TZipFile.Read(Index, Bytes)` lesen: Delphi 10.4 überschreibt bei
  beschädigten Dateien fremden Speicher. Stattdessen `ReadZipEntry` in `PCD.Project`.
- Fenster werden im Code für 96 dpi aufgebaut (`TPcdForm`) und dann skaliert. Nachträglich
  erzeugte Elemente brauchen `ScaleForPPI`.

## Projektdatei (.pcd6)

ZIP-Archiv mit lesbaren JSON-Dateien: `manifest`, `fixture-types`, `fixtures`, `groups`,
`scenes`, `flows` (Sequenzen, Effekte, Lichtpunkte, Cuelisten, Zeitleisten, Audioszenen, Zeitsteuerungen), `panels`, `remote` (MIDI-Zuordnungen), `outputs`. Unbekannte Dateien bleiben beim Speichern erhalten. Beschädigte Einträge
werden übersprungen und gemeldet. Die vorherige Fassung bleibt als `.bak` neben der Datei.
Einmal pro Minute entsteht bei ungespeicherten Änderungen eine automatische Sicherung in
`%APPDATA%\PC_DIMMER6`. Eigene Gerätedateien gehören dort in den Ordner `Devices`.
