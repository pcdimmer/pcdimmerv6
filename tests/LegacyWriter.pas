unit LegacyWriter;

{ Schreibt ein kleines Projekt im Format von PC_DIMMER 4.91, damit die Tests ohne
  echte Projekte auskommen }

interface

uses
  System.SysUtils;

const
  LegacyLampId = '{11111111-1111-1111-1111-111111111111}';
  LegacySceneId = '{22222222-2222-2222-2222-222222222222}';
  LegacySimpleId = '{33333333-3333-3333-3333-333333333333}';

/// Ein RGB-Scheinwerfer ab Adresse 10, eine Geräteszene (rot), eine einfache Szene
/// (Kanal 10 und 100) und eine Taste auf dem Kontrollpanel
function LegacyCore: TBytes;
procedure WriteLegacyFile(const FileName: string; const Core: TBytes);

implementation

uses
  System.Classes, System.IOUtils, System.ZLib, PCD.Legacy;

type
  TWriter = class(TBytesStream)
  public
    procedure Zero(Count: Integer);
    procedure B(Value: Byte);
    procedure I(Value: Integer);
    procedure T(const Value: string; Size: Integer = 255);
    procedure G(const Id: string);
    procedure Head(const Id, Name: string);
  end;

procedure TWriter.Zero(Count: Integer);
var
  X: TBytes;
begin
  SetLength(X, Count);
  WriteBuffer(X[0], Count);
end;

procedure TWriter.B(Value: Byte);
begin
  WriteBuffer(Value, 1);
end;

procedure TWriter.I(Value: Integer);
begin
  WriteBuffer(Value, 4);
end;

procedure TWriter.T(const Value: string; Size: Integer);
var
  X: TBytes;
  E: TEncoding;
begin
  E := TEncoding.GetEncoding(1252);
  try
    X := E.GetBytes(Value);
  finally
    E.Free;
  end;
  B(Length(X));
  SetLength(X, Size);
  WriteBuffer(X[0], Size);
end;

procedure TWriter.G(const Id: string);
var
  X: TGUID;
begin
  X := StringToGUID(Id);
  WriteBuffer(X, SizeOf(X));
end;

procedure TWriter.Head(const Id, Name: string);
begin
  G(Id);
  T(Name);
  T('');
end;

function LegacyCore: TBytes;
const
  Kinds: array [0 .. 2] of string = ('r', 'g', 'b');
var
  W: TWriter;
  K: Integer;
  Values, Active: TBytes;
begin
  W := TWriter.Create;
  try
    W.T('491');
    W.Zero(256 + 256 + 8);
    W.T('Theater Übung');
    W.Zero(256);
    W.T('Technik');
    W.Zero(256);
    W.I(0);            // Audioeffektplayer
    for K := 1 to 4 do // Projekteinstellungen
      W.I(0);
    W.Zero(2 + 17 * 21);
    W.I(0);
    W.I(0);            // Figuren
    W.I(1);            // Einfache Szenen
    W.Head(LegacySimpleId, 'Saallicht');
    W.I(2000);
    SetLength(Values, LegacyChannels);
    SetLength(Active, LegacyChannels);
    Values[9] := 255;
    Active[9] := 1;
    Values[99] := 51;
    Active[99] := 1;
    W.WriteBuffer(Values[0], LegacyChannels);
    W.WriteBuffer(Active[0], LegacyChannels);
    W.T('Saal');
    for K := 1 to 5 do // Audio, Bewegung, Befehle, Kombinationen, Abläufe
      W.I(0);
    for K := 1 to 3 do // Timeline, Skripttimer, Tastenkürzel
      W.I(0);
    W.Zero(16396);

    W.I(1); // Geräte
    W.G(LegacyLampId);
    W.T('Bühne links');
    W.T('Prüflampe');
    W.T('');
    W.T('Prüfwerk');
    W.T('');
    W.B(10);
    W.B(0); // Startadresse 10
    W.Zero(4);
    W.I(0);
    W.B(1);
    W.Zero(4);
    W.B(32);
    W.Zero(2 + 3);
    W.I(1);
    W.I(80);  // Y
    W.I(120); // X
    W.I(0);
    W.Zero(9 + 5 + 5);
    W.I(0);
    W.Zero(2);
    for K := 1 to 3 do
      W.I(0);
    W.Zero(2);
    W.T('');
    W.Zero(3);
    W.T('');
    W.Zero(2 + 2);
    W.Zero(5);
    W.T('');
    W.Zero(5);
    W.T('');
    W.Zero(2);
    W.Zero(5);
    W.T('');
    W.Zero(4 + 13 + 1 + 16 + 3 + 2);
    W.I(3);
    for K := 0 to 2 do
    begin
      W.B(0);
      W.B(255);
      W.T(Kinds[K]);
      W.T(Kinds[K].ToUpper);
      W.B(1);
      W.Zero(2);
    end;
    W.I(0); // Presets

    W.I(1); // Geräteszenen
    W.Head(LegacySceneId, 'Alles rot');
    W.I(1500);
    W.T('Farben');
    W.I(1);
    W.G(LegacyLampId);
    W.I(3);
    W.B(1);
    W.B(1);
    W.B(1);
    W.I(3);
    W.B(255);
    W.B(0);
    W.B(0);
    for K := 1 to 2 do // Zufall
    begin
      W.I(3);
      W.Zero(3);
    end;
    W.I(3);
    W.Zero(12);
    W.I(3);
    W.I(-1);
    W.I(-1);
    W.I(500);
    W.I(0);
    for K := 1 to 3 do // Gruppen, Softpatch
      W.I(0);
    W.I(0); // Effektsequenzer
    W.I(0);
    W.Zero(256); // Bühnenansicht
    W.I(800);
    W.I(450);
    W.Zero(4);
    for K := 1 to 3 do
      W.I(0);
    for K := 1 to 9 do // Desktop
    begin
      W.Zero(39);
      W.I(0);
    end;
    W.Zero(44 * (28 + 24 + 12)); // Joystick
    W.Zero(193780);
    W.I(1); // Kontrollpanel mit einer Zeile und zwei Spalten
    W.I(2);
    W.G(LegacySceneId);
    W.T('Rot', 30);
    W.I($0000FF);
    W.I(1);
    W.Zero(2 + 256);
    W.Zero(16);
    W.T('Skript', 30);
    W.I(0);
    W.I(2);
    W.Zero(2 + 256);
    W.I(0); // MIDI
    W.I(0); // Data-In
    W.Zero(21);
    W.I(0);
    W.Zero(48);
    W.I(0); // Automatikszenen
    W.Zero(256);
    for K := 1 to 5 do // Textbuch, Submaster, Cueliste, Timecode, Fernbedienung
      W.I(0);
    W.I(0); // Mediacenter
    W.I(0); // Pluginszenen
    W.Zero(32 * 13 + 41 + 3);
    for K := 1 to 10 do // Auswahl … Stream Deck
      W.I(0);
    Result := Copy(W.Bytes, 0, W.Size);
  finally
    W.Free;
  end;
end;

procedure WriteLegacyFile(const FileName: string; const Core: TBytes);
var
  W: TWriter;
  X: TBytes;
begin
  W := TWriter.Create;
  try
    ZCompress(Core, X);
    W.B(0);
    W.B(7);
    W.WriteBuffer(PAnsiChar('Projekt')^, 7);
    W.I(Length(Core));
    W.I(Length(X));
    W.WriteBuffer(X[0], Length(X));
    TFile.WriteAllBytes(FileName, Copy(W.Bytes, 0, W.Size));
  finally
    W.Free;
  end;
end;

end.
