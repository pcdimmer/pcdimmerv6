# Fernbedienung (Stufe 5)

Alles wird im Fenster „Fernbedienung“ (Handy-Symbol oben im Hauptfenster) eingerichtet. Nach der
Installation ist alles ausgeschaltet. Was eingeschaltet ist, gilt für den Rechner
(`%APPDATA%\PC_DIMMER6\settings.ini`); die Zuordnungen von MIDI-Reglern stehen im Projekt
(`remote.json`). Die Seiten „KI“ und „OSC“ beschreibt `docs\Schnittstellen.md`.

## Handy und Tablet

Im selben WLAN den QR-Code öffnen oder Adresse und PIN eintippen. Vier Bereiche: Tasten
(Kontrollpanel), Szenen, Cues, Geräte. Gesamthelligkeit und Blackout sind immer sichtbar. Die
Auswahl der Geräte am Handy ist unabhängig von der am PC.

- Eine gehaltene Taste („nur solange gedrückt“) lässt das Programm los, wenn das Handy acht Sekunden
  schweigt, zum Beispiel weil das WLAN weg ist.
- Fünf falsche PINs sperren die Adresse für 30 Sekunden. Eine neue PIN meldet alle Geräte ab.
- Die Verbindung ist nicht verschlüsselt. Sie ist für das eigene Netz gedacht, nicht für das Internet.

Technik: `PCD.Http` ist ein kleiner HTTP-Server, `App.Web` beantwortet die Anfragen, die Seite ist
`src\web\index.html` (steckt als Ressource im Programm).

| Anfrage | Zweck |
|---|---|
| `POST /api/login {pin}` | liefert den Schlüssel, der danach in der Kopfzeile `X-Token` steht |
| `GET /api/show` | Aufbau der Show: Panelseiten, Szenen, Cues, Geräte mit Bedienelementen, Gruppen |
| `GET /api/live?v=` | aktueller Stand; wartet bis zu vier Sekunden auf eine Änderung |
| `POST /api/do {do, …}` | Befehl, z. B. `toggle`, `go`, `master`, `color`, `attr` |
| `POST /api/values {ids}` | Werte der Geräte |

## MIDI-Geräte

Je Gerät: nicht benutzen, frei belegen oder Bedienpult.

- **Frei belegen**: „Anlernen“, Regler bewegen, Funktion wählen. Möglich sind alle Funktionen des
  Kontrollpanels und Eigenschaften von Geräten, entweder einer Gruppe oder der gerade ausgewählten
  Geräte. LEDs und Motorregler bekommen eine Rückmeldung. Endlosregler müssen ihre Schritte als
  1…63 (rechts) und 127…65 (links) senden.
- **Bedienpult**: Mackie Control, also auch das X-Touch über USB.

## X-Touch und andere Bedienpulte

Über Netzwerk mit dem Protokoll Xctl (UDP-Port 10111). Das Pult meldet sich selbst; am Pult wird die
Adresse des PCs eingetragen. Die Regler folgen der Auswahl auf der Bühne: Wer einen Moving Head
anklickt, hat sofort Dimmer, Pan, Tilt, Farbrad und Gobo auf den Zügen. Die Belegung der Tasten zeigt
das Fenster. Tasten ohne feste Aufgabe lassen sich wie MIDI-Tasten anlernen.

`App.Surface` enthält die gesamte Bedienlogik und kennt den Übertragungsweg nicht; `App.Xctl` ist das
Netzwerk, `App.Midi` der MIDI-Anschluss.

## Stream Deck

Direkt über USB, ohne die Software von Elgato (sie muss beendet sein). Unterstützt: Original, MK.2,
Mini, XL, Neo, Plus (nur die Tasten). Gezeigt werden die Seiten des Kontrollpanels in derselben
Anordnung, wenn sie auf das Gerät passen, sonst der Reihe nach. Regler: kurz drücken schaltet,
halten dimmt.

## Regeln für Änderungen

- Netzwerk-, MIDI- und USB-Threads fassen das Projekt nie an. Sie übergeben ihre Arbeit mit
  `TRemoteHub.Post` an den Hauptthread.
- `TRemoteHub.Tick` läuft im Zeitgeber des Hauptfensters: Pult 25-mal, Stream Deck 16-mal,
  Rückmeldung 10-mal pro Sekunde. Gesendet wird nur, was sich geändert hat.
- Wer etwas gedrückt hält, muss es auch bei Verbindungsabbruch loslassen (`ReleaseAll`).
- Der Kernel übernimmt direkte Werte erst mit dem nächsten Schritt (25 ms). Schrittweise Regler merken
  sich deshalb kurz ihren letzten Wert.

## An Hardware zu prüfen

X-Touch (Netzwerk und USB), Stream Deck, MIDI-Regler, Handy im WLAN. Ohne Hardware geprüft sind die
Pakete, die Logik und der Browser (`tests\WebTest.ps1` tippt und zieht in einem echten Edge).
