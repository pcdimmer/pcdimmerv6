# Installationspaket bauen

    .\build.ps1
    .\package.ps1 -Version 6.0.0

Danach liegen in `dist`:

- `PC_DIMMER_6.0.0_Setup.exe` – Installationsprogramm (Inno Setup 6, Skript `setup\PCDimmer6.iss`).
  Es braucht keine Administratorrechte, richtet Startmenü und Doppelklick auf `.pcd6` ein und
  stört eine vorhandene Version 4 nicht.
- `PC_DIMMER_6.0.0_ohne_Installation.zip` – entpacken und starten, zum Beispiel vom USB-Stick.

Einstellungen, automatische Sicherung und eigene Gerätedateien liegen in beiden Fällen in
`%APPDATA%\PC_DIMMER6` und bleiben beim Aktualisieren und Deinstallieren erhalten.

Mit dabei sind `PCDimmerMcp.exe` und `PC_DIMMER.mcpb`, die Verbindung zu KI-Programmen
(`docs\Schnittstellen.md`). `build.ps1` erzeugt beide, `-Version` gibt ihnen eine Versionsnummer.

Die Dateien sind nicht digital signiert. Windows SmartScreen warnt deshalb beim ersten Start.
