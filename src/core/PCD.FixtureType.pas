unit PCD.FixtureType;

{ Gerätetyp: beschreibt, welche Kanäle ein Gerät hat und was sie bedeuten.
  Liest die bisherigen .pcddevc-Dateien. Das Bedienskript darin wird nicht mehr
  gebraucht, die Bedienelemente ergeben sich aus den Kanaltypen. }

interface

uses
  System.SysUtils, System.JSON, System.Generics.Collections, PCD.Types;

type
  /// Was ein Gerät in einem Abschnitt eines Kanals tut
  TRangeFunction = (rfNone, rfLevel, rfSlot, rfOpen, rfClosed, rfStrobe, rfRandomStrobe, rfPulse,
    rfRotateLeft, rfStop, rfRotateRight, rfShake, rfProgram, rfSound, rfReset);
  TRangeFunctions = set of TRangeFunction;

const
  RangeFunctionKeys: array [TRangeFunction] of string = ('none', 'level', 'slot', 'open', 'closed',
    'strobe', 'randomStrobe', 'pulse', 'left', 'stop', 'right', 'shake', 'program', 'sound', 'reset');
  RangeFunctionNames: array [TRangeFunction] of string = ('Ohne Funktion', 'Regelbereich', 'Auswahl',
    'Offen', 'Geschlossen', 'Strobe', 'Strobe zufällig', 'Strobe pulsierend', 'Dreht links', 'Stopp',
    'Dreht rechts', 'Shake', 'Programm', 'Musiksteuerung', 'Reset');
  /// Innerhalb des Bereichs ändert sich etwas (Helligkeit, Geschwindigkeit)
  VariableFunctions: TRangeFunctions = [rfLevel, rfStrobe, rfRandomStrobe, rfPulse, rfRotateLeft,
    rfRotateRight, rfShake, rfProgram, rfSound];
  /// Erscheinen im Bedienfeld als Tasten, die übrigen als Regler
  TileFunctions: TRangeFunctions = [rfSlot, rfOpen, rfClosed, rfRandomStrobe, rfPulse, rfShake,
    rfProgram, rfSound, rfReset];

  ChannelKindNames: array [TChannelKind] of string = ('Sonstiges', 'Dimmer', 'Shutter / Strobe', 'Rot', 'Grün',
    'Blau', 'Weiß', 'Amber', 'UV', 'Cyan', 'Magenta', 'Gelb', 'Pan', 'Tilt', 'Farbrad', 'Farbrad 2',
    'Gobo', 'Gobo 2', 'Gobo-Drehung', 'Gobo-Drehung 2', 'Prisma', 'Prisma-Drehung', 'Iris', 'Fokus',
    'Zoom', 'Frost', 'Geschwindigkeit', 'Nebel');

  /// Bei diesen Kanälen steht der Wert im Programm immer für 0 bis 100 % des
  /// Regelbereichs. Weitere Funktionen desselben Kanals bekommen einen eigenen Wert.
  ScaledKinds: TChannelKinds = [ckDimmer, ckRed, ckGreen, ckBlue, ckWhite, ckAmber, ckUV, ckCyan,
    ckMagenta, ckYellow];
  /// Anhang am Kanalschlüssel für diesen eigenen Wert (0 = Regelbereich gilt)
  ExtraSuffix = '.extra';
  DeviceFileExt = '.pcd6dev';

type
  /// Abschnitt eines Kanals, z. B. Strobe, eine Farbe des Farbrads oder ein Gobo
  TFixtureRange = record
    Func: TRangeFunction;
    Name: string;
    ValueFrom, ValueTo: Byte;
    Reversed: Boolean; // am Anfang des Bereichs hell bzw. schnell statt am Ende
    Color: Integer;    // $RRGGBB oder -1
    Image: string;
    class function Create(AFunc: TRangeFunction; AFrom, ATo: Integer; const AName: string = ''): TFixtureRange; static;
    /// Kanalwerte und Stufen jeweils 0..1
    function Contains(Value: Double): Boolean;
    function Middle: Double;
    function ValueAt(Level: Double): Double;
    function LevelOf(Value: Double): Double;
    function Title: string;
  end;

  TFixtureChannel = class
  public
    Name: string;
    Kind: TChannelKind;
    /// Schlüssel für Szenen; innerhalb des Typs eindeutig, z. B. "r" oder "generic#2"
    Key: string;
    /// Schlüssel vor dem Bearbeiten, damit Szenen ihre Werte behalten (nicht gespeichert)
    OldKey: string;
    Offset: Integer;     // 0-basiert
    FineOffset: Integer; // -1 = 8 Bit
    Default: Double;     // 0..1, bei ScaledKinds Anteil des Regelbereichs
    MinValue, MaxValue: Double;
    Fade: Boolean;
    /// Leer = der ganze Kanal ist ein Regelbereich
    Ranges: TArray<TFixtureRange>;
    constructor Create;
    function RangeAt(Value: Double): Integer;
    function Find(Func: TRangeFunction): Integer;
    /// Regelbereich eines Kanals aus ScaledKinds, sonst -1
    function MainRange: Integer;
    /// Neben dem Regelbereich gibt es weitere Funktionen
    function HasExtra: Boolean;
    /// Wert zum Anwählen eines Bereichs; bevorzugt die Grundstellung
    function SelectValue(Index: Integer): Double;
    function Title: string;
  end;

  TFunctionStyle = (fsPlain, fsTiles, fsLevel, fsStrobe, fsRotation, fsTempo);

  /// Bedienbare Funktion eines Geräts, unabhängig davon, auf welchem Kanal und in
  /// welchen Bereichen sie liegt. Werte 0..1:
  ///   fsStrobe 0 = aus, 1 = schnell;  fsRotation 0 = links schnell, 0,5 = Stopp, 1 = rechts schnell
  ///   fsTempo wirkt im gerade gewählten Bereich;  fsTiles Kanalwert wie in Szenen
  TFixtureFunction = record
    Id, Title: string;
    Style: TFunctionStyle;
    Channel: TFixtureChannel;
    ParamKey: string; // Kanalschlüssel, unter dem der Wert gespeichert wird
    Range: Integer;
    function ToParam(Value, Current: Double): Double;
    function FromParam(Param: Double): Double;
    /// Auswahlmöglichkeiten bei fsTiles
    function Tiles: TArray<TFixtureRange>;
  end;

  TFixtureType = class
  private
    FChannels: TObjectList<TFixtureChannel>;
    procedure PairFineChannels(const RawTypes: TArray<string>; const Init: TArray<Integer>);
    procedure MoveOffsets(const Map: TFunc<Integer, Integer>);
  public
    Key: string; // eindeutiger Name, normalerweise der Dateiname ohne Endung
    Name, Vendor, Author, Description, Image: string;
    /// DMX-Kanäle je Zelle
    ChannelCount: Integer;
    /// Matrixgeräte: Kanäle wiederholen sich je Zelle
    CellsX, CellsY, CellOrder: Integer;
    /// Datei, aus der der Typ stammt (nur in der Bibliothek)
    FileName: string;
    /// Aus einem Projekt geladen, das noch keine Bereiche kannte
    WithoutRanges: Boolean;
    constructor Create;
    destructor Destroy; override;

    procedure LoadFromPcddevc(const Bytes: TBytes; const AKey: string);
    /// Bisherige Gerätedatei (.pcddevc) oder Gerätedatei der Version 6
    class function CreateFromFile(const FileName: string): TFixtureType;
    procedure SaveToFile(const AFileName: string);
    function Clone: TFixtureType;

    function ToJson: TJSONObject;
    procedure FromJson(O: TJSONObject);

    function CellCount: Integer;
    /// Belegte DMX-Adressen insgesamt
    function Footprint: Integer;
    function FindKind(Kind: TChannelKind): TFixtureChannel;
    function Has(Kind: TChannelKind): Boolean;
    /// Farbmischung ohne eigenen Dimmerkanal: Der Kernel ergänzt einen virtuellen Dimmer
    function NeedsVirtualDimmer: Boolean;

    function ChannelFunctions(C: TFixtureChannel): TArray<TFixtureFunction>;
    function FindFunction(const Id: string; out F: TFixtureFunction): Boolean;

    { Bearbeiten im Geräteeditor }
    /// Sortiert nach DMX-Kanal und vergibt die Schlüssel neu
    procedure AssignKeys;
    /// Kanal, der auf diesem Platz liegt; Fine = als Feinkanal
    function ChannelAt(Offset: Integer; out Fine: Boolean): TFixtureChannel;
    /// Fügt einen leeren Platz ein
    procedure InsertOffset(Offset: Integer);
    procedure DeleteOffset(Offset: Integer);
    procedure SwapOffsets(A, B: Integer);
    /// Fehler verhindern das Speichern, Warnungen sind Hinweise
    procedure Check(Messages: TMessageList);
    property Channels: TObjectList<TFixtureChannel> read FChannels;
  end;

/// Dateiname eines Gerätebilds. Früher stand die Bildgröße als Ordner davor ("64 x 64\par.png").
function ImageName(const Image: string): string;

implementation

uses
  PCD.Lang, System.IOUtils, System.Math, System.Generics.Defaults, PCD.Xml, PCD.Json;

function RangeFunctionFromKey(const Key: string): TRangeFunction;
begin
  for Result := Low(TRangeFunction) to High(TRangeFunction) do
    if SameText(Key, RangeFunctionKeys[Result]) then
      Exit;
  Result := rfNone;
end;

{ TFixtureRange }

class function TFixtureRange.Create(AFunc: TRangeFunction; AFrom, ATo: Integer;
  const AName: string): TFixtureRange;
begin
  Result.Func := AFunc;
  Result.Name := AName;
  Result.ValueFrom := EnsureRange(AFrom, 0, 255);
  Result.ValueTo := EnsureRange(ATo, Result.ValueFrom, 255);
  Result.Reversed := False;
  Result.Color := -1;
  Result.Image := '';
end;

function ImageName(const Image: string): string;
begin
  Result := Image.Substring(Image.LastIndexOfAny(['\', '/']) + 1);
end;

function TFixtureRange.Contains(Value: Double): Boolean;
begin
  Result := (Value * 255 >= ValueFrom - 0.5) and (Value * 255 < ValueTo + 0.5);
end;

function TFixtureRange.Middle: Double;
begin
  Result := ByteToValue((ValueFrom + ValueTo) div 2);
end;

function TFixtureRange.ValueAt(Level: Double): Double;
begin
  Level := Clamp01(Level);
  if Reversed then
    Level := 1 - Level;
  Result := (ValueFrom + Level * (ValueTo - ValueFrom)) / 255;
end;

function TFixtureRange.LevelOf(Value: Double): Double;
begin
  if ValueTo = ValueFrom then
    Exit(1);
  Result := Clamp01((Value * 255 - ValueFrom) / (ValueTo - ValueFrom));
  if Reversed then
    Result := 1 - Result;
end;

function TFixtureRange.Title: string;
begin
  // Übersetzt auch gängige Namen aus deutschen Gerätedateien ("Rot", "Offen")
  Result := Tr(Name);
  if Result = '' then
    Result := Tr(RangeFunctionNames[Func]);
end;

{ TFixtureChannel }

constructor TFixtureChannel.Create;
begin
  inherited;
  FineOffset := -1;
  MaxValue := 1;
  Fade := True;
end;

function TFixtureChannel.RangeAt(Value: Double): Integer;
begin
  for Result := 0 to High(Ranges) do
    if Ranges[Result].Contains(Value) then
      Exit;
  Result := -1;
end;

function TFixtureChannel.Find(Func: TRangeFunction): Integer;
begin
  for Result := 0 to High(Ranges) do
    if Ranges[Result].Func = Func then
      Exit;
  Result := -1;
end;

function TFixtureChannel.MainRange: Integer;
begin
  Result := -1;
  if Kind in ScaledKinds then
    Result := Find(rfLevel);
end;

function TFixtureChannel.HasExtra: Boolean;
var
  R: TFixtureRange;
begin
  if MainRange >= 0 then
    for R in Ranges do
      if not(R.Func in [rfNone, rfLevel, rfClosed]) then
        Exit(True);
  Result := False;
end;

function TFixtureChannel.SelectValue(Index: Integer): Double;
begin
  if not(Kind in ScaledKinds) and Ranges[Index].Contains(Default) then
    Result := Default
  else
    Result := Ranges[Index].Middle;
end;

function TFixtureChannel.Title: string;
begin
  Result := Tr(ChannelKindNames[Kind]);
  if (Kind = ckGeneric) and (Name <> '') then
    Result := Tr(Name);
end;

{ TFixtureFunction }

function TFixtureFunction.Tiles: TArray<TFixtureRange>;
var
  R: TFixtureRange;
begin
  Result := nil;
  if Channel.MainRange >= 0 then
    Result := [TFixtureRange.Create(rfNone, 0, 0, Tr('Normal'))];
  for R in Channel.Ranges do
    if (R.Func in TileFunctions) and not((Channel.MainRange >= 0) and (R.Func = rfClosed)) then
      Result := Result + [R];
end;

const
  StopZone = 0.02; // Rastpunkt in der Mitte des Drehreglers

function TFixtureFunction.ToParam(Value, Current: Double): Double;
var
  I: Integer;

  /// Ruhestellung: Stopp bzw. offen, sonst Grundstellung
  function Rest(const Funcs: array of TRangeFunction): Double;
  var
    F: TRangeFunction;
  begin
    if Channel.MainRange >= 0 then
      Exit(0);
    for F in Funcs do
      if Channel.Find(F) >= 0 then
        Exit(Channel.SelectValue(Channel.Find(F)));
    Result := Channel.Default;
    if (Channel.RangeAt(Result) >= 0) and (Channel.Ranges[Channel.RangeAt(Result)].Func in VariableFunctions) then
      Result := 0;
  end;

begin
  Value := Clamp01(Value);
  Result := Value;
  case Style of
    fsLevel: Result := Channel.Ranges[Range].ValueAt(Value);
    fsStrobe:
      if Value <= 0 then
        Result := Rest([rfOpen])
      else
        Result := Channel.Ranges[Range].ValueAt(Value);
    fsRotation:
      begin
        I := -1;
        if Value > 0.5 + StopZone then
          I := Channel.Find(rfRotateRight)
        else if Value < 0.5 - StopZone then
          I := Channel.Find(rfRotateLeft);
        if I < 0 then
          Result := Rest([rfStop, rfSlot])
        else
          Result := Channel.Ranges[I].ValueAt((Abs(Value - 0.5) - StopZone) / (0.5 - StopZone));
      end;
    fsTempo:
      begin
        I := Channel.RangeAt(Current);
        if (I >= 0) and (Channel.Ranges[I].Func in VariableFunctions * TileFunctions) then
          Result := Channel.Ranges[I].ValueAt(Value)
        else
          Result := Current;
      end;
  end;
end;

function TFixtureFunction.FromParam(Param: Double): Double;
var
  I: Integer;
begin
  Result := Param;
  I := Channel.RangeAt(Param);
  // 0 bedeutet bei einem zweiten Wert "nicht benutzt", nicht den Kanalwert 0
  if (Channel.MainRange >= 0) and (Param <= 0) then
    I := -1;
  case Style of
    fsLevel: Result := Channel.Ranges[Range].LevelOf(Param);
    fsStrobe:
      if I = Range then
        Result := Max(0.01, Channel.Ranges[I].LevelOf(Param))
      else
        Result := 0;
    fsRotation:
      begin
        Result := 0.5;
        if I >= 0 then
          case Channel.Ranges[I].Func of
            rfRotateRight: Result := 0.5 + StopZone + Channel.Ranges[I].LevelOf(Param) * (0.5 - StopZone);
            rfRotateLeft: Result := 0.5 - StopZone - Channel.Ranges[I].LevelOf(Param) * (0.5 - StopZone);
          end;
      end;
    fsTempo:
      if (I >= 0) and (Channel.Ranges[I].Func in VariableFunctions * TileFunctions) then
        Result := Channel.Ranges[I].LevelOf(Param)
      else
        Result := 0;
  end;
end;

{ --- Übernahme der bisherigen Bereichsangaben --- }

type
  /// Einzelwerte der bisherigen Gerätedateien (-1 = unbekannt)
  TOldRanges = record
    ShutterOpen, ShutterClosed: Integer;
    StrobeOff, StrobeMin, StrobeMax: Integer;
    /// Links von/bis, Stopp, Rechts von/bis
    Gobo1Rot, Gobo2Rot, PrismRot: array [0 .. 4] of Integer;
    PrismOff, PrismOn: Integer;
    IrisOpen, IrisClosed: Integer;
    DimmerOff, DimmerMax: Integer;
    StrobeOnDimmer: Boolean;
    procedure Clear;
  end;

procedure TOldRanges.Clear;
begin
  FillChar(Self, SizeOf(Self), $FF); // alles -1
  StrobeOnDimmer := False;
end;

procedure SortRanges(var List: TArray<TFixtureRange>);
begin
  TArray.Sort<TFixtureRange>(List, TComparer<TFixtureRange>.Construct(
    function(const A, B: TFixtureRange): Integer
    begin
      Result := Integer(A.ValueFrom) - B.ValueFrom;
      if Result = 0 then
        Result := Integer(A.ValueTo) - B.ValueTo;
    end));
end;

/// Macht aus einzelnen Werten überschneidungsfreie Bereiche. Genauere Angaben
/// (einzelne Werte) haben Vorrang vor ausgedehnten.
procedure ConvertRanges(T: TFixtureType; const Old: TOldRanges);

  function Free(const List: TArray<TFixtureRange>; Raw: Integer): Boolean;
  var
    R: TFixtureRange;
  begin
    for R in List do
      if InRange(Raw, R.ValueFrom, R.ValueTo) then
        Exit(False);
    Result := True;
  end;

  /// Kürzt den Bereich um schon belegte Werte
  procedure Put(var List: TArray<TFixtureRange>; Func: TRangeFunction; A, B: Integer;
    Reversed: Boolean = False; const Name: string = '');
  var
    R: TFixtureRange;
    Lo, Hi, I: Integer;
  begin
    if (A < 0) or (B < 0) or (A > 255) or (B > 255) then
      Exit;
    Lo := Min(A, B);
    Hi := Max(A, B);
    while (Lo <= Hi) and not Free(List, Lo) do
      Inc(Lo);
    while (Hi >= Lo) and not Free(List, Hi) do
      Dec(Hi);
    if Lo > Hi then
      Exit;
    // Liegt ein belegter Wert mittendrin, bleibt der größere Teil
    for I := Lo to Hi do
      if not Free(List, I) then
      begin
        if I - Lo > Hi - I then
          Hi := I - 1
        else
          Lo := I + 1;
        Put(List, Func, IfThen(A > B, Hi, Lo), IfThen(A > B, Lo, Hi), Reversed, Name);
        Exit;
      end;
    R := TFixtureRange.Create(Func, Lo, Hi, Name);
    R.Reversed := Reversed xor (A > B);
    List := List + [R];
  end;

  procedure Finish(C: TFixtureChannel; List: TArray<TFixtureRange>);
  begin
    if List = nil then
      Exit;
    SortRanges(List);
    C.Ranges := List;
    // Zwischen verschiedenen Funktionen gibt es keine sinnvollen Zwischenwerte
    if (Length(List) > 1) and not(C.Kind in ScaledKinds) then
      C.Fade := False;
  end;

  procedure Rotation(Kind: TChannelKind; const V: array of Integer);
  var
    C: TFixtureChannel;
    L: TArray<TFixtureRange>;
  begin
    C := T.FindKind(Kind);
    if (C = nil) or (C.Ranges <> nil) then
      Exit;
    L := nil;
    if (V[0] = V[1]) and (V[3] = V[4]) then
      Exit; // Vorgabewerte ohne Bedeutung
    Put(L, rfStop, V[2], V[2]);
    // Die Drehung wird zum Stopp hin langsamer, die Dateien sagen darüber nichts
    if (V[3] <> V[4]) then
      Put(L, rfRotateRight, V[3], V[4], (V[3] < V[4]) and (V[4] <= V[2]));
    if (V[0] <> V[1]) then
      Put(L, rfRotateLeft, V[0], V[1], (V[0] < V[1]) and (V[1] <= V[2]));
    Finish(C, L);
  end;

var
  C: TFixtureChannel;
  L: TArray<TFixtureRange>;
  I: Integer;
begin
  C := T.FindKind(ckShutter);
  if (C <> nil) and (C.Ranges = nil) then
  begin
    L := nil;
    if Old.ShutterOpen <> Old.ShutterClosed then
    begin
      Put(L, rfClosed, Old.ShutterClosed, Old.ShutterClosed);
      Put(L, rfOpen, Old.ShutterOpen, Old.ShutterOpen);
    end;
    if not Old.StrobeOnDimmer and (Old.StrobeMin >= 0) and (Old.StrobeMax >= 0) and
      (Old.StrobeMin <> Old.StrobeMax) then
    begin
      Put(L, rfOpen, Old.StrobeOff, Old.StrobeOff);
      Put(L, rfStrobe, Old.StrobeMin, Old.StrobeMax);
      // "Aus" gilt bis zum Beginn des Strobes, ohne Shutter auch darunter
      SortRanges(L);
      for I := 0 to High(L) do
        if L[I].Func = rfOpen then
        begin
          while (L[I].ValueTo < Old.StrobeMin) and Free(L, L[I].ValueTo + 1) do
            Inc(L[I].ValueTo);
          if Old.ShutterClosed < 0 then
            while (L[I].ValueFrom > 0) and Free(L, L[I].ValueFrom - 1) do
              Dec(L[I].ValueFrom);
        end;
    end;
    Finish(C, L);
  end;

  C := T.FindKind(ckDimmer);
  if (C <> nil) and (C.Ranges = nil) and (Old.DimmerOff >= 0) and (Old.DimmerMax >= 0) and
    (Old.DimmerOff <> Old.DimmerMax) and (Abs(Old.DimmerMax - Old.DimmerOff) < 255) then
  begin
    L := nil;
    Put(L, rfLevel, Old.DimmerOff, Old.DimmerMax);
    if Old.StrobeOnDimmer and (Old.StrobeMin <> Old.StrobeMax) then
      Put(L, rfStrobe, Old.StrobeMin, Old.StrobeMax);
    Finish(C, L);
    C.Default := L[0].LevelOf(C.Default);
  end;

  Rotation(ckGobo1Rot, Old.Gobo1Rot);
  Rotation(ckGobo2Rot, Old.Gobo2Rot);
  Rotation(ckPrismRot, Old.PrismRot);

  C := T.FindKind(ckPrism);
  if (C <> nil) and (C.Ranges = nil) and (Old.PrismOff >= 0) and (Old.PrismOn >= 0) and
    (Old.PrismOff <> Old.PrismOn) then
  begin
    L := nil;
    Put(L, rfSlot, Old.PrismOff, Old.PrismOff, False, Tr('Aus'));
    Put(L, rfSlot, Old.PrismOn, Old.PrismOn, False, Tr('An'));
    Finish(C, L);
  end;
  C := T.FindKind(ckIris);
  if (C <> nil) and (C.Ranges = nil) and (Old.IrisOpen >= 0) and (Old.IrisClosed >= 0) and
    InRange(Abs(Old.IrisOpen - Old.IrisClosed), 1, 254) then
  begin
    L := nil;
    Put(L, rfLevel, Old.IrisClosed, Old.IrisOpen);
    Finish(C, L);
  end;
end;

{ TFixtureType }

constructor TFixtureType.Create;
begin
  inherited;
  FChannels := TObjectList<TFixtureChannel>.Create(True);
  CellsX := 1;
  CellsY := 1;
  CellOrder := 1;
end;

destructor TFixtureType.Destroy;
begin
  FChannels.Free;
  inherited;
end;

function TFixtureType.CellCount: Integer;
begin
  Result := Max(1, CellsX) * Max(1, CellsY);
end;

function TFixtureType.Footprint: Integer;
begin
  Result := ChannelCount * CellCount;
end;

function TFixtureType.FindKind(Kind: TChannelKind): TFixtureChannel;
begin
  for Result in FChannels do
    if Result.Kind = Kind then
      Exit;
  Result := nil;
end;

function TFixtureType.Has(Kind: TChannelKind): Boolean;
begin
  Result := FindKind(Kind) <> nil;
end;

function TFixtureType.NeedsVirtualDimmer: Boolean;
var
  C: TFixtureChannel;
begin
  if Has(ckDimmer) then
    Exit(False);
  for C in FChannels do
    if C.Kind in AdditiveColorKinds then
      Exit(True);
  Result := False;
end;

procedure TFixtureType.AssignKeys;
var
  Counts: TDictionary<string, Integer>;
  C: TFixtureChannel;
  Base: string;
  N: Integer;
begin
  FChannels.Sort(TComparer<TFixtureChannel>.Construct(
    function(const A, B: TFixtureChannel): Integer
    begin
      Result := A.Offset - B.Offset;
    end));
  Counts := TDictionary<string, Integer>.Create;
  try
    for C in FChannels do
    begin
      Base := ChannelKindKeys[C.Kind];
      if not Counts.TryGetValue(Base, N) then
        N := 0;
      Inc(N);
      Counts.AddOrSetValue(Base, N);
      if N = 1 then
        C.Key := Base
      else
        C.Key := Base + '#' + N.ToString;
    end;
  finally
    Counts.Free;
  end;
end;

{ --- Funktionen --- }

function TFixtureType.ChannelFunctions(C: TFixtureChannel): TArray<TFixtureFunction>;
var
  Res: TArray<TFixtureFunction>;
  Param: string;

  procedure Add(const Id, Title: string; Style: TFunctionStyle; Range: Integer = -1);
  var
    F: TFixtureFunction;
  begin
    F.Id := Id;
    F.Title := Title;
    F.Style := Style;
    F.Channel := C;
    F.ParamKey := Param;
    F.Range := Range;
    Res := Res + [F];
  end;

var
  I, Tiles, Levels, Tempo: Integer;
  Base, Text: string;
begin
  Res := nil;
  Param := C.Key;
  Base := C.Title;
  if C.MainRange >= 0 then
  begin
    // Der Regelbereich selbst wird unter dem Kanalschlüssel bedient
    if not C.HasExtra then
      Exit(nil);
    Param := C.Key + ExtraSuffix;
  end;
  Tiles := 0;
  Tempo := 0;
  Levels := 0;
  for I := 0 to High(C.Ranges) do
  begin
    if C.Ranges[I].Func in TileFunctions then
      Inc(Tiles);
    if C.Ranges[I].Func in TileFunctions * VariableFunctions then
      Inc(Tempo);
    if C.Ranges[I].Func <> rfNone then
      Inc(Levels);
  end;
  if Levels = 0 then
  begin
    if not(C.Kind in ScaledKinds) then
      Add(C.Key, Base, fsPlain);
    Exit(Res);
  end;

  // "Offen" allein ist schon durch den Regler auf 0 erreichbar
  if (Tiles > 1) or ((Tiles = 1) and (Length(C.Ranges) > 1) and ((C.MainRange >= 0) or (C.Find(rfOpen) < 0))) then
    Add(C.Key + ':select', Base, fsTiles);
  if Tempo > 0 then
    Add(C.Key + ':tempo', Base + Tr(': Geschwindigkeit'), fsTempo);
  if C.Find(rfStrobe) >= 0 then
  begin
    // Geräteübergreifend derselbe Name, egal auf welchem Kanal der Strobe liegt
    Text := 'strobe';
    if (C.Kind <> ckShutter) and Has(ckShutter) and (FindKind(ckShutter).Find(rfStrobe) >= 0) then
      Text := C.Key + ':strobe';
    Add(Text, Tr('Strobe'), fsStrobe, C.Find(rfStrobe));
  end;
  if (C.Find(rfRotateLeft) >= 0) or (C.Find(rfRotateRight) >= 0) then
  begin
    Text := Base;
    if not(C.Kind in [ckGobo1Rot, ckGobo2Rot, ckPrismRot]) then
      Text := Base + Tr(' drehen');
    Add(C.Key + ':turn', Text, fsRotation);
  end;
  if C.MainRange < 0 then
  begin
    Levels := 0;
    for I := 0 to High(C.Ranges) do
      if C.Ranges[I].Func = rfLevel then
      begin
        Inc(Levels);
        Text := Base;
        if C.Ranges[I].Name <> '' then
          Text := Base + ': ' + C.Ranges[I].Name;
        Add(C.Key + ':level' + Levels.ToString, Text, fsLevel, I);
      end;
  end;
  Result := Res;
end;

function TFixtureType.FindFunction(const Id: string; out F: TFixtureFunction): Boolean;
var
  C: TFixtureChannel;
  X: TFixtureFunction;
begin
  if Id.Contains(':') or SameText(Id, 'strobe') then
    for C in FChannels do
      if C.Ranges <> nil then
        for X in ChannelFunctions(C) do
          if SameText(X.Id, Id) then
          begin
            F := X;
            Exit(True);
          end;
  Result := False;
end;

{ --- Bearbeiten --- }

function TFixtureType.ChannelAt(Offset: Integer; out Fine: Boolean): TFixtureChannel;
begin
  Fine := False;
  for Result in FChannels do
    if Result.Offset = Offset then
      Exit;
  Fine := True;
  for Result in FChannels do
    if Result.FineOffset = Offset then
      Exit;
  Fine := False;
  Result := nil;
end;

procedure TFixtureType.MoveOffsets(const Map: TFunc<Integer, Integer>);
var
  C: TFixtureChannel;
begin
  for C in FChannels do
  begin
    C.Offset := Map(C.Offset);
    if C.FineOffset >= 0 then
      C.FineOffset := Map(C.FineOffset);
  end;
end;

procedure TFixtureType.InsertOffset(Offset: Integer);
begin
  MoveOffsets(
    function(O: Integer): Integer
    begin
      Result := O + Ord(O >= Offset);
    end);
  Inc(ChannelCount);
end;

procedure TFixtureType.DeleteOffset(Offset: Integer);
var
  C: TFixtureChannel;
  Fine: Boolean;
begin
  C := ChannelAt(Offset, Fine);
  if C <> nil then
    if Fine then
      C.FineOffset := -1
    else
      FChannels.Remove(C);
  MoveOffsets(
    function(O: Integer): Integer
    begin
      Result := O - Ord(O > Offset);
    end);
  Dec(ChannelCount);
end;

procedure TFixtureType.SwapOffsets(A, B: Integer);
begin
  MoveOffsets(
    function(O: Integer): Integer
    begin
      Result := O;
      if O = A then
        Result := B
      else if O = B then
        Result := A;
    end);
end;

procedure TFixtureType.Check(Messages: TMessageList);
var
  C: TFixtureChannel;
  I, K, Next: Integer;
  Where: string;
  R: TArray<TFixtureRange>;
  F: TRangeFunctions;
  Fine: Boolean;
begin
  if Trim(Name) = '' then
    Messages.Error(Tr('Gib dem Gerät einen Namen.'));
  if FChannels.Count = 0 then
    Messages.Error(Tr('Das Gerät hat noch keine Kanäle.'));
  if Footprint > UniverseSize then
    Messages.Error(Format(Tr('Das Gerät belegt %d Kanäle, mehr als ein Universum.'), [Footprint]));
  for I := 0 to ChannelCount - 1 do
    if ChannelAt(I, Fine) = nil then
      Messages.Warning(Format(Tr('Kanal %d ist nicht belegt und bleibt immer 0.'), [I + 1]));
  for C in FChannels do
  begin
    Where := Format(Tr('Kanal %d (%s): '), [C.Offset + 1, C.Title]);
    if C.Ranges = nil then
      Continue;
    R := Copy(C.Ranges);
    SortRanges(R);
    F := [];
    Next := 0;
    for K := 0 to High(R) do
    begin
      Include(F, R[K].Func);
      if R[K].ValueFrom < Next then
        Messages.Error(Where + Format(Tr('"%s" und "%s" überschneiden sich.'), [R[K - 1].Title, R[K].Title]))
      else if R[K].ValueFrom > Next then
        Messages.Warning(Where + Format(Tr('%d bis %d ist nicht beschrieben.'), [Next, R[K].ValueFrom - 1]));
      Next := Max(Next, R[K].ValueTo + 1);
    end;
    if Next <= 255 then
      Messages.Warning(Where + Format(Tr('%d bis 255 ist nicht beschrieben.'), [Next]));
    if (C.Kind in ScaledKinds) and not(rfLevel in F) then
      Messages.Error(Where + Tr('Es fehlt ein "Regelbereich" von dunkel bis hell.'));
    if (C.Kind = ckShutter) and (rfLevel in F) and not Has(ckDimmer) then
      Messages.Warning(Where + Tr('Regelt der Kanal auch die Helligkeit? Dann wähle als Kanalart "Dimmer".'));
    if (C.Kind = ckShutter) and (rfClosed in F) and not(rfOpen in F) then
      Messages.Warning(Where + Tr('Ohne den Bereich "Offen" kann das Programm den Shutter nicht selbst öffnen.'));
  end;
end;

procedure TFixtureType.PairFineChannels(const RawTypes: TArray<string>;
  const Init: TArray<Integer>);

  function FindCoarse(Fine: TFixtureChannel): TFixtureChannel;
  var
    BaseName, BaseType, RawType: string;
  begin
    // Erst nach Typ (pan/panfine), dann nach Name (Dimmer/DimmerFine)
    RawType := RawTypes[Fine.Offset];
    if RawType.EndsWith('fine') then
    begin
      BaseType := RawType.Substring(0, RawType.Length - 4);
      for Result in FChannels do
        if (Result <> Fine) and (RawTypes[Result.Offset] = BaseType) and
          (Result.FineOffset < 0) then
          Exit;
    end;
    BaseName := Fine.Name.ToLower.Trim;
    if BaseName.EndsWith('fine') and (BaseName.Length > 4) then
    begin
      BaseName := BaseName.Substring(0, BaseName.Length - 4).TrimRight([' ', '-', '_']);
      for Result in FChannels do
        if (Result <> Fine) and (Result.Name.ToLower.Trim = BaseName) and
          (Result.FineOffset < 0) then
          Exit;
    end;
    Result := nil;
  end;

var
  I, Coarse8, Fine8: Integer;
  Fine, Coarse: TFixtureChannel;
begin
  for I := FChannels.Count - 1 downto 0 do
  begin
    Fine := FChannels[I];
    Coarse := FindCoarse(Fine);
    if Coarse = nil then
      Continue;
    Coarse.FineOffset := Fine.Offset;
    Coarse8 := Init[Coarse.Offset];
    if Coarse8 >= 0 then
    begin
      Fine8 := Init[Fine.Offset];
      if Fine8 < 0 then
        Fine8 := IfThen(Coarse8 = 255, 255, 0);
      Coarse.Default := (Coarse8 * 256 + Fine8) / 65535;
    end;
    FChannels.Delete(I);
  end;
end;

procedure TFixtureType.LoadFromPcddevc(const Bytes: TBytes; const AKey: string);
var
  Root, N, F: TXmlNode;
  C: TFixtureChannel;
  RawTypes: TArray<string>;
  Init: TArray<Integer>;
  I: Integer;
  T: string;
  Old: TOldRanges;

  function KindOf(const RawType: string): TChannelKind;
  begin
    // Der alte "virtuelle Dimmer" war ein normaler Kanal des Typs Dimmer
    if RawType.StartsWith('virtualrgb') then
      Result := ckDimmer
    else
      Result := ChannelKindFromKey(RawType);
  end;

  procedure ReadSlots(const ListName: string; Kind: TChannelKind);
  var
    List, Item: TXmlNode;
    Target: TFixtureChannel;
    S: TFixtureRange;
    K, Next: Integer;
  begin
    List := Root.Child(ListName);
    Target := FindKind(Kind);
    if (List = nil) or (Target = nil) then
      Exit;
    for K := 0 to List.Children.Count - 1 do
    begin
      Item := List.Children[K];
      S := TFixtureRange.Create(rfSlot, 0, 0, Item.Attr('name'));
      S.ValueFrom := EnsureRange(Item.AttrInt('value', 0), 0, 255);
      if Item.HasAttr('valueend') then
        S.ValueTo := EnsureRange(Item.AttrInt('valueend', S.ValueFrom), S.ValueFrom, 255)
      else
      begin
        // ohne Endwert reicht der Bereich bis zum nächsten Eintrag
        Next := 256;
        if K + 1 < List.Children.Count then
          Next := List.Children[K + 1].AttrInt('value', 256);
        S.ValueTo := EnsureRange(Next - 1, S.ValueFrom, 255);
      end;
      S.Image := Item.Attr('filename');
      if Item.HasAttr('r') then
        S.Color := (EnsureRange(Item.AttrInt('r', 0), 0, 255) shl 16) or
          (EnsureRange(Item.AttrInt('g', 0), 0, 255) shl 8) or
          EnsureRange(Item.AttrInt('b', 0), 0, 255)
      else
        S.Color := -1;
      Target.Ranges := Target.Ranges + [S];
    end;
  end;

  function RangeInt(const Element, Attr: string): Integer;
  var
    E: TXmlNode;
  begin
    E := Root.Child(Element);
    if E = nil then
      Result := -1
    else
      Result := E.AttrInt(Attr, -1);
  end;

  procedure ReadRotation(const Element: string; var R: array of Integer);
  const
    Names: array [0 .. 4] of string = ('LeftMinValue', 'LeftMaxValue',
      'OffValue', 'RightMinValue', 'RightMaxValue');
  var
    K: Integer;
  begin
    for K := 0 to 4 do
      R[K] := RangeInt(Element, Names[K]);
  end;

begin
  Key := AKey;
  FChannels.Clear;
  Root := ParseXml(DecodeXmlBytes(Bytes), ['code']);
  try
    if not SameText(Root.Name, 'device') then
      raise EPCDError.Create(Tr('Das ist keine PC_DIMMER-Gerätedatei.'));
    Image := ImageName(Root.Attr('image'));
    N := Root.Child('information');
    if N <> nil then
    begin
      Name := N.ChildText('name');
      Vendor := N.ChildText('vendor');
      Author := N.ChildText('author');
      Description := N.ChildText('description');
    end;
    if Name = '' then
      Name := AKey;

    N := Root.Child('channels');
    if N = nil then
      raise EPCDError.Create(Tr('Die Gerätedatei enthält keine Kanäle.'));
    ChannelCount := 0;
    for F in N.Children do
      if SameText(F.Name, 'function') then
        ChannelCount := Max(ChannelCount, F.AttrInt('channel', -1) + 1);
    if (ChannelCount = 0) or (ChannelCount > UniverseSize) then
      raise EPCDError.Create(Tr('Die Gerätedatei enthält keine gültigen Kanäle.'));

    SetLength(RawTypes, ChannelCount);
    SetLength(Init, ChannelCount);
    F := Root.Child('initvalues');
    for I := 0 to ChannelCount - 1 do
    begin
      Init[I] := -1;
      if F <> nil then // sehr alte Dateien verwenden Namen ohne "ch"
        Init[I] := F.AttrInt('ch' + I.ToString, F.AttrInt(I.ToString, -1));
      if Init[I] > 255 then
        Init[I] := 255;
    end;

    for F in N.Children do
      if SameText(F.Name, 'function') then
      begin
        I := F.AttrInt('channel', -1);
        if (I < 0) or (RawTypes[I] <> '') then
          Continue; // ohne Nummer oder doppelt
        T := F.Attr('type').Trim.ToLower;
        if T = '' then
          T := 'generic';
        RawTypes[I] := T;
        C := TFixtureChannel.Create;
        FChannels.Add(C);
        C.Offset := I;
        C.Name := F.Attr('name');
        C.Kind := KindOf(T);
        C.Fade := not SameText(F.Attr('fade'), 'no');
        C.MinValue := ByteToValue(F.AttrInt('minvalue', 0));
        C.MaxValue := ByteToValue(F.AttrInt('maxvalue', 255));
        if C.MaxValue < C.MinValue then
        begin
          C.MinValue := 0;
          C.MaxValue := 1;
        end;
        C.Default := ByteToValue(Max(0, Init[I]));
      end;

    PairFineChannels(RawTypes, Init);
    AssignKeys;

    N := Root.Child('matrix');
    if N <> nil then
    begin
      CellsX := EnsureRange(N.AttrInt('xcount', 1), 1, UniverseSize);
      CellsY := EnsureRange(N.AttrInt('ycount', 1), 1, UniverseSize);
      CellOrder := EnsureRange(N.AttrInt('ordertype', 1), 1, 6);
      if Footprint > UniverseSize then
        raise EPCDError.CreateFmt(Tr('Das Gerät belegt %d Kanäle, mehr als ein Universum.'), [Footprint]);
    end;

    ReadSlots('colors', ckColorWheel1);
    ReadSlots('colors2', ckColorWheel2);
    ReadSlots('gobos', ckGobo1);
    ReadSlots('gobos2', ckGobo2);

    Old.Clear;
    // Nur übernehmen, wenn sich der Bereich auf den Shutterkanal bezieht
    N := Root.Child('shutter');
    if (N <> nil) and SameText(N.Attr('ChannelName'), 'shutter') then
    begin
      Old.ShutterOpen := N.AttrInt('OpenValue', -1);
      Old.ShutterClosed := N.AttrInt('CloseValue', -1);
    end;
    Old.StrobeOff := RangeInt('strobe', 'OffValue');
    Old.StrobeMin := RangeInt('strobe', 'MinValue');
    Old.StrobeMax := RangeInt('strobe', 'MaxValue');
    N := Root.Child('strobe');
    Old.StrobeOnDimmer := (N <> nil) and SameText(N.Attr('ChannelName'), 'dimmer');
    Old.DimmerOff := RangeInt('dimmer', 'OffValue');
    Old.DimmerMax := RangeInt('dimmer', 'MaxValue');
    ReadRotation('gobo1rot', Old.Gobo1Rot);
    ReadRotation('gobo2rot', Old.Gobo2Rot);
    ReadRotation('prismarot', Old.PrismRot);
    Old.PrismOff := RangeInt('prisma', 'SingleValue');
    Old.PrismOn := RangeInt('prisma', 'TripleValue');
    Old.IrisOpen := RangeInt('iris', 'OpenValue');
    Old.IrisClosed := RangeInt('iris', 'CloseValue');
    ConvertRanges(Self, Old);

    // Ohne Startwert bliebe ein Shutter geschlossen und das Gerät dunkel
    C := FindKind(ckShutter);
    if (C <> nil) and (Init[C.Offset] < 0) and (Old.ShutterOpen >= 0) then
      C.Default := ByteToValue(Old.ShutterOpen);
  finally
    Root.Free;
  end;
end;

class function TFixtureType.CreateFromFile(const FileName: string): TFixtureType;
var
  V: TJSONValue;
begin
  Result := TFixtureType.Create;
  try
    if SameText(ExtractFileExt(FileName), DeviceFileExt) then
    begin
      V := ParseJson(TFile.ReadAllBytes(FileName));
      try
        if not(V is TJSONObject) then
          raise EPCDError.Create(Tr('Das ist keine PC_DIMMER-Gerätedatei.'));
        Result.FromJson(TJSONObject(V));
      finally
        V.Free;
      end;
      Result.Key := TPath.GetFileNameWithoutExtension(FileName);
    end
    else
      Result.LoadFromPcddevc(TFile.ReadAllBytes(FileName), TPath.GetFileNameWithoutExtension(FileName));
    Result.FileName := FileName;
  except
    Result.Free;
    raise;
  end;
end;

procedure TFixtureType.SaveToFile(const AFileName: string);
var
  O: TJSONObject;
  Temp: string;
begin
  O := ToJson;
  try
    // Erst vollständig schreiben, dann austauschen
    Temp := AFileName + '.tmp';
    TFile.WriteAllBytes(Temp, JsonToBytes(O));
    if TFile.Exists(AFileName) then
      TFile.Delete(AFileName);
    TFile.Move(Temp, AFileName);
  finally
    O.Free;
  end;
  FileName := AFileName;
end;

function TFixtureType.Clone: TFixtureType;
var
  O: TJSONObject;
begin
  Result := TFixtureType.Create;
  try
    O := ToJson;
    try
      Result.FromJson(O);
    finally
      O.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TFixtureType.ToJson: TJSONObject;
var
  Chans, Slots: TJSONArray;
  O, S: TJSONObject;
  C: TFixtureChannel;
  Range: TFixtureRange;
begin
  Result := TJSONObject.Create;
  Result.PutStr('key', Key);
  Result.PutStr('name', Name);
  Result.PutStr('vendor', Vendor);
  Result.PutStr('author', Author);
  Result.PutStr('description', Description);
  Result.PutStr('image', Image);
  Result.PutInt('channelCount', ChannelCount);
  if CellCount > 1 then
  begin
    Result.PutInt('cellsX', CellsX);
    Result.PutInt('cellsY', CellsY);
    Result.PutInt('cellOrder', CellOrder);
  end;
  Chans := TJSONArray.Create;
  Result.AddPair('channels', Chans);
  for C in FChannels do
  begin
    O := TJSONObject.Create;
    Chans.AddElement(O);
    O.PutStr('key', C.Key);
    O.PutStr('kind', ChannelKindKeys[C.Kind]);
    O.PutStr('name', C.Name);
    O.PutInt('channel', C.Offset + 1);
    if C.FineOffset >= 0 then
      O.PutInt('fineChannel', C.FineOffset + 1);
    if C.Default <> 0 then
      O.PutNum('default', C.Default);
    if C.MinValue <> 0 then
      O.PutNum('min', C.MinValue);
    if C.MaxValue <> 1 then
      O.PutNum('max', C.MaxValue);
    if not C.Fade then
      O.PutBool('fade', False);
    if Length(C.Ranges) > 0 then
    begin
      Slots := TJSONArray.Create;
      O.AddPair('ranges', Slots);
      for Range in C.Ranges do
      begin
        S := TJSONObject.Create;
        Slots.AddElement(S);
        S.PutStr('function', RangeFunctionKeys[Range.Func]);
        S.PutStr('name', Range.Name);
        S.PutInt('from', Range.ValueFrom);
        S.PutInt('to', Range.ValueTo);
        if Range.Reversed then
          S.PutBool('reversed', True);
        if Range.Color >= 0 then
          S.PutStr('color', '#' + IntToHex(Range.Color, 6));
        if Range.Image <> '' then
          S.PutStr('image', Range.Image);
      end;
    end;
  end;
end;

procedure TFixtureType.FromJson(O: TJSONObject);
var
  A, SA: TJSONArray;
  V, SV: TJSONValue;
  CO, SO, R: TJSONObject;
  C, Other: TFixtureChannel;
  Range: TFixtureRange;
  Old: TOldRanges;

  procedure GetRotation(const AName: string; var Dest: array of Integer);
  var
    RA: TJSONArray;
    K: Integer;
  begin
    RA := R.Arr(AName);
    if RA <> nil then
      for K := 0 to Min(RA.Count, Length(Dest)) - 1 do
        Dest[K] := StrToIntDef(RA.Items[K].Value, -1);
  end;

begin
  Key := O.Str('key');
  Name := O.Str('name', Key);
  if Key = '' then
    raise EPCDError.Create(Tr('Gerätetyp ohne Schlüssel'));
  Vendor := O.Str('vendor');
  Author := O.Str('author');
  Description := O.Str('description');
  Image := ImageName(O.Str('image'));
  ChannelCount := O.Int('channelCount');
  CellsX := EnsureRange(O.Int('cellsX', 1), 1, UniverseSize);
  CellsY := EnsureRange(O.Int('cellsY', 1), 1, UniverseSize);
  CellOrder := EnsureRange(O.Int('cellOrder', 1), 1, 6);
  if (ChannelCount < 1) or (ChannelCount > UniverseSize) or (Footprint > UniverseSize) then
    raise EPCDError.CreateFmt(Tr('Ungültige Kanalzahl (%d)'), [ChannelCount]);
  FChannels.Clear;
  A := O.Arr('channels');
  if A <> nil then
    for V in A do
    begin
      if not(V is TJSONObject) then
        raise EPCDError.Create(Tr('Ungültiger Kanaleintrag'));
      CO := TJSONObject(V);
      C := TFixtureChannel.Create;
      FChannels.Add(C);
      C.Key := CO.Str('key');
      C.Kind := ChannelKindFromKey(CO.Str('kind'));
      C.Name := CO.Str('name');
      C.Offset := CO.Int('channel') - 1;
      C.FineOffset := CO.Int('fineChannel') - 1;
      if (C.Offset < 0) or (C.Offset >= ChannelCount) or (C.FineOffset >= ChannelCount) then
        raise EPCDError.CreateFmt(Tr('Kanalnummer von "%s" liegt außerhalb des Geräts'), [C.Name]);
      C.FineOffset := Max(-1, C.FineOffset);
      C.Default := Clamp01(CO.Num('default', 0));
      C.MinValue := Clamp01(CO.Num('min', 0));
      C.MaxValue := Max(C.MinValue, Clamp01(CO.Num('max', 1)));
      C.Fade := CO.Bool('fade', True);
      for Other in FChannels do
        if (Other <> C) and SameText(Other.Key, C.Key) then
          raise EPCDError.CreateFmt(Tr('Doppelter Kanalschlüssel "%s"'), [C.Key]);
      // "slots" stammt aus Projekten vor Einführung der Bereiche
      SA := CO.Arr('ranges');
      if SA = nil then
        SA := CO.Arr('slots');
      if SA <> nil then
        for SV in SA do
          if SV is TJSONObject then
          begin
            SO := TJSONObject(SV);
            Range := TFixtureRange.Create(RangeFunctionFromKey(SO.Str('function', 'slot')), SO.Int('from'),
              SO.Int('to', SO.Int('from')), SO.Str('name'));
            Range.Reversed := SO.Bool('reversed');
            Range.Color := StrToIntDef(SO.Str('color').Replace('#', '$'), -1);
            Range.Image := SO.Str('image');
            C.Ranges := C.Ranges + [Range];
          end;
    end;
  if FChannels.Count = 0 then
    raise EPCDError.Create(Tr('Der Gerätetyp enthält keine Kanäle'));
  R := O.Obj('ranges');
  WithoutRanges := R <> nil;
  if R <> nil then
  begin
    Old.Clear;
    Old.ShutterOpen := R.Int('shutterOpen', -1);
    Old.ShutterClosed := R.Int('shutterClosed', -1);
    Old.StrobeOff := R.Int('strobeOff', -1);
    Old.StrobeMin := R.Int('strobeMin', -1);
    Old.StrobeMax := R.Int('strobeMax', -1);
    Old.PrismOff := R.Int('prismOff', -1);
    Old.PrismOn := R.Int('prismOn', -1);
    Old.IrisOpen := R.Int('irisOpen', -1);
    Old.IrisClosed := R.Int('irisClosed', -1);
    GetRotation('gobo1Rotation', Old.Gobo1Rot);
    GetRotation('gobo2Rotation', Old.Gobo2Rot);
    GetRotation('prismRotation', Old.PrismRot);
    ConvertRanges(Self, Old);
  end;
end;

end.
