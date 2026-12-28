; Installationsprogramm für PC_DIMMER 6 (Inno Setup 6). Aufruf über ..\package.ps1
#ifndef AppVersion
  #define AppVersion "6.0.0"
#endif
#define Root ".."

[Setup]
AppId={{7B0C1C52-3E0B-4C0A-9C55-9D1B6A7F6D06}
AppName=PC_DIMMER 6
AppVersion={#AppVersion}
AppVerName=PC_DIMMER {#AppVersion}
AppPublisher=PC_DIMMER
VersionInfoVersion={#AppVersion}
DefaultDirName={autopf}\PC_DIMMER 6
DefaultGroupName=PC_DIMMER 6
DisableProgramGroupPage=yes
; Ohne Administratorrechte für das eigene Benutzerkonto; auf Wunsch für alle Benutzer
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir=..\dist
OutputBaseFilename=PC_DIMMER_{#AppVersion}_Setup
SetupIconFile=PC_DIMMER.ico
WizardImageFile=Seite.bmp
WizardSmallImageFile=Klein.bmp
UninstallDisplayIcon={app}\PCDimmer6.exe
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
ChangesAssociations=yes
CloseApplications=yes

[Languages]
Name: "de"; MessagesFile: "compiler:Languages\German.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"

[CustomMessages]
de.Example=Beispiel Kleine Bühne
en.Example=Example Small stage
fr.Example=Exemple Petit plateau
de.ExampleFile=Kleine Bühne
en.ExampleFile=Small stage
fr.ExampleFile=Petit plateau

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "..\bin\PCDimmer6.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\bin\PCDimmerMcp.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\bin\PC_DIMMER.mcpb"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Root}\LICENSE"; DestDir: "{app}"; DestName: "Lizenz.txt"; Flags: ignoreversion
Source: "{#Root}\Devices\*"; DestDir: "{app}\Devices"; Flags: ignoreversion recursesubdirs
Source: "{#Root}\Devicepictures\*"; DestDir: "{app}\Devicepictures"; Excludes: "Thumbs.db"; Flags: ignoreversion recursesubdirs
Source: "..\examples\*.pcd6"; DestDir: "{app}\Beispiele"; Flags: ignoreversion

[InstallDelete]
; Der frühere 32-Bit-Hilfsprozess für USB-Interfaces wird nicht mehr gebraucht
Type: files; Name: "{app}\PCDBridge32.exe"
Type: files; Name: "{app}\fx5_usbdmx.dll"
Type: files; Name: "{app}\Nodle_USB.dll"
; Frühere Fassungen brachten jedes Bild in mehreren Größen mit
Type: filesandordirs; Name: "{app}\Devicepictures\32 x 32"
Type: filesandordirs; Name: "{app}\Devicepictures\64 x 64"
Type: filesandordirs; Name: "{app}\Devicepictures\96 x 96"
Type: filesandordirs; Name: "{app}\Devicepictures\128x128"
Type: filesandordirs; Name: "{app}\Devicepictures\Alte Bilder"
Type: filesandordirs; Name: "{app}\Devicepictures\GobosSmall"
Type: filesandordirs; Name: "{app}\Devices\Icons"
Type: filesandordirs; Name: "{app}\Gobos"

[Icons]
Name: "{group}\PC_DIMMER 6"; Filename: "{app}\PCDimmer6.exe"
Name: "{group}\{cm:Example}"; Filename: "{app}\Beispiele\{cm:ExampleFile}.pcd6"
Name: "{autodesktop}\PC_DIMMER 6"; Filename: "{app}\PCDimmer6.exe"; Tasks: desktopicon

[Registry]
; Doppelklick auf .pcd6 öffnet das Projekt. Alte .pcdproj-Dateien bleiben bei Version 4.
Root: HKA; Subkey: "Software\Classes\.pcd6"; ValueType: string; ValueData: "PCDimmer6.Projekt"; Flags: uninsdeletevalue uninsdeletekeyifempty
Root: HKA; Subkey: "Software\Classes\PCDimmer6.Projekt"; ValueType: string; ValueData: "PC_DIMMER-Projekt"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\PCDimmer6.Projekt\DefaultIcon"; ValueType: string; ValueData: "{app}\PCDimmer6.exe,0"
Root: HKA; Subkey: "Software\Classes\PCDimmer6.Projekt\shell\open\command"; ValueType: string; ValueData: """{app}\PCDimmer6.exe"" ""%1"""

[Run]
Filename: "{app}\PCDimmer6.exe"; Description: "{cm:LaunchProgram,PC_DIMMER 6}"; Flags: nowait postinstall skipifsilent
