unit PCD.Legacy;

{ Liest Projektdateien von PC_DIMMER 4.x (.pcdproj, Autobackup.pcdbkup).

  Eine .pcdproj ist eine Kette gepackter Dateien. Darin liegt "Projekt", ein
  Speicherabbild der alten Datensätze in fester Reihenfolge ohne Längenangaben.
  Deshalb muss auch gelesen werden, was Version 6 nicht braucht. Geprüft wird
  am Schluss: Der Leser muss genau am Dateiende ankommen.

  Hier wird nur gelesen. Die Übertragung in ein neues Projekt macht PCD.Import. }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, PCD.Types;

const
  LegacyMinVersion = 482;
  LegacyMaxVersion = 491;
  LegacyChannels = 8192;
  /// Kanalnamen, auf die sich Szenen für Gerätegruppen beziehen
  LegacyChannelNames: array [0 .. 46] of string = ('pan', 'tilt', 'panfine', 'tiltfine', 'moves',
    'speed', 'gobo1', 'gobo1rot', 'gobo2', 'gobo2rot', 'gobo3', 'extra', 'color1', 'color2', 'r',
    'g', 'b', 'iris', 'shutter', 'dimmer', 'zoom', 'focus', 'prisma', 'prismarot', 'frost',
    'special1', 'special2', 'special3', 'special4', 'special5', 'special6', 'special7', 'special8',
    'special9', 'special10', 'file', 'option', 'volume', 'picture', 'position', 'w', 'a', 'c', 'm',
    'y', 'uv', 'fog');

type
  TLegacyItem = record
    Id, Name, Description, Category: string;
  end;

  TLegacyCommand = record
    Kind: string;    // Kennung des Befehls
    Name: string;
    Numbers: TArray<Integer>;
    Texts: TArray<string>;
    Ids: TArray<string>;
  end;

  TLegacyValue = record
    Channel: Integer; // 0-basiert im Gerät, bei Gruppen Index in LegacyChannelNames
    Value: Byte;
    Random: Boolean;
    DelayMs, FadeMs: Integer;
  end;

  /// Werte eines Geräts oder einer Gerätegruppe
  TLegacyDeviceValues = record
    Id: string;
    Values: TArray<TLegacyValue>;
  end;

  TLegacyLook = record
    Devices: TArray<TLegacyDeviceValues>;
    Commands: TArray<TLegacyCommand>;
  end;

  TLegacySlot = record
    Name, Image: string;
    Color: Integer; // TColor
    ValueFrom, ValueTo: Byte;
  end;

  TLegacyChannel = record
    Kind, Name: string;
    MinValue, MaxValue, Curve: Byte;
    Fade: Boolean;
  end;

  TLegacyRotation = record
    LeftMin, LeftMax, Off, RightMin, RightMax: Byte;
    Channel: string;
  end;

  TLegacyCalibration = record
    Name: string;
    X, Y: array [0 .. 3] of Integer; // wie TCalibration, 0..255
  end;

  TLegacyDevice = record
    Item: TLegacyItem;
    DeviceFile, Vendor, Image: string;
    Address: Integer; // ab 1 über alle Universen
    InvertPan, InvertTilt, OnStage: Boolean;
    Calibration: Integer; // 0 = keine
    Calibrations: TArray<TLegacyCalibration>;
    PictureSize, Angle: Integer;
    X, Y, Bank: TArray<Integer>;
    Colors, Colors2, Gobos, Gobos2: TArray<TLegacySlot>;
    ShutterOpen, ShutterClosed, StrobeOff, StrobeMin, StrobeMax, DimmerOff, DimmerMax: Byte;
    ShutterChannel, StrobeChannel: string;
    Gobo1Rot, Gobo2Rot, PrismRot: TLegacyRotation;
    PrismOff, PrismOn, IrisClosed, IrisOpen, IrisMin, IrisMax: Byte;
    MatrixLevel: Byte; // 1 = erstes Gerät einer Matrix, 2 = weiteres
    MatrixMain: string;
    MatrixOrder, MatrixX, MatrixY: Byte;
    AutoColor: Boolean; // nimmt an Automatikszenen teil
    Channels: TArray<TLegacyChannel>;
  end;

  TLegacyGroup = record
    Item: TLegacyItem;
    DeviceIds: TArray<string>;
  end;

  TLegacySimpleScene = record
    Item: TLegacyItem;
    FadeMs: Integer;
    Channels: TArray<Integer>; // DMX-Adressen ab 1
    Values: TBytes;
  end;

  TLegacyDeviceScene = record
    Item: TLegacyItem;
    FadeMs: Integer;
    Look: TLegacyLook;
  end;

  TLegacyAudioScene = record
    Item: TLegacyItem;
    FileName: string;
    LengthMs, FadeInMs, FadeOutMs: Integer;
    Volume: Single;
  end;

  TLegacyFigure = record
    Id, Name: string;
    X, Y: TArray<Integer>; // 0..400
  end;

  TLegacyMoveChannel = record
    Active, InvertX, InvertY, UseX, UseY: Boolean;
    CenterX, CenterY: Integer; // 800 = Mitte
    ScaleX, ScaleY: Integer;   // 10000 = 100 %
    Offset: Integer;
  end;

  TLegacyMoveDevice = record
    Id: string;
    Channels: TArray<TLegacyMoveChannel>;
  end;

  TLegacyMoveScene = record
    Item: TLegacyItem;
    OnBeat, Relative: Boolean;
    FigureId: string;
    LengthMs, Repeats: Integer;
    Devices: TArray<TLegacyMoveDevice>;
  end;

  TLegacyCommandScene = record
    Item: TLegacyItem;
    Command: TLegacyCommand;
  end;

  TLegacyCombination = record
    Item: TLegacyItem;
    Ids: TArray<string>;
    Stops: TArray<Boolean>;
  end;

  TLegacyColorScene = record
    Item: TLegacyItem;
    FadeMs, R, G, B, A, W, Level: Integer;
  end;

  /// Vorgabe für eine Auswahl von Geräten; -1 = unverändert
  TLegacyPreset = record
    Item: TLegacyItem;
    DeviceIds: TArray<string>;
    Color, Shutter, Dimmer, Iris, Focus, PrismRot, Prism, Strobe: Integer;
    Pan, Tilt: Integer; // 16 Bit
    Gobo: string;
    Kinds: TArray<string>; // alte Form: Kanalart und Wert
    Values: TBytes;
    NewForm: Boolean;
  end;

  TLegacyStep = record
    Name: string;
    Kind: Byte; // 0 = eigene Werte, 1 = Szene
    Ids: TArray<string>;
    FadeMs, WaitMs, Beats: Integer;
    Timed, StopLast: Boolean;
    Look: TLegacyLook;
  end;

  TLegacySequence = record
    Item: TLegacyItem;
    Loops, Speed: Integer;
    Endless: Boolean;
    Mode, Level: Byte;
    StartScene, StopScene: string;
    Steps: TArray<TLegacyStep>;
  end;

  TLegacyAudioEvent = record
    SceneId, Name: string;
    Stop, UseScene: Boolean;
    Position: Double; // Sekunden
    FadeMs: Integer;
    Look: TLegacyLook;
  end;

  TLegacyAudioLayer = record
    Name: string;
    Active: Boolean;
    Events: TArray<TLegacyAudioEvent>;
  end;

  TLegacyAudioShow = record
    FileName, Folder: string;
    Layers: TArray<TLegacyAudioLayer>;
  end;

  TLegacyButton = record
    Row, Column: Integer;
    Id, Name: string;
    Color: Integer;
    Kind: Integer;
  end;

  TLegacyMidi = record
    Status, Data1, Data2: Byte;
    Command: TLegacyCommand;
  end;

  TLegacyFader = record
    Name: string;
    UseScene, UseCommand: Boolean;
    SceneId: string;
    Command: TLegacyCommand;
    Devices: TArray<TLegacyDeviceValues>;
  end;

  TLegacyFaderBank = record
    Name: string;
    Faders: TArray<TLegacyFader>;
  end;

  TLegacyCue = record
    Id, Text: string;
    UseFade, StopAfter: Boolean;
    FadeMs, LiveMs: Integer;
  end;

  TLegacyCueList = record
    Name: string;
    Cues: TArray<TLegacyCue>;
  end;

  TLegacyTimeEntry = record
    Id: string;
    Seconds: Integer;
    Frame: Byte;
  end;

  TLegacyTimeList = record
    Name: string;
    Entries: TArray<TLegacyTimeEntry>;
  end;

  TLegacyNode = record
    Name: string;
    X, Y: Integer;
    R, G, B, A, W, Dimmer: Byte;
    UseA, UseW, UseDimmer: Boolean;
  end;

  TLegacyNodeSet = record
    Item: TLegacyItem;
    Stretching, FadeMs: Integer;
    Zoom: Integer; // verkleinerte Anzeige: 0 = 100 %, 5 = 50 %
    Nodes: TArray<TLegacyNode>;
  end;

  /// Inhalt der alten Projektdatei, der übernommen werden kann
  TLegacyProject = class
  public
    Version: Integer;
    Title, Author: string;
    ChannelNames: TArray<string>;
    StageWidth, StageHeight: Integer;
    Devices: TArray<TLegacyDevice>;
    Groups, Selections: TArray<TLegacyGroup>;
    SimpleScenes: TArray<TLegacySimpleScene>;
    DeviceScenes: TArray<TLegacyDeviceScene>;
    AudioScenes: TArray<TLegacyAudioScene>;
    Figures: TArray<TLegacyFigure>;
    MoveScenes: TArray<TLegacyMoveScene>;
    CommandScenes: TArray<TLegacyCommandScene>;
    Combinations: TArray<TLegacyCombination>;
    ColorScenes: TArray<TLegacyColorScene>;
    Presets: TArray<TLegacyPreset>;
    OtherScenes: TArray<TLegacyItem>; // Mediacenter, Plugins, Skripte
    Sequences: TArray<TLegacySequence>;
    AudioShows: TArray<TLegacyAudioShow>;
    PanelRows, PanelColumns: Integer;
    Buttons: TArray<TLegacyButton>;
    Midi: TArray<TLegacyMidi>;
    FaderBanks: TArray<TLegacyFaderBank>;
    CueLists: TArray<TLegacyCueList>;
    TimeLists: TArray<TLegacyTimeList>;
    NodeSets: TArray<TLegacyNodeSet>;
    /// Weitere Dateien aus dem Archiv (Name mit Unterordner)
    Files: TDictionary<string, TBytes>;
    constructor Create;
    destructor Destroy; override;
    procedure LoadFromFile(const FileName: string);
    /// Der Kern der Datei ohne Archiv
    procedure LoadFromBytes(const Bytes: TBytes);
  end;

/// Erkennt an der Endung, ob die Datei von PC_DIMMER 4 stammt
function IsLegacyProject(const FileName: string): Boolean;
/// Kennung ohne Inhalt
function IsNoId(const Id: string): Boolean;

implementation

uses
  PCD.Lang, System.IOUtils, System.ZLib, System.Math;

const
  NoGuid = '{00000000-0000-0000-0000-000000000000}';
  /// Schutz vor Unsinn in beschädigten Dateien
  MaxUnpacked = 512 * 1024 * 1024;

type
  TLegacyReader = class
  private
    FData: TBytes;
    FPos, FVersion: Integer;
    FSection: string;
    procedure Take(var Buffer; Size: Integer);
    procedure Skip(Size: Integer);
    function Bool: Boolean;
    function U8: Byte;
    function U16: Word;
    function I32: Integer;
    function Real: Single;
    function Guid: string;
    /// Text mit fester Größe; Size ist die Höchstlänge
    function Text(Size: Integer = 255): string;
    /// Anzahl der folgenden Einträge mit je mindestens MinSize Bytes
    function Count(MinSize: Integer = 1): Integer;
    procedure SkipList(ItemSize: Integer);
    function Texts: TArray<string>;
    function Guids: TArray<string>;
    function Numbers: TArray<Integer>;
    function Head: TLegacyItem;
    procedure Args(var C: TLegacyCommand);
    procedure CommandCore(var C: TLegacyCommand; WithName: Boolean);
    function Command(WithId: Boolean = True; WithName: Boolean = True): TLegacyCommand;
    function InlineValues: TArray<TLegacyValue>;
    function Look: TLegacyLook;
    function Slots(IsGobo: Boolean): TArray<TLegacySlot>;
    function Rotation(NoMinFirst: Boolean = False): TLegacyRotation;
    procedure Section(const Name: string);
    procedure ReadAudio(P: TLegacyProject);
    procedure ReadScenes(P: TLegacyProject);
    procedure ReadSettings;
    procedure ReadDevices(P: TLegacyProject);
    procedure ReadPresets(P: TLegacyProject);
    procedure ReadDeviceScenes(P: TLegacyProject);
    procedure ReadSequences(P: TLegacyProject);
    procedure ReadStage(P: TLegacyProject);
    procedure ReadInputs(P: TLegacyProject);
    procedure ReadLists(P: TLegacyProject);
    procedure ReadRest(P: TLegacyProject);
    procedure Run(P: TLegacyProject);
  end;

function IsLegacyProject(const FileName: string): Boolean;
var
  Ext: string;
begin
  Ext := ExtractFileExt(FileName).ToLower;
  Result := (Ext = '.pcdproj') or (Ext = '.pcdbkup');
end;

function IsNoId(const Id: string): Boolean;
begin
  Result := (Id = '') or (Id = NoGuid);
end;

{ TLegacyReader }

procedure TLegacyReader.Section(const Name: string);
begin
  FSection := Name;
end;

procedure TLegacyReader.Skip(Size: Integer);
begin
  if (Size < 0) or (Size > Length(FData) - FPos) then
    raise EPCDError.CreateFmt(Tr('Die Projektdatei ist beschädigt (Abschnitt "%s").'), [Tr(FSection)]);
  Inc(FPos, Size);
end;

procedure TLegacyReader.Take(var Buffer; Size: Integer);
begin
  Skip(Size);
  if Size > 0 then
    Move(FData[FPos - Size], Buffer, Size);
end;

function TLegacyReader.U8: Byte;
begin
  Take(Result, 1);
end;

function TLegacyReader.Bool: Boolean;
begin
  Result := U8 <> 0;
end;

function TLegacyReader.U16: Word;
begin
  Take(Result, 2);
end;

function TLegacyReader.I32: Integer;
begin
  Take(Result, 4);
end;

function TLegacyReader.Real: Single;
begin
  Take(Result, 4);
  if IsNan(Result) or IsInfinite(Result) then
    Result := 0;
end;

function TLegacyReader.Guid: string;
var
  G: TGUID;
begin
  Take(G, SizeOf(G));
  Result := GUIDToString(G);
end;

function TLegacyReader.Text(Size: Integer): string;
var
  Len: Integer;
  E: TEncoding;
begin
  Len := Min(U8, Size);
  Skip(Size);
  E := TEncoding.GetEncoding(1252);
  try
    Result := E.GetString(FData, FPos - Size, Len).Trim;
  finally
    E.Free;
  end;
end;

function TLegacyReader.Count(MinSize: Integer): Integer;
begin
  Result := I32;
  if (Result < 0) or (Int64(Result) * MinSize > Length(FData) - FPos) then
    raise EPCDError.CreateFmt(Tr('Die Projektdatei ist beschädigt (Abschnitt "%s").'), [Tr(FSection)]);
end;

procedure TLegacyReader.SkipList(ItemSize: Integer);
begin
  Skip(Count(ItemSize) * ItemSize);
end;

function TLegacyReader.Texts: TArray<string>;
var
  I: Integer;
begin
  SetLength(Result, Count(256));
  for I := 0 to High(Result) do
    Result[I] := Text;
end;

function TLegacyReader.Guids: TArray<string>;
var
  I: Integer;
begin
  SetLength(Result, Count(16));
  for I := 0 to High(Result) do
    Result[I] := Guid;
end;

function TLegacyReader.Numbers: TArray<Integer>;
var
  I: Integer;
begin
  SetLength(Result, Count(4));
  for I := 0 to High(Result) do
    Result[I] := I32;
end;

function TLegacyReader.Head: TLegacyItem;
begin
  Result := Default(TLegacyItem);
  Result.Id := Guid;
  Result.Name := Text;
  Result.Description := Text;
end;

procedure TLegacyReader.Args(var C: TLegacyCommand);
begin
  C.Numbers := Numbers;
  C.Texts := Texts;
  C.Ids := Guids;
end;

procedure TLegacyReader.CommandCore(var C: TLegacyCommand; WithName: Boolean);
begin
  C.Kind := Guid;
  if WithName then
  begin
    C.Name := Text;
    Skip(256);
  end;
  Skip(2 + 2 + 1 + 2 + 1); // Schaltwerte
end;

function TLegacyReader.Command(WithId, WithName: Boolean): TLegacyCommand;
begin
  Result := Default(TLegacyCommand);
  if WithId then
    Skip(16);
  CommandCore(Result, WithName);
  Args(Result);
end;

function TLegacyReader.InlineValues: TArray<TLegacyValue>;
var
  I, N: Integer;
  V: TLegacyValue;
  Active: Boolean;
begin
  Result := nil;
  N := Count(12);
  for I := 0 to N - 1 do
  begin
    V := Default(TLegacyValue);
    V.Channel := I;
    Active := Bool;
    V.Value := U8;
    Active := Bool or Active;
    V.Random := Bool;
    V.DelayMs := I32;
    V.FadeMs := I32;
    if Active then
      Result := Result + [V];
  end;
end;

function TLegacyReader.Look: TLegacyLook;
var
  I: Integer;
begin
  SetLength(Result.Devices, Count(20));
  for I := 0 to High(Result.Devices) do
  begin
    Result.Devices[I].Id := Guid;
    Result.Devices[I].Values := InlineValues;
  end;
  SetLength(Result.Commands, Count(16));
  for I := 0 to High(Result.Commands) do
  begin
    Result.Commands[I] := Command;
    InlineValues;
  end;
end;

procedure TLegacyReader.ReadAudio(P: TLegacyProject);
var
  I, J, K: Integer;
  E: TLegacyAudioEvent;
begin
  Section('Audioeffektplayer');
  SetLength(P.AudioShows, Count(512));
  for I := 0 to High(P.AudioShows) do
  begin
    P.AudioShows[I].FileName := Text;
    P.AudioShows[I].Folder := Text;
    Skip(1);
    SetLength(P.AudioShows[I].Layers, 8);
    for J := 0 to 7 do
    begin
      SetLength(P.AudioShows[I].Layers[J].Events, Count(528));
      for K := 0 to High(P.AudioShows[I].Layers[J].Events) do
      begin
        E := Default(TLegacyAudioEvent);
        E.SceneId := Guid;
        E.Name := Text;
        Skip(256);
        E.Stop := Bool;
        E.Position := Real;
        E.UseScene := Bool;
        E.FadeMs := I32;
        E.Look := Look;
        P.AudioShows[I].Layers[J].Events[K] := E;
      end;
      P.AudioShows[I].Layers[J].Active := Bool;
    end;
    Skip(6448);       // Wellenform und Equalizer
    Skip(8 + 8 + 1);  // Wiederholung: von, nach, aktiv
    Skip(1 + 48);     // Lautstärke, Video
    for J := 0 to 7 do
      P.AudioShows[I].Layers[J].Name := Text;
  end;
end;

procedure TLegacyReader.ReadScenes(P: TLegacyProject);
var
  I, J, K, N, M: Integer;
  Values, Active: TBytes;
  C: TLegacyMoveChannel;
begin
  Section('Projekteinstellungen');
  SkipList(1);
  P.ChannelNames := Texts;
  SkipList(1);
  SkipList(1);
  Skip(2 + 17 * 21);
  SkipList(2); // Kleinst- und Größtwert

  Section('Figuren');
  SetLength(P.Figures, Count(278));
  for I := 0 to High(P.Figures) do
  begin
    P.Figures[I].Id := Guid;
    P.Figures[I].Name := Text;
    Skip(2);
    N := Count(4);
    SetLength(P.Figures[I].X, N);
    SetLength(P.Figures[I].Y, N);
    for J := 0 to N - 1 do
    begin
      P.Figures[I].X[J] := U16;
      P.Figures[I].Y[J] := U16;
    end;
    Skip(4);
  end;

  Section('Einfache Szenen');
  SetLength(P.SimpleScenes, Count(2 * LegacyChannels));
  SetLength(Values, LegacyChannels);
  SetLength(Active, LegacyChannels);
  for I := 0 to High(P.SimpleScenes) do
  begin
    P.SimpleScenes[I].Item := Head;
    P.SimpleScenes[I].FadeMs := I32;
    Take(Values[0], LegacyChannels);
    Take(Active[0], LegacyChannels);
    for J := 0 to LegacyChannels - 1 do
      if Active[J] <> 0 then
      begin
        P.SimpleScenes[I].Channels := P.SimpleScenes[I].Channels + [J + 1];
        P.SimpleScenes[I].Values := P.SimpleScenes[I].Values + [Values[J]];
      end;
    P.SimpleScenes[I].Item.Category := Text;
  end;

  Section('Audioszenen');
  SetLength(P.AudioScenes, Count(784));
  for I := 0 to High(P.AudioScenes) do
  begin
    P.AudioScenes[I].Item := Head;
    P.AudioScenes[I].FileName := Text;
    P.AudioScenes[I].LengthMs := I32;
    P.AudioScenes[I].Volume := Real;
    P.AudioScenes[I].FadeInMs := I32;
    P.AudioScenes[I].FadeOutMs := I32;
    Skip(256 + 8); // Verteilung auf Ausgänge
    P.AudioScenes[I].Item.Category := Text;
  end;

  Section('Bewegungsszenen');
  SetLength(P.MoveScenes, Count(528));
  for I := 0 to High(P.MoveScenes) do
  begin
    P.MoveScenes[I].Item := Head;
    P.MoveScenes[I].OnBeat := Bool;
    P.MoveScenes[I].FigureId := Guid;
    P.MoveScenes[I].LengthMs := I32;
    Skip(1);
    P.MoveScenes[I].Repeats := I32;
    Skip(1);
    P.MoveScenes[I].Relative := Bool;
    P.MoveScenes[I].Item.Category := Text;
    SetLength(P.MoveScenes[I].Devices, Count(16));
    for J := 0 to High(P.MoveScenes[I].Devices) do
    begin
      P.MoveScenes[I].Devices[J].Id := Guid;
      N := Count(24);
      for K := 0 to N - 1 do
      begin
        C.Active := Bool;
        C.InvertX := Bool;
        C.InvertY := Bool;
        Skip(1);
        C.CenterX := U16;
        C.CenterY := U16;
        C.ScaleX := U16;
        C.ScaleY := U16;
        C.UseX := Bool;
        C.UseY := Bool;
        Skip(2);
        C.Offset := U16;
        Skip(2 + 4);
        P.MoveScenes[I].Devices[J].Channels := P.MoveScenes[I].Devices[J].Channels + [C];
        SkipList(276); // Szenen an einer Position
      end;
    end;
  end;

  Section('Befehle');
  SetLength(P.CommandScenes, Count(552));
  for I := 0 to High(P.CommandScenes) do
  begin
    P.CommandScenes[I].Item.Id := Guid;
    P.CommandScenes[I].Command.Kind := Guid;
    P.CommandScenes[I].Item.Name := Text;
    P.CommandScenes[I].Item.Description := Text;
    Skip(8 + 1);
    P.CommandScenes[I].Item.Category := Text;
    Args(P.CommandScenes[I].Command);
  end;

  Section('Kombinationsszenen');
  SetLength(P.Combinations, Count(528));
  for I := 0 to High(P.Combinations) do
  begin
    P.Combinations[I].Item := Head;
    P.Combinations[I].Item.Category := Text;
    M := Count(17);
    for J := 0 to M - 1 do
    begin
      P.Combinations[I].Ids := P.Combinations[I].Ids + [Guid];
      P.Combinations[I].Stops := P.Combinations[I].Stops + [Bool];
    end;
  end;

  Section('Szenenabläufe');
  N := Count(35);
  for I := 0 to N - 1 do
  begin
    Skip(31);
    SkipList(16);
  end;
end;

procedure TLegacyReader.ReadSettings;
var
  I, N: Integer;
begin
  Section('Timeline');
  N := Count(256);
  for I := 0 to N - 1 do
  begin
    Skip(256);
    SkipList(LegacyChannels);
    Skip(LegacyChannels + 2 + 2 + 1 + 2 + 1 + 1);
  end;
  Section('Skripttimer');
  SkipList(1 + 256 + 256 + 11 + 9 + 1 + 256 + 1 + 16 + 7);
  Section('Tastenkürzel');
  N := Count(16);
  for I := 0 to N - 1 do
  begin
    Skip(16 + 1 + 2 + 3 + 4);
    Command(False, False);
  end;
  Section('Nebelmaschine');
  Skip(16396);
end;

function TLegacyReader.Slots(IsGobo: Boolean): TArray<TLegacySlot>;
var
  I: Integer;
begin
  SetLength(Result, Count(4));
  for I := 0 to High(Result) do
  begin
    if IsGobo then
      Result[I].Image := Text
    else
      Result[I].Color := I32;
    Result[I].ValueFrom := U8;
    Result[I].ValueTo := U8;
    Result[I].Name := Text;
    if IsGobo then
      SkipList(260); // ähnliche Gobos
  end;
end;

function TLegacyReader.Rotation(NoMinFirst: Boolean): TLegacyRotation;
begin
  if NoMinFirst then
    Result.Off := U8;
  Result.LeftMin := U8;
  Result.LeftMax := U8;
  if not NoMinFirst then
    Result.Off := U8;
  Result.RightMin := U8;
  Result.RightMax := U8;
  Result.Channel := Text;
end;

procedure TLegacyReader.ReadDevices(P: TLegacyProject);
var
  I, J, K, N: Integer;
  D: TLegacyDevice;
begin
  Section('Geräte');
  SetLength(P.Devices, Count(1300));
  for I := 0 to High(P.Devices) do
  begin
    D := Default(TLegacyDevice);
    D.Item.Id := Guid;
    D.Item.Name := Text;
    D.DeviceFile := Text;
    D.Item.Description := Text;
    D.Vendor := Text;
    D.Image := Text;
    D.Address := U16;
    Skip(1);
    D.InvertPan := Bool;
    D.InvertTilt := Bool;
    D.Calibration := U8;
    SetLength(D.Calibrations, Count(288));
    for J := 0 to High(D.Calibrations) do
    begin
      D.Calibrations[J].Name := Text;
      for K := 0 to 3 do
      begin
        D.Calibrations[J].X[K] := I32;
        D.Calibrations[J].Y[K] := I32;
      end;
    end;
    D.OnStage := Bool;
    Skip(4);
    D.PictureSize := U8;
    D.Angle := U16;
    Skip(3);
    N := Count(12);
    for J := 0 to N - 1 do
    begin
      D.Y := D.Y + [I32];
      D.X := D.X + [I32];
      D.Bank := D.Bank + [I32];
    end;
    Skip(9 + 5 + 5); // weitere Merkmale, sie folgen aus den Kanälen
    D.Colors := Slots(False);
    Skip(1);
    D.AutoColor := Bool;
    D.Colors2 := Slots(False);
    D.Gobos := Slots(True);
    D.Gobos2 := Slots(True);
    D.ShutterOpen := U8;
    D.ShutterClosed := U8;
    D.ShutterChannel := Text;
    D.StrobeOff := U8;
    D.StrobeMin := U8;
    D.StrobeMax := U8;
    D.StrobeChannel := Text;
    D.DimmerOff := U8;
    D.DimmerMax := U8;
    Skip(2); // Nebel
    D.Gobo1Rot := Rotation;
    D.Gobo2Rot := Rotation;
    D.PrismOff := U8;
    D.PrismOn := U8;
    D.PrismRot := Rotation(True);
    D.IrisClosed := U8;
    D.IrisOpen := U8;
    D.IrisMin := U8;
    D.IrisMax := U8;
    Skip(1 + 1 + 4 + 1 + 1 + 4 + 1); // Leistung
    D.MatrixLevel := U8;
    D.MatrixMain := Guid;
    D.MatrixOrder := U8;
    D.MatrixX := U8;
    D.MatrixY := U8;
    Skip(2);
    SetLength(D.Channels, Count(517));
    for J := 0 to High(D.Channels) do
    begin
      D.Channels[J].MinValue := U8;
      D.Channels[J].MaxValue := U8;
      D.Channels[J].Kind := Text.ToLower;
      D.Channels[J].Name := Text;
      D.Channels[J].Fade := Bool;
      D.Channels[J].Curve := U8;
      Skip(1);
    end;
    P.Devices[I] := D;
  end;
end;

procedure TLegacyReader.ReadPresets(P: TLegacyProject);

  procedure Properties(var R: TLegacyPreset);
  var
    PanHigh, TiltHigh: Integer;
  begin
    R.Color := I32;
    R.Shutter := U8;
    R.Dimmer := I32;
    R.Iris := I32;
    R.Focus := I32;
    R.PrismRot := U8;
    R.Prism := U8;
    R.Strobe := I32;
    PanHigh := U8;
    TiltHigh := U8;
    R.Pan := PanHigh shl 8 or U8;
    R.Tilt := TiltHigh shl 8 or U8;
    R.Gobo := Text;
    Skip(2);
  end;

var
  I, J, N: Integer;
  R: TLegacyPreset;
begin
  if FSection = 'Geräte' then
  begin
    Section('Presets');
    N := Count(784);
    for I := 0 to N - 1 do
    begin
      R := Default(TLegacyPreset);
      R.Item := Head;
      R.Item.Category := Text;
      for J := 1 to Count(258) do
      begin
        R.Kinds := R.Kinds + [Text.ToLower];
        R.Values := R.Values + [U8];
        if not Bool then
          R.Kinds[High(R.Kinds)] := '';
      end;
      R.NewForm := Bool;
      Properties(R);
      P.Presets := P.Presets + [R];
    end;
    Exit;
  end;
  Section('Preset-Szenen');
  N := Count(784);
  for I := 0 to N - 1 do
  begin
    R := Default(TLegacyPreset);
    R.Item := Head;
    R.Item.Category := Text;
    R.DeviceIds := Guids;
    R.NewForm := True;
    Properties(R);
    P.Presets := P.Presets + [R];
  end;
end;

procedure TLegacyReader.ReadDeviceScenes(P: TLegacyProject);
var
  I, J, K, N: Integer;
  Active, Values, Random, RandomValue: TBytes;
  Delays, Fades: TArray<Integer>;
  V: TLegacyValue;

  function ByteList: TBytes;
  begin
    SetLength(Result, Count);
    if Result <> nil then
      Take(Result[0], Length(Result));
  end;

  function At(const L: TBytes; Index: Integer): Byte;
  begin
    if Index < Length(L) then
      Result := L[Index]
    else
      Result := 0;
  end;

begin
  Section('Geräteszenen');
  SetLength(P.DeviceScenes, Count(784));
  for I := 0 to High(P.DeviceScenes) do
  begin
    P.DeviceScenes[I].Item := Head;
    P.DeviceScenes[I].FadeMs := I32;
    P.DeviceScenes[I].Item.Category := Text;
    SetLength(P.DeviceScenes[I].Look.Devices, Count(40));
    for J := 0 to High(P.DeviceScenes[I].Look.Devices) do
    begin
      P.DeviceScenes[I].Look.Devices[J].Id := Guid;
      Active := ByteList;
      Values := ByteList;
      Random := ByteList;
      RandomValue := ByteList;
      Delays := Numbers;
      Fades := Numbers;
      for K := 0 to High(Values) do
        if (At(Active, K) <> 0) or (At(Random, K) <> 0) then
        begin
          V := Default(TLegacyValue);
          V.Channel := K;
          V.Value := Values[K];
          V.Random := At(RandomValue, K) <> 0;
          if K < Length(Delays) then
            V.DelayMs := Delays[K];
          V.FadeMs := -1;
          if K < Length(Fades) then
            V.FadeMs := Fades[K];
          P.DeviceScenes[I].Look.Devices[J].Values := P.DeviceScenes[I].Look.Devices[J].Values + [V];
        end;
    end;
    N := Count(16);
    for J := 0 to N - 1 do
    begin
      P.DeviceScenes[I].Look.Commands := P.DeviceScenes[I].Look.Commands + [Command];
      InlineValues;
    end;
  end;

  Section('Gerätegruppen');
  SetLength(P.Groups, Count(529));
  for I := 0 to High(P.Groups) do
  begin
    Skip(1);
    P.Groups[I].Item := Head;
    N := Count(21);
    for J := 0 to N - 1 do
    begin
      P.Groups[I].DeviceIds := P.Groups[I].DeviceIds + [Guid];
      Skip(1 + 4);
    end;
    Skip(16 + 1 + 1 + 4 + 4);
  end;

  Section('Softpatch');
  for K := 1 to 2 do
  begin
    N := Count(6);
    for I := 0 to N - 1 do
    begin
      Skip(2);
      SkipList(2);
    end;
  end;
end;

procedure TLegacyReader.ReadSequences(P: TLegacyProject);
var
  I, K: Integer;
  S: TLegacySequence;
begin
  Section('Effektsequenzer');
  SetLength(P.Sequences, Count(550));
  for I := 0 to High(P.Sequences) do
  begin
    S := Default(TLegacySequence);
    S.Item := Head;
    Skip(2);
    S.Loops := I32;
    S.Mode := U8;
    S.Endless := Bool;
    S.Level := U8;
    S.Speed := I32;
    Skip(2);
    S.StartScene := Guid;
    S.StopScene := Guid;
    SetLength(S.Steps, Count(500));
    for K := 0 to High(S.Steps) do
    begin
      S.Steps[K].Ids := Guids;
      S.Steps[K].Kind := U8;
      S.Steps[K].Name := Text;
      Skip(256);
      S.Steps[K].FadeMs := I32;
      S.Steps[K].WaitMs := I32;
      S.Steps[K].Beats := U16;
      S.Steps[K].StopLast := Bool;
      S.Steps[K].Look := Look;
      S.Steps[K].Timed := Bool;
    end;
    P.Sequences[I] := S;
  end;
  SkipList(256);
end;

procedure TLegacyReader.ReadStage(P: TLegacyProject);
var
  I, J: Integer;
  B: TLegacyButton;
begin
  Section('Bühnenansicht');
  Skip(256);
  P.StageWidth := I32;
  P.StageHeight := I32;
  Skip(4);
  SkipList(31 + 256);
  SkipList(2 + 4 + 256 + 1 + 2 + 3 + 12);
  Section('Submaster');
  SkipList(LegacyChannels + 31);
  Section('Desktop');
  for I := 1 to 9 do
  begin
    Skip(31 + 8);
    SkipList(9);
  end;
  Section('Joystick');
  for I := 0 to 43 do
  begin
    Skip(16 + 3 + 2 + 2 + 4 + 1);
    Command(False, False);
  end;
  Section('Kontrollpanel');
  Skip(193780);
  P.PanelRows := I32;
  P.PanelColumns := I32;
  if not InRange(P.PanelRows, 0, 100) or not InRange(P.PanelColumns, 0, 100) then
    Skip(-1);
  for I := 0 to P.PanelRows - 1 do
    for J := 0 to P.PanelColumns - 1 do
    begin
      B.Row := I;
      B.Column := J;
      B.Id := Guid;
      B.Name := Text(30);
      B.Color := I32;
      B.Kind := I32;
      Skip(2 + 256);
      P.Buttons := P.Buttons + [B];
    end;
end;

procedure TLegacyReader.ReadInputs(P: TLegacyProject);
var
  I, N: Integer;
begin
  Section('MIDI');
  SetLength(P.Midi, Count(500));
  for I := 0 to High(P.Midi) do
  begin
    Skip(16);
    P.Midi[I].Status := U8;
    P.Midi[I].Data1 := U8;
    P.Midi[I].Data2 := U8;
    P.Midi[I].Command := Command(False);
    Skip(2);
  end;
  Section('Data-In');
  N := Count(500);
  for I := 0 to N - 1 do
  begin
    Skip(16 + 2 + 2);
    Command(False);
  end;
  Section('Leistung');
  Skip(20 + 1);
  SkipList(2 + 1 + 2 + 1);
  Skip(12 * 4);
end;

procedure TLegacyReader.ReadLists(P: TLegacyProject);
var
  I, J, K, L, N: Integer;
  F: TLegacyFader;
  V: TLegacyValue;
  Active: Boolean;
begin
  Section('Automatikszenen');
  SetLength(P.ColorScenes, Count(530));
  for I := 0 to High(P.ColorScenes) do
  begin
    P.ColorScenes[I].Item := Head;
    P.ColorScenes[I].FadeMs := I32;
    P.ColorScenes[I].R := U8;
    P.ColorScenes[I].G := U8;
    P.ColorScenes[I].B := U8;
    P.ColorScenes[I].A := -1;
    P.ColorScenes[I].W := -1;
    if FVersion >= 483 then
    begin
      P.ColorScenes[I].A := I32;
      P.ColorScenes[I].W := I32;
    end;
    Skip(1);
    P.ColorScenes[I].Level := U8;
    P.ColorScenes[I].Item.Category := Text;
  end;
  Skip(256); // Textbuch
  SkipList(3);

  Section('Submaster');
  SetLength(P.FaderBanks, Count(256));
  for I := 0 to High(P.FaderBanks) do
  begin
    P.FaderBanks[I].Name := Text;
    for J := 1 to 16 do
    begin
      F := Default(TLegacyFader);
      F.Name := Text(30);
      F.UseScene := Bool;
      F.SceneId := Guid;
      SetLength(F.Devices, Count(20));
      for K := 0 to High(F.Devices) do
      begin
        F.Devices[K].Id := Guid;
        N := Count(6);
        for L := 0 to N - 1 do
        begin
          V := Default(TLegacyValue);
          V.Channel := L;
          V.FadeMs := -1;
          Active := Bool;
          V.Value := U8;
          V.DelayMs := I32;
          if Active then
            F.Devices[K].Values := F.Devices[K].Values + [V];
        end;
      end;
      F.UseCommand := Bool;
      F.Command := Command(True, False);
      P.FaderBanks[I].Faders := P.FaderBanks[I].Faders + [F];
    end;
  end;

  Section('Cueliste');
  SetLength(P.CueLists, Count(256));
  for I := 0 to High(P.CueLists) do
  begin
    P.CueLists[I].Name := Text;
    SetLength(P.CueLists[I].Cues, Count(280));
    for J := 0 to High(P.CueLists[I].Cues) do
    begin
      P.CueLists[I].Cues[J].Id := Guid;
      P.CueLists[I].Cues[J].Text := Text(Count - 1);
      Skip(1);
      P.CueLists[I].Cues[J].UseFade := Bool;
      P.CueLists[I].Cues[J].FadeMs := I32;
      P.CueLists[I].Cues[J].LiveMs := I32;
      P.CueLists[I].Cues[J].StopAfter := Bool;
    end;
  end;

  Section('Timecodeplayer');
  SetLength(P.TimeLists, Count(256));
  for I := 0 to High(P.TimeLists) do
  begin
    P.TimeLists[I].Name := Text;
    SetLength(P.TimeLists[I].Entries, Count(21));
    for J := 0 to High(P.TimeLists[I].Entries) do
    begin
      P.TimeLists[I].Entries[J].Id := Guid;
      P.TimeLists[I].Entries[J].Seconds := I32;
      P.TimeLists[I].Entries[J].Frame := U8;
    end;
  end;

  Section('Fernbedienung');
  SkipList(16 + 3 * 256);
end;

procedure TLegacyReader.ReadRest(P: TLegacyProject);
var
  I, J, N, M: Integer;
  Item: TLegacyItem;
  K: TLegacyNode;
begin
  Section('Mediacenter');
  N := Count(1100);
  for I := 0 to N - 1 do
  begin
    Item := Head;
    Skip(33 + 4 + 2 + 4 + 4 + 256);
    Item.Category := Text;
    P.OtherScenes := P.OtherScenes + [Item];
  end;
  Section('Pluginszenen');
  N := Count(528);
  for I := 0 to N - 1 do
  begin
    Item := Default(TLegacyItem);
    Item.Id := Guid;
    Item.Name := Text;
    Item.Category := Text;
    P.OtherScenes := P.OtherScenes + [Item];
  end;
  Section('Takterkennung');
  Skip(32 * (1 + 2 + 10));
  Skip(1 + 2 + 1 + 1 + 16 + 16 + 4);
  if FVersion >= 484 then
    Skip(1 + 2);

  Section('Geräteauswahl');
  SetLength(P.Selections, Count(260));
  for I := 0 to High(P.Selections) do
  begin
    N := Count(16);
    P.Selections[I].Item.Name := Text;
    for J := 1 to N do
      P.Selections[I].DeviceIds := P.Selections[I].DeviceIds + [Guid];
  end;
  Section('Ambilight');
  N := Count(4);
  for I := 0 to N - 1 do
    SkipList(16);
  Section('Partymodul');
  SkipList(16);
  SkipList(256 + 3 + 6 + 5 + 5 + 2 + 5 + 4);

  ReadPresets(P);

  Section('Knotensteuerung');
  SetLength(P.NodeSets, Count(292));
  for I := 0 to High(P.NodeSets) do
  begin
    P.NodeSets[I].Item.Id := Guid;
    P.NodeSets[I].Item.Name := Text;
    P.NodeSets[I].Stretching := I32;
    Skip(4);
    P.NodeSets[I].FadeMs := I32;
    Skip(4);
    P.NodeSets[I].Zoom := I32;
    N := Count(288);
    for J := 0 to N - 1 do
    begin
      Skip(16);
      K.Name := Text;
      K.X := U16;
      K.Y := U16;
      Skip(2);
      K.R := U8;
      K.G := U8;
      K.B := U8;
      K.A := U8;
      K.W := U8;
      K.Dimmer := U8;
      Skip(1);
      K.UseA := Bool;
      K.UseW := Bool;
      K.UseDimmer := Bool;
      P.NodeSets[I].Nodes := P.NodeSets[I].Nodes + [K];
    end;
  end;

  if FVersion >= 485 then
  begin
    Section('X-Touch');
    SkipList(16);
    if FVersion >= 490 then
    begin
      N := Count(18);
      for I := 1 to N * 18 do
        Command(False, False);
    end;
  end;
  if FVersion >= 491 then
  begin
    Section('Skripte');
    N := Count(784);
    for I := 0 to N - 1 do
    begin
      Item := Head;
      Item.Category := Text;
      SkipList(1);
      P.OtherScenes := P.OtherScenes + [Item];
    end;
    Section('Stream Deck');
    M := Count(68);
    for I := 0 to M - 1 do
    begin
      Skip(65 + 3);
      for J := 0 to 31 do
      begin
        Skip(1 + 8 + 16 + 2 + 1 + 4);
        Command(False, False);
      end;
    end;
  end;
end;

procedure TLegacyReader.Run(P: TLegacyProject);
begin
  Section('Kopf');
  FVersion := StrToIntDef(Text, 0);
  P.Version := FVersion;
  if FVersion < LegacyMinVersion then
    raise EPCDError.Create(Tr('Dieses Projekt stammt aus einer älteren Version von PC_DIMMER. Bitte öffne ' +
      'und speichere es einmal mit PC_DIMMER 4.9, danach lässt es sich übernehmen.'));
  if FVersion > LegacyMaxVersion then
    raise EPCDError.CreateFmt(Tr('Das Projektformat %d ist nicht bekannt.'), [FVersion]);
  Skip(256 + 256 + 4 + 4);
  P.Title := Text;
  Skip(256);
  P.Author := Text;
  Skip(256);
  ReadAudio(P);
  ReadScenes(P);
  ReadSettings;
  ReadDevices(P);
  ReadPresets(P);
  ReadDeviceScenes(P);
  ReadSequences(P);
  ReadStage(P);
  ReadInputs(P);
  ReadLists(P);
  ReadRest(P);
  // Zwischenversionen vor 4.91 haben am Ende schon Teile des neueren Formats
  if (FVersion = LegacyMaxVersion) and (FPos <> Length(FData)) then
  begin
    Section('Ende');
    Skip(-1);
  end;
end;

{ TLegacyProject }

constructor TLegacyProject.Create;
begin
  inherited;
  Files := TDictionary<string, TBytes>.Create;
end;

destructor TLegacyProject.Destroy;
begin
  Files.Free;
  inherited;
end;

procedure TLegacyProject.LoadFromBytes(const Bytes: TBytes);
var
  R: TLegacyReader;
begin
  R := TLegacyReader.Create;
  try
    R.FData := Bytes;
    R.Run(Self);
  finally
    R.Free;
  end;
end;

procedure TLegacyProject.LoadFromFile(const FileName: string);
var
  R: TLegacyReader;
  Name, Core: string;
  Size, Packed_: Integer;
  Data: TBytes;
  Source: TBytesStream;
  Z: TZDecompressionStream;
  Total: Int64;

  function ShortText: string;
  var
    E: TEncoding;
    N: Integer;
  begin
    N := R.U8;
    R.Skip(N);
    E := TEncoding.GetEncoding(1252);
    try
      Result := E.GetString(R.FData, R.FPos - N, N);
    finally
      E.Free;
    end;
  end;

begin
  Data := TFile.ReadAllBytes(FileName);
  // Die automatische Sicherung ist der nackte Kern: Textlänge 3, dann z. B. "491"
  if (Length(Data) > 256) and (Data[0] = 3) and CharInSet(Char(Data[1]), ['3' .. '9']) and
    CharInSet(Char(Data[2]), ['0' .. '9']) and CharInSet(Char(Data[3]), ['0' .. '9']) then
  begin
    LoadFromBytes(Data);
    Exit;
  end;
  Core := '';
  Total := 0;
  R := TLegacyReader.Create;
  try
    R.FData := Data;
    R.Section('Archiv');
    while R.FPos < Length(R.FData) do
    begin
      Name := ShortText;
      Name := Name + ShortText;
      Size := R.I32;
      Packed_ := R.I32;
      R.Skip(Packed_);
      Inc(Total, Max(0, Size));
      if (Size < 0) or (Name = '') or (Total > MaxUnpacked) then
        R.Skip(-1);
      SetLength(Data, Size);
      if Size > 0 then
      begin
        Source := TBytesStream.Create(Copy(R.FData, R.FPos - Packed_, Packed_));
        try
          Z := TZDecompressionStream.Create(Source);
          try
            try
              Z.ReadBuffer(Data[0], Size);
            except
              on Exception do
                raise EPCDError.CreateFmt(Tr('Die Datei "%s" im Projekt ist beschädigt.'), [Name]);
            end;
          finally
            Z.Free;
          end;
        finally
          Source.Free;
        end;
      end;
      if SameText(Name, 'Projekt') then
        Core := Name;
      Files.AddOrSetValue(Name, Copy(Data));
    end;
  finally
    R.Free;
  end;
  if Core = '' then
    raise EPCDError.Create(Tr('Das ist keine Projektdatei von PC_DIMMER 4.'));
  Data := Files[Core];
  Files.Remove(Core);
  LoadFromBytes(Data);
end;

end.
