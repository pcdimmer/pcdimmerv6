unit PCD.Import;

{ Überträgt ein Projekt aus PC_DIMMER 4.9 (PCD.Legacy) in ein Projekt der Version 6.

  Unterschiede, die hier ausgeglichen werden:
  - Kanalwerte 0..255 je Gerätekanal werden zu Eigenschaften mit Werten 0..1.
  - Matrixgeräte bestanden aus vielen Einzelgeräten und werden wieder ein Gerät.
  - Im alten Kernel blieb jeder Wert stehen, bis ihn etwas überschrieb. Schritte und
    Blöcke werden deshalb so ergänzt, dass auf der Bühne dasselbe zu sehen ist.
  - Kombinationen werden zu einer gemeinsamen Szene oder zu einem Cue. }

interface

uses
  System.SysUtils, System.Types, System.Generics.Collections, PCD.Types, PCD.Legacy, PCD.Project,
  PCD.DeviceLibrary;

type
  TImportOptions = record
    Library_: TFixtureLibrary; // darf nil sein
    /// Hierhin kommen Musikdateien, die im alten Projekt steckten
    MediaFolder: string;
    /// Länge einer Musikdatei in Millisekunden, 0 = unbekannt
    AudioLength: TFunc<string, Integer>;
  end;

/// Füllt das leere Projekt Dest. Was sich nicht übertragen lässt, steht in Messages.
procedure ImportLegacy(Source: TLegacyProject; Dest: TProject; const Options: TImportOptions;
  Messages: TMessageList);

implementation

uses
  PCD.Lang, System.Classes, System.IOUtils, System.Math, System.Generics.Defaults, PCD.Items,
  PCD.FixtureType, PCD.Curves, PCD.Color, PCD.Flow, PCD.Xml;

const
  CmdSceneStart = '{6CCBB18F-E6D3-414E-8F9E-17A2080B517B}';
  CmdSceneToggle = '{F271AA05-A6AF-4F7F-8B82-824813487DD4}';
  CmdSceneFlash = '{B337A858-D263-473F-8AE4-A9CA4CBEEE66}';
  CmdEffectStart = '{DF777CEA-A0B6-48AF-8A03-70DA13A95D45}';
  CmdEffectsStop = '{0BBB4476-CDEE-40C5-99C5-BC920263985A}';
  CmdStopAll = '{9BFB3052-C8D3-440F-ACBB-81CEBEEFCE3A}';
  CmdTap = '{4C6469DE-1E89-4D8C-9BE9-4141F079F29E}';
  CmdMaster = '{1731448B-B2FC-45B9-B5B9-DFE37AB34106}';
  CmdSubmaster = '{0A46742C-922F-4B5C-B768-1DE1DBA86847}';

  BodySize = 0.75;     // Abstand, bei dem sich zwei Symbole gerade nicht überdecken
  StageCenter = 6.0;   // Mitte der Bühne in Metern
  MaxLanes = 24;
  MaxFigurePoints = 48;
  AnyAttribute = '*';
  RandomVariants = 8;

type
  /// Ein altes Gerät im neuen Projekt; bei Matrixgeräten eine Zelle
  TMapped = record
    Fixture: TFixture;
    Cell: Integer; // 0-basiert, -1 = das ganze Gerät
    Device: Integer;
  end;

  TPlannedClip = record
    StartMs, EndMs, FadeMs: Integer;
    ItemId: string;
    Lane: Integer;
  end;

  /// Ereignis auf der Zeitachse des Audioeffekt- oder Timecodeplayers
  TPlannedEvent = record
    StartMs, FadeMs: Integer;
    Items: TArray<string>;
    Stop: Boolean;
  end;

  TImporter = class
  private
    FSource: TLegacyProject;
    FDest: TProject;
    FOptions: TImportOptions;
    FMessages: TMessageList;
    FMap: TDictionary<string, TMapped>;
    FGroups: TDictionary<string, Integer>;
    FTypes: TDictionary<string, TFixtureType>; // XML -> Typ
    FAddress: TDictionary<Integer, TPoint>;    // DMX-Adresse -> Gerät, Kanal
    FItems: TDictionary<string, string>;       // alte -> neue Kennung
    FBusy: TList<string>;
    FDropped: TDictionary<string, Integer>;
    FSeed: Cardinal;
    procedure Drop(const What: string; Count: Integer = 1);
    procedure ReportDropped;
    function NextRandom(Limit: Integer): Integer;
    { Geräte }
    function DeviceXml(const D: TLegacyDevice; Matrix: Boolean): string;
    function TypeFor(const D: TLegacyDevice; CellCount: Integer): TFixtureType;
    procedure AddDevices;
    procedure PlaceDevices;
    function MetersPerPixel(const X, Y: TArray<Double>; Width, Height: Double): Double;
    procedure AddGroups;
    { Werte }
    procedure Convert(Scene: TScene; const M: TMapped; const Raw: TDictionary<Integer, TLegacyValue>);
    procedure ConvertDevice(Scene: TScene; const D: TLegacyDeviceValues; Level: Double = 1);
    procedure MergeCells(Scene: TScene);
    function LookValues(const Look: TLegacyLook; Level: Double = 1): TArray<TSceneValue>;
    { Szenen und Abläufe }
    function NewScene(const Item: TLegacyItem; FadeMs: Integer): TScene;
    procedure Keep(Item: TShowItem; const Old: TLegacyItem);
    procedure AddScenes;
    procedure AddPreset(const P: TLegacyPreset);
    function AddColorScene(const Id: string): string;
    procedure AddMoves;
    procedure AddSequences;
    procedure CompleteSteps(S: TSequence; Endless: Boolean);
    procedure AddNodes;
    function FindCombination(const Id: string): Integer;
    function FindCommand(const Id: string): Integer;
    /// Alle Elemente, die eine alte Szene startet
    function Resolve(const Id: string): TArray<string>;
    /// Genau ein Element, das sich wie die alte Szene starten lässt; leer = geht nicht
    function ResolveOne(const Id: string): string;
    procedure AddCombinations;
    procedure AddCueLists;
    { Zeitleisten }
    function MusicFile(const FileName: string): string;
    function LengthOf(const FileName: string): Integer;
    function Attributes(const ItemId: string): TArray<string>;
    procedure PlanTracks(T: TTimeline; const Events: TArray<TPlannedEvent>; TotalMs: Integer);
    procedure AddTimelines;
    { Bedienung }
    function CommandButton(const C: TLegacyCommand; var B: TPanelButton): Boolean;
    procedure AddPanel;
    procedure AddFaders;
    procedure AddMidi;
  public
    constructor Create(Source: TLegacyProject; Dest: TProject; const Options: TImportOptions;
      Messages: TMessageList);
    destructor Destroy; override;
    procedure Run;
  end;

procedure ImportLegacy(Source: TLegacyProject; Dest: TProject; const Options: TImportOptions;
  Messages: TMessageList);
var
  I: TImporter;
begin
  I := TImporter.Create(Source, Dest, Options, Messages);
  try
    I.Run;
  finally
    I.Free;
  end;
end;

/// TColor -> $RRGGBB
function SwapColor(Color: Integer): Integer;
begin
  if Color < 0 then
    Exit(-1); // Systemfarbe
  Result := ((Color and $FF) shl 16) or (Color and $FF00) or ((Color shr 16) and $FF);
end;

function KindFromRaw(const Raw: string): TChannelKind;
begin
  if Raw.StartsWith('virtualrgb') then
    Result := ckDimmer
  else
    Result := ChannelKindFromKey(Raw);
end;

function CurveFromOld(Curve: Byte): TDimmerCurve;
begin
  case Curve of
    1: Result := dcSwitch;
    2: Result := dcSine;
    3: Result := dcInverseSine;
    5: Result := dcSCurve;
    6: Result := dcCubic;
    7: Result := dcSteps;
    10: Result := dcLogLed;
    11: Result := dcGamma22;
  else
    Result := dcLinear;
  end;
end;

/// Negative Zeiten bedeuteten "zufällig bis zu diesem Wert"
function CleanTime(Ms: Integer): Integer;
begin
  if Ms >= -1 then
    Result := Ms
  else
    Result := Abs(Ms) div 2;
end;

{ TImporter }

constructor TImporter.Create(Source: TLegacyProject; Dest: TProject; const Options: TImportOptions;
  Messages: TMessageList);
begin
  inherited Create;
  FSource := Source;
  FDest := Dest;
  FOptions := Options;
  FMessages := Messages;
  FMap := TDictionary<string, TMapped>.Create;
  FGroups := TDictionary<string, Integer>.Create;
  FTypes := TDictionary<string, TFixtureType>.Create;
  FAddress := TDictionary<Integer, TPoint>.Create;
  FItems := TDictionary<string, string>.Create;
  FBusy := TList<string>.Create;
  FDropped := TDictionary<string, Integer>.Create;
  FSeed := 1;
end;

destructor TImporter.Destroy;
begin
  FDropped.Free;
  FBusy.Free;
  FItems.Free;
  FAddress.Free;
  FTypes.Free;
  FGroups.Free;
  FMap.Free;
  inherited;
end;

procedure TImporter.Drop(const What: string; Count: Integer);
var
  N: Integer;
begin
  if Count <= 0 then
    Exit;
  if not FDropped.TryGetValue(What, N) then
    N := 0;
  FDropped.AddOrSetValue(What, N + Count);
end;

procedure TImporter.ReportDropped;
var
  Lines: TStringList;
  P: TPair<string, Integer>;
  S: string;
begin
  Lines := TStringList.Create;
  try
    for P in FDropped do
      Lines.Add(Format('%s: %d', [P.Key, P.Value]));
    Lines.Sort;
    for S in Lines do
      FMessages.Info(Tr('Nicht übernommen – ') + S);
  finally
    Lines.Free;
  end;
end;

function TImporter.NextRandom(Limit: Integer): Integer;
begin
  // Eigener Generator, damit derselbe Import immer dasselbe Ergebnis hat
  FSeed := Cardinal((UInt64(FSeed) * 48271) mod 2147483647);
  Result := FSeed mod Cardinal(Max(1, Limit));
end;

{ --- Geräte --- }

function TImporter.DeviceXml(const D: TLegacyDevice; Matrix: Boolean): string;
var
  B: TStringBuilder;
  I: Integer;

  function Q(const S: string): string;
  var
    C: Char;
  begin
    Result := '';
    for C in S do
      case C of
        '&': Result := Result + '&amp;';
        '<': Result := Result + '&lt;';
        '>': Result := Result + '&gt;';
        '"': Result := Result + '&quot;';
      else
        if C >= ' ' then
          Result := Result + C;
      end;
  end;

  procedure Slots(const Name: string; const List: TArray<TLegacySlot>);
  var
    S: TLegacySlot;
    C: Integer;
  begin
    if List = nil then
      Exit;
    B.AppendFormat('<%s>', [Name]);
    for S in List do
    begin
      B.AppendFormat('<slot name="%s" value="%d" valueend="%d"', [Q(S.Name), S.ValueFrom,
        Max(S.ValueFrom, S.ValueTo)]);
      if S.Image <> '' then
        B.AppendFormat(' filename="%s"', [Q(S.Image)])
      else if Name.StartsWith('color') then
      begin
        C := Max(0, SwapColor(S.Color));
        B.AppendFormat(' r="%d" g="%d" b="%d"', [C shr 16, (C shr 8) and $FF, C and $FF]);
      end;
      B.Append('/>');
    end;
    B.AppendFormat('</%s>', [Name]);
  end;

  procedure Rotation(const Name: string; const R: TLegacyRotation);
  begin
    // Lauter Nullen: Das Gerät hat diese Funktion nicht
    if R.LeftMin + R.LeftMax + R.Off + R.RightMin + R.RightMax > 0 then
      B.AppendFormat('<%s LeftMinValue="%d" LeftMaxValue="%d" OffValue="%d" RightMinValue="%d" ' +
        'RightMaxValue="%d"/>', [Name, R.LeftMin, R.LeftMax, R.Off, R.RightMin, R.RightMax]);
  end;

const
  YesNo: array [Boolean] of string = ('no', 'yes');
begin
  B := TStringBuilder.Create;
  try
    B.AppendFormat('<?xml version="1.0" encoding="UTF-8"?><device image="%s"><information>' +
      '<name>%s</name><vendor>%s</vendor><description>Aus einem Projekt der Version 4 übernommen' +
      '</description></information><channels>',
      [Q(ExtractFileName(D.Image)), Q(D.DeviceFile), Q(D.Vendor)]);
    for I := 0 to High(D.Channels) do
      B.AppendFormat('<function channel="%d" type="%s" name="%s" fade="%s" minvalue="%d" maxvalue="%d"/>',
        [I, Q(D.Channels[I].Kind), Q(D.Channels[I].Name), YesNo[D.Channels[I].Fade],
        D.Channels[I].MinValue, D.Channels[I].MaxValue]);
    B.Append('</channels><initvalues');
    for I := 0 to High(D.Channels) do
      if (D.Channels[I].Kind = 'pan') or (D.Channels[I].Kind = 'tilt') then
        B.AppendFormat(' ch%d="127"', [I]);
    B.Append('/>');
    if Matrix then
      B.AppendFormat('<matrix xcount="%d" ycount="%d" ordertype="%d"/>',
        [D.MatrixX, D.MatrixY, D.MatrixOrder]);
    Slots('colors', D.Colors);
    Slots('colors2', D.Colors2);
    Slots('gobos', D.Gobos);
    Slots('gobos2', D.Gobos2);
    if D.ShutterOpen <> D.ShutterClosed then
      B.AppendFormat('<shutter OpenValue="%d" CloseValue="%d" ChannelName="%s"/>',
        [D.ShutterOpen, D.ShutterClosed, Q(D.ShutterChannel)]);
    if D.StrobeMin <> D.StrobeMax then
      B.AppendFormat('<strobe OffValue="%d" MinValue="%d" MaxValue="%d" ChannelName="%s"/>',
        [D.StrobeOff, D.StrobeMin, D.StrobeMax, Q(D.StrobeChannel)]);
    if D.DimmerOff <> D.DimmerMax then
      B.AppendFormat('<dimmer OffValue="%d" MaxValue="%d"/>', [D.DimmerOff, D.DimmerMax]);
    Rotation('gobo1rot', D.Gobo1Rot);
    Rotation('gobo2rot', D.Gobo2Rot);
    Rotation('prismarot', D.PrismRot);
    if D.PrismOff <> D.PrismOn then
      B.AppendFormat('<prisma SingleValue="%d" TripleValue="%d"/>', [D.PrismOff, D.PrismOn]);
    if D.IrisOpen <> D.IrisClosed then
      B.AppendFormat('<iris OpenValue="%d" CloseValue="%d"/>', [D.IrisOpen, D.IrisClosed]);
    B.Append('</device>');
    Result := B.ToString;
  finally
    B.Free;
  end;
end;

function TImporter.TypeFor(const D: TLegacyDevice; CellCount: Integer): TFixtureType;

  /// Der Typ der Bibliothek hat dieselben Kanäle an denselben Stellen
  function Fits(T: TFixtureType): Boolean;
  var
    I: Integer;
    Fine: Boolean;
    C: TFixtureChannel;
  begin
    Result := SameText(T.Name, D.DeviceFile) and (T.ChannelCount = Length(D.Channels)) and
      (T.CellCount = CellCount) and
      ((CellCount = 1) or (T.CellsX = D.MatrixX) and (T.CellOrder = D.MatrixOrder));
    if Result then
      for I := 0 to High(D.Channels) do
      begin
        C := T.ChannelAt(I, Fine);
        if C = nil then
          Exit(D.Channels[I].Kind = '');
        // Feinkanäle hießen in alten Dateien oft "special"
        if not Fine and (C.Kind <> KindFromRaw(D.Channels[I].Kind)) then
          Exit(False);
      end;
  end;

var
  Xml, Key, Name: string;
  T, Best: TFixtureType;
  N: Integer;
  C: Char;
begin
  Best := nil;
  if FOptions.Library_ <> nil then
    for T in FOptions.Library_.Types do
      if Fits(T) and ((Best = nil) or SameText(T.Vendor, D.Vendor)) then
        Best := T;
  if Best <> nil then
    Exit(FDest.AddFixtureType(Best.Clone));

  Xml := DeviceXml(D, CellCount > 1);
  if FTypes.TryGetValue(Xml, Result) then
    Exit;
  Name := '';
  for C in D.DeviceFile do
    if not CharInSet(C, ['\', '/', ':', '*', '?', '"', '<', '>', '|']) then
      Name := Name + C;
  Name := (Name + Tr(' (importiert)')).Trim;
  Key := Name;
  N := 1;
  while FDest.FindFixtureType(Key) <> nil do
  begin
    Inc(N);
    Key := Format('%s %d', [Name, N]);
  end;
  T := TFixtureType.Create;
  try
    T.LoadFromPcddevc(TEncoding.UTF8.GetBytes(Xml), Key);
  except
    T.Free;
    raise;
  end;
  Result := FDest.AddFixtureType(T);
  FTypes.Add(Xml, Result);
end;

procedure TImporter.AddDevices;
var
  Used: TArray<Boolean>;

  function CleanName(const S: string): string;
  begin
    Result := S;
    if Result.StartsWith('[M') and (Pos(']', Result) > 0) then
      Result := Copy(Result, Pos(']', Result) + 1, MaxInt).Trim;
    if Result = '' then
      Result := Tr('Gerät');
  end;

  /// Alle Geräte der Matrix in der Reihenfolge ihrer Adressen; leer, wenn sie nicht
  /// lückenlos hintereinander liegen
  function Cells(Main: Integer): TArray<Integer>;
  var
    I, K, N, Size, First: Integer;
    A, B: TLegacyDevice;
  begin
    A := FSource.Devices[Main];
    N := A.MatrixX * A.MatrixY;
    Size := Length(A.Channels);
    Result := nil;
    if (A.MatrixLevel <> 1) or (N < 2) or (Size = 0) or (N * Size > UniverseSize) then
      Exit;
    First := A.Address;
    if (First - 1) div UniverseSize <> (First + N * Size - 2) div UniverseSize then
      Exit;
    SetLength(Result, N);
    for I := 0 to N - 1 do
      Result[I] := -1;
    Result[0] := Main;
    for I := 0 to High(FSource.Devices) do
    begin
      B := FSource.Devices[I];
      if (I = Main) or Used[I] or (B.MatrixLevel <> 2) or (B.MatrixMain <> A.Item.Id) then
        Continue;
      K := B.Address - First;
      if (K < 0) or (K mod Size <> 0) or (K div Size >= N) or (Length(B.Channels) <> Size) or
        (Result[K div Size] >= 0) then
        Exit(nil);
      Result[K div Size] := I;
    end;
    for I in Result do
      if I < 0 then
        Exit(nil);
  end;

  /// Früher hatte jedes Gerät 16 feste Plätze; übernommen werden die eingestellten
  procedure AddCalibrations(F: TFixture; const D: TLegacyDevice);
  const
    DefaultX: array [0 .. 3] of Integer = (64, 196, 196, 64);
    DefaultY: array [0 .. 3] of Integer = (64, 64, 196, 196);
  var
    I, K: Integer;
    C: TCalibration;
    Changed, Empty, Whole: Boolean;
  begin
    if not F.CanCalibrate then
      Exit;
    for I := 1 to High(D.Calibrations) do
    begin
      Changed := False;
      Empty := True;
      Whole := True; // ganzer Bereich, also ohne Wirkung
      C := TCalibration.Create(Trim(D.Calibrations[I].Name));
      if C.Name = '' then
        C.Name := Format(Tr('Bereich %d'), [I]);
      for K := 0 to 3 do
      begin
        C.Pan[K] := ByteToValue(D.Calibrations[I].X[K]);
        C.Tilt[K] := ByteToValue(D.Calibrations[I].Y[K]);
        Changed := Changed or (Abs(D.Calibrations[I].X[K] - DefaultX[K]) > 1) or
          (Abs(D.Calibrations[I].Y[K] - DefaultY[K]) > 1);
        Empty := Empty and (D.Calibrations[I].X[K] = 0) and (D.Calibrations[I].Y[K] = 0);
        Whole := Whole and (D.Calibrations[I].X[K] = IfThen(K in [1, 2], 255, 0)) and
          (D.Calibrations[I].Y[K] = IfThen(K >= 2, 255, 0));
      end;
      if (I <> D.Calibration) and (Empty or Whole or not Changed) then
        Continue;
      F.Calibrations := F.Calibrations + [C];
      if I = D.Calibration then
        F.Calibration := High(F.Calibrations);
    end;
  end;

  procedure Add(const List: TArray<Integer>);
  var
    D: TLegacyDevice;
    M: TMapped;
    I, K: Integer;
    C: TLegacyChannel;
  begin
    D := FSource.Devices[List[0]];
    if (D.Channels = nil) or (D.Address < 1) then
    begin
      Drop(Tr('Geräte ohne Kanäle'));
      Used[List[0]] := True;
      Exit;
    end;
    M.Fixture := FDest.AddFixture(TypeFor(D, Length(List)), CleanName(D.Item.Name),
      (D.Address - 1) div UniverseSize, (D.Address - 1) mod UniverseSize);
    M.Fixture.InvertPan := D.InvertPan;
    M.Fixture.InvertTilt := D.InvertTilt;
    M.Fixture.Rotation := D.Angle;
    AddCalibrations(M.Fixture, D);
    for C in D.Channels do
      if (KindFromRaw(C.Kind) = ckDimmer) or ((M.Fixture.Curve = dcLinear) and
        (KindFromRaw(C.Kind) in AdditiveColorKinds)) then
        M.Fixture.Curve := CurveFromOld(C.Curve);
    for I := 0 to High(List) do
    begin
      M.Cell := -1;
      if Length(List) > 1 then
        M.Cell := I;
      M.Device := List[I];
      Used[List[I]] := True;
      FMap.AddOrSetValue(FSource.Devices[List[I]].Item.Id, M);
      for K := 0 to High(FSource.Devices[List[I]].Channels) do
        FAddress.AddOrSetValue(FSource.Devices[List[I]].Address + K, TPoint.Create(List[I], K));
    end;
  end;

var
  I, Waiting: Integer;
  List: TArray<Integer>;
begin
  SetLength(Used, Length(FSource.Devices));
  // Erst die Matrixgeräte, dann bleibt der Rest als Einzelgeräte übrig; die
  // Reihenfolge der alten Liste bleibt trotzdem erhalten
  Waiting := 0;
  for I := 0 to High(FSource.Devices) do
  begin
    if Used[I] then
      Continue;
    if (FSource.Devices[I].MatrixLevel = 2) and not FMap.ContainsKey(FSource.Devices[I].MatrixMain) then
    begin
      // Steht vor seinem Hauptgerät in der Liste: später
      Inc(Waiting);
      Continue;
    end;
    List := Cells(I);
    if List = nil then
      List := [I];
    Add(List);
  end;
  if Waiting > 0 then
    for I := 0 to High(FSource.Devices) do
      if not Used[I] then
        Add([I]);
end;

function TImporter.MetersPerPixel(const X, Y: TArray<Double>; Width, Height: Double): Double;
var
  I, K: Integer;
  Near_: TArray<Double>;
  D, Fit, Need: Double;
begin
  // So groß wie die Bühne, aber höchstens das Doppelte, damit sich Symbole nicht überdecken
  Fit := Min(11 / Max(Width, 1), 7 / Max(Height, 1));
  Fit := Min(Fit, 0.05);
  Near_ := nil;
  for I := 0 to High(X) do
  begin
    D := MaxDouble;
    for K := 0 to High(X) do
      if (K <> I) and (Hypot(X[I] - X[K], Y[I] - Y[K]) > 1) then
        D := Min(D, Hypot(X[I] - X[K], Y[I] - Y[K]));
    if D < MaxDouble then
      Near_ := Near_ + [D];
  end;
  if Near_ = nil then
    Exit(Fit);
  TArray.Sort<Double>(Near_);
  Need := BodySize / Near_[Length(Near_) div 4];
  Result := EnsureRange(Need, Fit, 2 * Fit);
end;

procedure TImporter.PlaceDevices;
var
  F: TFixture;
  P: TPair<string, TMapped>;
  D: TLegacyDevice;
  SumX, SumY, Count: TDictionary<TFixture, Double>;
  X, Y: TArray<Double>;
  Placed, Rest: TArray<TFixture>;
  I: Integer;
  V, MinX, MaxX, MinY, MaxY, Scale, RestX, RestY: Double;
  N: TNodeSet;
  Item: TShowItem;

  procedure Inc_(Dict: TDictionary<TFixture, Double>; const Value: Double);
  var
    Old: Double;
  begin
    if not Dict.TryGetValue(P.Value.Fixture, Old) then
      Old := 0;
    Dict.AddOrSetValue(P.Value.Fixture, Old + Value);
  end;

begin
  SumX := TDictionary<TFixture, Double>.Create;
  SumY := TDictionary<TFixture, Double>.Create;
  Count := TDictionary<TFixture, Double>.Create;
  try
    for P in FMap do
    begin
      D := FSource.Devices[P.Value.Device];
      if not D.OnStage or (D.X = nil) then
        Continue;
      // Weitere Seiten der alten Bühnenansicht liegen rechts daneben
      Inc_(SumX, D.X[0] + D.PictureSize / 2 + D.Bank[0] * Max(400, FSource.StageWidth));
      Inc_(SumY, D.Y[0] + D.PictureSize / 2);
      Inc_(Count, 1);
    end;
    for F in FDest.Fixtures do
      if Count.TryGetValue(F, V) then
      begin
        Placed := Placed + [F];
        X := X + [SumX[F] / V];
        Y := Y + [SumY[F] / V];
      end
      else
        Rest := Rest + [F];
    RestY := 1.5;
    if Placed <> nil then
    begin
      MinX := MinValue(X);
      MaxX := MaxValue(X);
      MinY := MinValue(Y);
      MaxY := MaxValue(Y);
      Scale := MetersPerPixel(X, Y, MaxX - MinX, MaxY - MinY);
      for I := 0 to High(Placed) do
      begin
        Placed[I].X := StageCenter + (X[I] - (MinX + MaxX) / 2) * Scale;
        Placed[I].Y := 1 + (Y[I] - MinY) * Scale;
        RestY := Max(RestY, Placed[I].Y + 1.2);
      end;
      // Lichtpunkte stehen noch in Bildpunkten
      for Item in FDest.Flows do
        if Item is TNodeSet then
        begin
          N := TNodeSet(Item);
          for I := 0 to High(N.Nodes) do
          begin
            N.Nodes[I].X := StageCenter + (N.Nodes[I].X - (MinX + MaxX) / 2) * Scale;
            N.Nodes[I].Y := 1 + (N.Nodes[I].Y - MinY) * Scale;
            N.Nodes[I].Radius := EnsureRange(N.Nodes[I].Radius * Scale, 0.5, 30);
          end;
        end;
    end;
    // Der Rest kommt in Reihen darunter, Matrixgeräte brauchen mehr Platz
    RestX := 0.2;
    for F in Rest do
    begin
      V := Max(1.2, F.FixtureType.CellsX * CellSizeMeters + 0.3);
      if (RestX > 0.2) and (RestX + V > 12) then
      begin
        RestX := 0.2;
        RestY := RestY + 1.4;
      end;
      F.X := RestX + V / 2;
      F.Y := RestY;
      RestX := RestX + V;
    end;

  finally
    Count.Free;
    SumY.Free;
    SumX.Free;
  end;
end;

procedure TImporter.AddGroups;

  procedure Add(const Old: TLegacyGroup);
  var
    G: TFixtureGroup;
    Id: string;
    M: TMapped;
  begin
    G := TFixtureGroup.Create;
    G.Name := Old.Item.Name;
    for Id in Old.DeviceIds do
      if FMap.TryGetValue(Id, M) and not HasId(G.FixtureIds, M.Fixture.Id) then
        G.FixtureIds := G.FixtureIds + [M.Fixture.Id];
    if (G.FixtureIds = nil) or (G.Name = '') then
      G.Free
    else
      FDest.Groups.Add(G);
  end;

var
  G: TLegacyGroup;
begin
  for G in FSource.Groups do
    Add(G);
  for G in FSource.Selections do
    Add(G);
end;

{ --- Werte --- }

procedure TImporter.Convert(Scene: TScene; const M: TMapped; const Raw: TDictionary<Integer, TLegacyValue>);
var
  P: TPair<Integer, TLegacyValue>;
  T: TFixtureType;
  C: TFixtureChannel;
  Fine: Boolean;
  Low: TLegacyValue;
  V: Double;
  Main, Range, FadeMs, DelayMs: Integer;

  procedure Put(const Key: string; Value: Double);
  begin
    if M.Cell >= 0 then
      Scene.SetValue(M.Fixture.Id, Key + '@' + (M.Cell + 1).ToString, Clamp01(Value), FadeMs, DelayMs)
    else
      Scene.SetValue(M.Fixture.Id, Key, Clamp01(Value), FadeMs, DelayMs);
  end;

begin
  T := M.Fixture.FixtureType;
  for P in Raw do
  begin
    C := T.ChannelAt(P.Key, Fine);
    if (C = nil) or Fine then
      Continue; // Feinwerte kommen mit ihrem Hauptkanal
    FadeMs := CleanTime(P.Value.FadeMs);
    DelayMs := Max(0, CleanTime(P.Value.DelayMs));
    V := P.Value.Value / 255;
    if (C.FineOffset >= 0) and Raw.TryGetValue(C.FineOffset, Low) then
      V := (P.Value.Value * 256 + Low.Value) / 65535;
    Main := C.MainRange;
    if Main < 0 then
    begin
      Put(C.Key, V);
      Continue;
    end;
    // Helligkeit und Farben zählen in Version 6 innerhalb ihres Regelbereichs
    Range := C.RangeAt(V);
    if C.HasExtra then
      if (Range >= 0) and (Range <> Main) then
      begin
        Put(C.Key + ExtraSuffix, V);
        Continue;
      end
      else
        Put(C.Key + ExtraSuffix, 0);
    Put(C.Key, C.Ranges[Main].LevelOf(V));
  end;
end;

procedure TImporter.ConvertDevice(Scene: TScene; const D: TLegacyDeviceValues; Level: Double);
var
  Raw: TDictionary<Integer, TLegacyValue>;

  function Value(V: TLegacyValue; const Kind: string): TLegacyValue;
  begin
    Result := V;
    if V.Random then
      Result.Value := NextRandom(V.Value + 1);
    if (Level < 1) and (KindFromRaw(Kind) in ScaledKinds) then
      Result.Value := Round(Result.Value * Level);
  end;

  procedure Members(Group: Integer; Depth: Integer);
  var
    Id, Kind: string;
    M: TMapped;
    V: TLegacyValue;
    I, G: Integer;
  begin
    for Id in FSource.Groups[Group].DeviceIds do
      if FMap.TryGetValue(Id, M) then
      begin
        Raw.Clear;
        for V in D.Values do
          if V.Channel <= High(LegacyChannelNames) then
          begin
            Kind := LegacyChannelNames[V.Channel];
            for I := 0 to High(FSource.Devices[M.Device].Channels) do
              if FSource.Devices[M.Device].Channels[I].Kind = Kind then
                Raw.AddOrSetValue(I, Value(V, Kind));
          end;
        Convert(Scene, M, Raw);
      end
      else if (Depth < 4) and FGroups.TryGetValue(Id, G) then
        Members(G, Depth + 1);
  end;

var
  M: TMapped;
  V: TLegacyValue;
  G: Integer;
begin
  Raw := TDictionary<Integer, TLegacyValue>.Create;
  try
    if FMap.TryGetValue(D.Id, M) then
    begin
      for V in D.Values do
        if V.Channel <= High(FSource.Devices[M.Device].Channels) then
          Raw.AddOrSetValue(V.Channel, Value(V, FSource.Devices[M.Device].Channels[V.Channel].Kind));
      Convert(Scene, M, Raw);
    end
    else if FGroups.TryGetValue(D.Id, G) then
      Members(G, 0)
    else if D.Values <> nil then
      Drop(Tr('Werte für gelöschte Geräte'), Length(D.Values));
  finally
    Raw.Free;
  end;
end;

procedure TImporter.MergeCells(Scene: TScene);
var
  Lists: TObjectDictionary<string, TList<Integer>>;
  Order: TStringList;
  I, At: Integer;
  Key: string;
  L: TList<Integer>;
  V, First: TSceneValue;
  Same: Boolean;
  F: TFixture;
  Result_: TArray<TSceneValue>;
begin
  // Haben alle Zellen denselben Wert, genügt ein Eintrag für das ganze Gerät
  Lists := TObjectDictionary<string, TList<Integer>>.Create([doOwnsValues]);
  Order := TStringList.Create;
  try
    for I := 0 to High(Scene.Values) do
    begin
      V := Scene.Values[I];
      At := Pos('@', V.Attribute);
      Key := V.FixtureId + '|';
      if At > 0 then
        Key := Key + Copy(V.Attribute, 1, At - 1) + '@'
      else
        Key := Key + V.Attribute;
      if not Lists.TryGetValue(Key, L) then
      begin
        L := TList<Integer>.Create;
        Lists.Add(Key, L);
        Order.Add(Key);
      end;
      L.Add(I);
    end;
    Result_ := nil;
    for Key in Order do
    begin
      L := Lists[Key];
      First := Scene.Values[L[0]];
      F := FDest.FindFixture(First.FixtureId);
      Same := Key.EndsWith('@') and (F <> nil) and (L.Count = F.FixtureType.CellCount);
      if Same then
        for I in L do
          Same := Same and SameValue(Scene.Values[I].Value, First.Value, 1E-6) and
            (Scene.Values[I].FadeMs = First.FadeMs) and (Scene.Values[I].DelayMs = First.DelayMs);
      if Same then
      begin
        First.Attribute := Copy(First.Attribute, 1, Pos('@', First.Attribute) - 1);
        Result_ := Result_ + [First];
      end
      else
        for I in L do
          Result_ := Result_ + [Scene.Values[I]];
    end;
    Scene.Values := Result_;
  finally
    Order.Free;
    Lists.Free;
  end;
end;

function TImporter.LookValues(const Look: TLegacyLook; Level: Double): TArray<TSceneValue>;
var
  S: TScene;
  D: TLegacyDeviceValues;
begin
  S := TScene.Create;
  try
    for D in Look.Devices do
      ConvertDevice(S, D, Level);
    MergeCells(S);
    Result := S.Values;
  finally
    S.Free;
  end;
  Drop(Tr('Befehle innerhalb von Szenen und Schritten'), Length(Look.Commands));
end;

{ --- Szenen und Abläufe --- }

procedure TImporter.Keep(Item: TShowItem; const Old: TLegacyItem);
begin
  Item.Name := Old.Name;
  if Item.Name = '' then
    Item.Name := Tr('Ohne Namen');
  Item.Category := Old.Category;
  FDest.AddItem(Item);
  if not IsNoId(Old.Id) then
    FItems.AddOrSetValue(Old.Id, Item.Id);
end;

function TImporter.NewScene(const Item: TLegacyItem; FadeMs: Integer): TScene;
begin
  Result := TScene.Create;
  Result.FadeMs := Max(0, FadeMs);
  Result.ReleaseMs := Result.FadeMs;
  Keep(Result, Item);
end;

procedure TImporter.AddScenes;
var
  S: TLegacySimpleScene;
  D: TLegacyDeviceScene;
  P: TLegacyPreset;
  Scene: TScene;
  I, Address: Integer;
  At: TPoint;
  M: TMapped;
  Raw: TObjectDictionary<Integer, TDictionary<Integer, TLegacyValue>>;
  Values: TDictionary<Integer, TLegacyValue>;
  V: TLegacyValue;
  Pair: TPair<Integer, TDictionary<Integer, TLegacyValue>>;
  Extra: TLegacyDevice;
begin
  for D in FSource.DeviceScenes do
    NewScene(D.Item, D.FadeMs).Values := LookValues(D.Look);

  for S in FSource.SimpleScenes do
  begin
    Scene := NewScene(S.Item, S.FadeMs);
    Raw := TObjectDictionary<Integer, TDictionary<Integer, TLegacyValue>>.Create([doOwnsValues]);
    try
      for I := 0 to High(S.Channels) do
      begin
        Address := S.Channels[I];
        if not FAddress.TryGetValue(Address, At) then
        begin
          if S.Values[I] = 0 then
            Continue;
          // Früher genügte ein Kanal ohne Gerät
          Extra := Default(TLegacyDevice);
          Extra.Item.Id := 'Kanal ' + Address.ToString;
          if Address <= Length(FSource.ChannelNames) then
            Extra.Item.Name := FSource.ChannelNames[Address - 1];
          if Extra.Item.Name = '' then
            Extra.Item.Name := Extra.Item.Id;
          Extra.DeviceFile := 'Dimmer';
          Extra.Vendor := 'Generic';
          Extra.Address := Address;
          SetLength(Extra.Channels, 1);
          Extra.Channels[0].Kind := 'dimmer';
          Extra.Channels[0].Name := Tr('Dimmer');
          Extra.Channels[0].MaxValue := 255;
          Extra.Channels[0].Fade := True;
          FSource.Devices := FSource.Devices + [Extra];
          M.Fixture := FDest.AddFixture(TypeFor(Extra, 1), Extra.Item.Name,
            (Address - 1) div UniverseSize, (Address - 1) mod UniverseSize);
          M.Cell := -1;
          M.Device := High(FSource.Devices);
          FMap.Add(Extra.Item.Id, M);
          At := TPoint.Create(M.Device, 0);
          FAddress.Add(Address, At);
        end;
        if not Raw.TryGetValue(At.X, Values) then
        begin
          Values := TDictionary<Integer, TLegacyValue>.Create;
          Raw.Add(At.X, Values);
        end;
        V := Default(TLegacyValue);
        V.Value := S.Values[I];
        V.FadeMs := -1;
        // Hier stehen fertige DMX-Werte, die Spiegelung ist schon enthalten
        if (FSource.Devices[At.X].InvertPan and FSource.Devices[At.X].Channels[At.Y].Kind.StartsWith('pan')) or
          (FSource.Devices[At.X].InvertTilt and FSource.Devices[At.X].Channels[At.Y].Kind.StartsWith('tilt')) then
          V.Value := 255 - V.Value;
        Values.AddOrSetValue(At.Y, V);
      end;
      for Pair in Raw do
        if FMap.TryGetValue(FSource.Devices[Pair.Key].Item.Id, M) then
          Convert(Scene, M, Pair.Value);
      MergeCells(Scene);
    finally
      Raw.Free;
    end;
  end;

  for P in FSource.Presets do
    AddPreset(P);
end;

procedure TImporter.AddPreset(const P: TLegacyPreset);
var
  S: TScene;
  Id: string;
  M: TMapped;
  G, Color: Integer;
  Ids: TArray<string>;
  A: TAttributeValue;
  L: TLightCell;
  T: TFixtureType;

  procedure Put(const Kind: TChannelKind; Value: Double);
  var
    C: TFixtureChannel;
  begin
    C := T.FindKind(Kind);
    if (C <> nil) and (Value >= 0) then
      S.SetValue(M.Fixture.Id, C.Key, Clamp01(Value));
  end;

begin
  if P.DeviceIds = nil then
  begin
    // Vorgaben für die gerade gewählten Geräte gibt es in Version 6 nicht
    Drop(Tr('Presets ohne feste Geräte'));
    Exit;
  end;
  S := NewScene(P.Item, 0);
  Ids := nil;
  for Id in P.DeviceIds do
    if FGroups.TryGetValue(Id, G) then
      Ids := Ids + FSource.Groups[G].DeviceIds
    else
      Ids := Ids + [Id];
  for Id in Ids do
    if FMap.TryGetValue(Id, M) then
    begin
      T := M.Fixture.FixtureType;
      Color := Max(0, SwapColor(P.Color));
      for A in ColorToAttributes(T, TRGB.FromInt(Color)) do
        S.SetValue(M.Fixture.Id, A.Attribute, A.Value);
      // Beide in der Mitte war die Voreinstellung und hieß "nicht verwendet"
      if (P.Pan shr 8 <> 128) or (P.Tilt shr 8 <> 128) then
      begin
        Put(ckPan, P.Pan / 65535);
        Put(ckTilt, P.Tilt / 65535);
      end;
      Put(ckDimmer, P.Dimmer / 255);
      Put(ckFocus, P.Focus / 255);
      Put(ckIris, P.Iris / 255);
      if P.Shutter = 255 then
      begin
        L.Fixture := M.Fixture;
        L.Cell := -1;
        for A in LightValues(L, TRGB.FromInt($FFFFFF)) do
          if A.Attribute.StartsWith('shutter') then
            S.SetValue(M.Fixture.Id, A.Attribute, A.Value);
      end;
    end;
end;

function TImporter.AddColorScene(const Id: string): string;
var
  C: TLegacyColorScene;
  D: TLegacyDevice;
  M: TMapped;
  S: TScene;
  A: TAttributeValue;
  F: TList<TFixture>;

  procedure Put(Kind: TChannelKind; Value: Integer);
  var
    Ch: TFixtureChannel;
  begin
    Ch := M.Fixture.FixtureType.FindKind(Kind);
    if (Ch <> nil) and (Value >= 0) then
      S.SetValue(M.Fixture.Id, Ch.Key, Clamp01(Value / 255));
  end;

begin
  Result := '';
  for C in FSource.ColorScenes do
    if C.Item.Id = Id then
    begin
      S := NewScene(C.Item, C.FadeMs);
      F := TList<TFixture>.Create;
      try
        for D in FSource.Devices do
          if D.AutoColor and FMap.TryGetValue(D.Item.Id, M) and not F.Contains(M.Fixture) and
            CanSetColor(M.Fixture.FixtureType) then
          begin
            F.Add(M.Fixture);
            for A in ColorToAttributes(M.Fixture.FixtureType, TRGB.Create(C.R / 255, C.G / 255, C.B / 255)) do
              S.SetValue(M.Fixture.Id, A.Attribute, A.Value);
            Put(ckAmber, C.A);
            Put(ckWhite, C.W);
          end;
      finally
        F.Free;
      end;
      Exit(S.Id);
    end;
end;

procedure TImporter.AddMoves;
type
  TAxis = record
    Used, FromX, Invert: Boolean;
    Center, Size: Double; // 0..1
  end;
var
  Fig: TLegacyFigure;
  E: TEffect;
  Pan, Tilt, Dim: TAxis;
  Offsets: TArray<Integer>;

  /// Punkt der Figur in einer Richtung, -1..1
  function Point(const A: TAxis; Index: Integer): Double;
  begin
    if not A.Used then
      Exit(0);
    if A.FromX then
      Result := (Fig.X[Index] - 200) / 200
    else
      Result := (Fig.Y[Index] - 200) / 200;
    if A.Invert then
      Result := -Result;
    Result := EnsureRange(Result, -1, 1);
  end;

  /// Merkt sich, wie die Figur auf einen Kanal wirkt. Liefert False, wenn es für
  /// diese Kanalart keine Bewegung gibt.
  function Apply(const C: TLegacyMoveChannel; Kind: TChannelKind): Boolean;
  var
    A: TAxis;
  begin
    A.Used := True;
    A.FromX := C.UseX;
    if C.UseX then
    begin
      A.Invert := C.InvertX;
      A.Center := 0.5 + (C.CenterX - 800) / 400;
      A.Size := C.ScaleX / 10000;
    end
    else
    begin
      A.Invert := C.InvertY;
      A.Center := 0.5 + (C.CenterY - 800) / 400;
      A.Size := C.ScaleY / 10000;
    end;
    A.Center := Clamp01(A.Center);
    A.Size := Clamp01(A.Size);
    Result := True;
    case Kind of
      ckPan: if not Pan.Used then Pan := A;
      ckTilt: if not Tilt.Used then Tilt := A;
    else
      Result := Kind in ScaledKinds;
      if Result and not Dim.Used then
        Dim := A;
    end;
  end;

  procedure AddDevice(const M: TMapped; const D: TLegacyMoveDevice; Group: Boolean);
  var
    I, K: Integer;
    Channels: TArray<TLegacyChannel>;
    Kind: string;
    Found: Boolean;
  begin
    Channels := FSource.Devices[M.Device].Channels;
    Found := False;
    for I := 0 to High(D.Channels) do
    begin
      if not D.Channels[I].Active or not (D.Channels[I].UseX or D.Channels[I].UseY) then
        Continue;
      Kind := '';
      if Group then
      begin
        // Gruppen haben für jede Kanalart eine feste Stelle
        if I <= High(LegacyChannelNames) then
          for K := 0 to High(Channels) do
            if Channels[K].Kind = LegacyChannelNames[I] then
              Kind := Channels[K].Kind;
      end
      else if I <= High(Channels) then
        Kind := Channels[I].Kind;
      if (Kind = '') or not Apply(D.Channels[I], KindFromRaw(Kind)) then
        Continue;
      if not Found then
        Offsets := Offsets + [D.Channels[I].Offset];
      Found := True;
      if not HasId(E.FixtureIds, M.Fixture.Id) then
        E.FixtureIds := E.FixtureIds + [M.Fixture.Id];
    end;
  end;

var
  Move: TLegacyMoveScene;
  D: TLegacyMoveDevice;
  M: TMapped;
  I, G, Count: Integer;
  Id: string;
begin
  for Move in FSource.MoveScenes do
  begin
    Fig := Default(TLegacyFigure);
    for I := 0 to High(FSource.Figures) do
      if FSource.Figures[I].Id = Move.FigureId then
        Fig := FSource.Figures[I];
    if Length(Fig.X) < 2 then
    begin
      Drop(Tr('Bewegungsszenen ohne Figur'));
      Continue;
    end;
    E := TEffect.Create;
    Pan := Default(TAxis);
    Tilt := Default(TAxis);
    Dim := Default(TAxis);
    Offsets := nil;
    for D in Move.Devices do
      if FMap.TryGetValue(D.Id, M) then
        AddDevice(M, D, False)
      else if FGroups.TryGetValue(D.Id, G) then
        for Id in FSource.Groups[G].DeviceIds do
          if FMap.TryGetValue(Id, M) then
            AddDevice(M, D, True);
    if not Pan.Used and not Tilt.Used and not Dim.Used then
    begin
      Drop(Tr('Bewegungsszenen ohne passende Geräte'));
      E.Free;
      Continue;
    end;
    if Pan.Used or Tilt.Used then
    begin
      E.Target := etPosition;
      E.Shape := esCustom;
      Count := Min(MaxFigurePoints, Length(Fig.X));
      for I := 0 to Count - 1 do
      begin
        G := I * Length(Fig.X) div Count;
        E.Points := E.Points + [TPathPoint.Create(Point(Pan, G), Point(Tilt, G))];
      end;
      E.SizePan := Pan.Size;
      E.SizeTilt := Tilt.Size;
      // Bewegt sich nur eine Achse, bleibt die andere, wo sie ist
      E.FixedCenter := not Move.Relative and Pan.Used and Tilt.Used;
      E.CenterPan := Pan.Center;
      E.CenterTilt := Tilt.Center;
    end
    else
    begin
      E.Target := etDimmer;
      E.Shape := esWave;
      E.Low := Clamp01(Dim.Center - Dim.Size / 2);
      E.High := Clamp01(Dim.Center + Dim.Size / 2);
    end;
    E.Spread := 0;
    if Length(Offsets) > 1 then
      E.Spread := Clamp01(Abs(Offsets[1] - Offsets[0]) * Length(Offsets) / Length(Fig.X));
    E.CycleMs := Max(100, Move.LengthMs);
    E.OnBeat := Move.OnBeat;
    Keep(E, Move.Item);
  end;
end;

procedure TImporter.CompleteSteps(S: TSequence; Endless: Boolean);
var
  Current: TDictionary<string, TSceneValue>;
  I, Round_: Integer;
  V: TSceneValue;
  P: TPair<string, TSceneValue>;
  Own: TDictionary<string, Boolean>;
  Id, Key: string;
  Scene: TScene;
  NeedsRound: Boolean;
begin
  // Alte Schritte änderten nur einzelne Kanäle, alles andere blieb stehen
  Current := TDictionary<string, TSceneValue>.Create;
  Own := TDictionary<string, Boolean>.Create;
  try
    NeedsRound := Endless and (Length(S.Steps) > 1);
    for Round_ := 0 to Ord(NeedsRound) do
      for I := 0 to High(S.Steps) do
      begin
        Own.Clear;
        for Id in S.Steps[I].SceneIds do
        begin
          Scene := FDest.FindScene(Id);
          if Scene <> nil then
            for V in Scene.Values do
            begin
              Key := V.FixtureId + '|' + V.Attribute;
              Own.AddOrSetValue(Key, True);
              Current.AddOrSetValue(Key, V);
            end;
        end;
        for V in S.Steps[I].Values do
        begin
          Key := V.FixtureId + '|' + V.Attribute;
          Own.AddOrSetValue(Key, True);
          Current.AddOrSetValue(Key, V);
        end;
        // Im ersten Durchlauf einer Schleife ist der Endstand noch nicht bekannt
        if NeedsRound and (Round_ = 0) then
          Continue;
        for P in Current do
          if not Own.ContainsKey(P.Key) then
          begin
            V := P.Value;
            V.FadeMs := -1;
            V.DelayMs := 0;
            S.Steps[I].Values := S.Steps[I].Values + [V];
          end;
      end;
  finally
    Own.Free;
    Current.Free;
  end;
end;

procedure TImporter.AddSequences;
var
  Old: TLegacySequence;
  S: TSequence;
  Step: TSequenceStep;
  O: TLegacyStep;
  Id, NewId_: string;
  Factor: Double;
  Wait, Copies, K, Lost: Integer;
  Beat, AnyRandom: Boolean;
  D: TLegacyDeviceValues;
  V: TLegacyValue;
begin
  for Old in FSource.Sequences do
  begin
    S := TSequence.Create;
    // Tempo 128 war normal. Es galt nur für die Wartezeit, deshalb steckt es dort.
    Factor := (256 - EnsureRange(Old.Speed, 0, 255)) / 128;
    Beat := Old.Steps <> nil;
    AnyRandom := False;
    for O in Old.Steps do
    begin
      Beat := Beat and not O.Timed and (O.Beats > 0);
      for D in O.Look.Devices do
        for V in D.Values do
          AnyRandom := AnyRandom or V.Random;
    end;
    S.OnBeat := Beat;
    // Zufallswerte: mehrere Durchgänge mit verschiedenen Werten
    Copies := 1;
    if AnyRandom and Old.Endless then
      Copies := Max(1, RandomVariants div Length(Old.Steps));
    Lost := 0;
    for K := 1 to Copies do
      for O in Old.Steps do
      begin
        Wait := Max(MinStepMs, Round(Min(O.WaitMs, MaxTimelineMs) * Factor));
        Step := TSequenceStep.Create(EnsureRange(O.FadeMs, 0, Wait), 0);
        Step.HoldMs := Wait - Step.FadeMs;
        Step.Name := O.Name;
        Step.Beats := Max(1, O.Beats);
        if O.Kind <> 0 then
          for Id in O.Ids do
            for NewId_ in Resolve(Id) do
              if FDest.FindScene(NewId_) <> nil then
                Step.SceneIds := Step.SceneIds + [NewId_]
              else
                Inc(Lost)
        else
          Step.Values := LookValues(O.Look, Old.Level / 255);
        S.Steps := S.Steps + [Step];
      end;
    Drop(Tr('Abläufe innerhalb von Sequenzen'), Lost div Copies);
    CompleteSteps(S, Old.Endless);
    if Old.Mode <= Byte(Ord(High(TSequenceMode))) then
      S.Mode := TSequenceMode(Old.Mode);
    S.Loops := 0;
    if not Old.Endless then
      S.Loops := Max(1, Old.Loops);
    if not IsNoId(Old.StartScene) or not IsNoId(Old.StopScene) then
      Drop(Tr('Start- und Stoppszenen von Effekten'));
    Keep(S, Old.Item);
  end;
end;

procedure TImporter.AddNodes;
var
  Old: TLegacyNodeSet;
  K: TLegacyNode;
  N: TNodeSet;
  L: TLightNode;
  Zoom, Reach: Double;
  Max_: Integer;
begin
  for Old in FSource.NodeSets do
  begin
    if Old.Nodes = nil then
      Continue; // leere Vorlage
    N := TNodeSet.Create;
    N.FadeMs := Max(0, Old.FadeMs);
    Zoom := 1 / (1 - EnsureRange(Old.Zoom, 0, 9) / 10);
    // Bis hierhin wirkte ein Punkt, in Teilen der Bühnendiagonale
    Reach := 1 - EnsureRange((254000 - Old.Stretching) / 1000 / 255, 0, 0.95);
    for K in Old.Nodes do
    begin
      L := Default(TLightNode);
      L.Name := K.Name;
      // Bildpunkte; PlaceDevices rechnet in Meter um
      L.X := K.X * Zoom + 16;
      L.Y := K.Y * Zoom + 16;
      L.Radius := Reach * Hypot(Max(400, FSource.StageWidth), Max(300, FSource.StageHeight));
      Max_ := Max(K.R, Max(K.G, K.B));
      L.Color := (K.R shl 16) or (K.G shl 8) or K.B;
      L.Level := 1;
      if K.UseDimmer then
        L.Level := K.Dimmer / 255;
      if K.UseW then
        L.White := K.W / 255;
      if K.UseA then
        L.Amber := K.A / 255;
      if (Max_ = 0) and (L.White = 0) and (L.Amber = 0) then
        L.Level := 0;
      N.Nodes := N.Nodes + [L];
    end;
    Keep(N, Old.Item);
  end;
end;

function TImporter.FindCombination(const Id: string): Integer;
begin
  for Result := 0 to High(FSource.Combinations) do
    if FSource.Combinations[Result].Item.Id = Id then
      Exit;
  Result := -1;
end;

function TImporter.FindCommand(const Id: string): Integer;
begin
  for Result := 0 to High(FSource.CommandScenes) do
    if FSource.CommandScenes[Result].Item.Id = Id then
      Exit;
  Result := -1;
end;

function TImporter.Resolve(const Id: string): TArray<string>;
var
  I, K: Integer;
  S, NewId_: string;
begin
  Result := nil;
  if IsNoId(Id) or FBusy.Contains(Id) then
    Exit;
  FBusy.Add(Id);
  try
    K := FindCombination(Id);
    if K >= 0 then
    begin
      // Was dort beendet wurde, endet jetzt von selbst, weil es nicht mehr dazugehört
      for I := 0 to High(FSource.Combinations[K].Ids) do
        if not FSource.Combinations[K].Stops[I] then
          for S in Resolve(FSource.Combinations[K].Ids[I]) do
            if not HasId(Result, S) then
              Result := Result + [S];
      Exit;
    end;
    K := FindCommand(Id);
    if K >= 0 then
    begin
      if (FSource.CommandScenes[K].Command.Ids <> nil) and
        ((FSource.CommandScenes[K].Command.Kind = CmdSceneStart) or
        (FSource.CommandScenes[K].Command.Kind = CmdSceneToggle) or
        (FSource.CommandScenes[K].Command.Kind = CmdEffectStart)) then
        Result := Resolve(FSource.CommandScenes[K].Command.Ids[0]);
      Exit;
    end;
    if FItems.TryGetValue(Id, NewId_) then
      Exit(TArray<string>.Create(NewId_));
    // Automatikszenen liegen jedem alten Projekt bei, übernommen werden nur benutzte
    NewId_ := AddColorScene(Id);
    if NewId_ <> '' then
      Result := [NewId_];
  finally
    FBusy.Remove(Id);
  end;
end;

function TImporter.ResolveOne(const Id: string): string;
var
  List: TArray<string>;
begin
  if FItems.TryGetValue(Id, Result) then
    Exit;
  List := Resolve(Id);
  if Length(List) = 1 then
    Result := List[0]
  else
    Result := '';
end;

procedure TImporter.AddCombinations;
var
  Old: TLegacyCombination;
  List: TArray<string>;
  Id: string;
  OnlyScenes: Boolean;
  S, Part: TScene;
  V: TSceneValue;
  L: TCueList;
  Q: TCue;
begin
  for Old in FSource.Combinations do
  begin
    List := Resolve(Old.Item.Id);
    if List = nil then
    begin
      Drop(Tr('Leere Kombinationen'));
      Continue;
    end;
    OnlyScenes := True;
    for Id in List do
      OnlyScenes := OnlyScenes and (FDest.FindScene(Id) <> nil);
    if OnlyScenes then
    begin
      S := NewScene(Old.Item, 0);
      for Id in List do
      begin
        Part := FDest.FindScene(Id);
        S.FadeMs := Max(S.FadeMs, Part.FadeMs);
        for V in Part.Values do
          if V.FadeMs >= 0 then
            S.SetValue(V.FixtureId, V.Attribute, V.Value, V.FadeMs, V.DelayMs)
          else
            S.SetValue(V.FixtureId, V.Attribute, V.Value, Part.FadeMs, V.DelayMs);
      end;
      S.ReleaseMs := S.FadeMs;
      Continue;
    end;
    L := TCueList.Create;
    Q := TCue.Create(Old.Item.Name);
    Q.ItemIds := List;
    Q.FadeMs := -1;
    Q.FollowMs := -1;
    L.Cues := [Q];
    Keep(L, Old.Item);
  end;
end;

procedure TImporter.AddCueLists;
var
  Old: TLegacyCueList;
  C: TLegacyCue;
  L: TCueList;
  Q: TCue;
  Items: TArray<string>;
  Item: TShowItem;
  Name, Id: string;
  K: Integer;
  H: TLegacyItem;
begin
  for Old in FSource.CueLists do
  begin
    if Old.Cues = nil then
      Continue;
    L := TCueList.Create;
    for C in Old.Cues do
    begin
      Items := Resolve(C.Id);
      Name := '';
      if FItems.TryGetValue(C.Id, Id) then
        Name := FDest.FindItem(Id).Name;
      K := FindCommand(C.Id);
      if (Name = '') and (K >= 0) then
        Name := FSource.CommandScenes[K].Item.Name;
      if (Name = '') and (Items <> nil) then
      begin
        Item := FDest.FindItem(Items[0]);
        Name := Item.Name;
      end;
      if Items = nil then
        Drop(Tr('Cues ohne übertragbaren Inhalt (bleiben als leerer Cue erhalten)'));
      Q := TCue.Create(Name);
      Q.Comment := C.Text;
      Q.ItemIds := Items;
      if C.UseFade then
        Q.FadeMs := Max(0, C.FadeMs)
      else
        Q.FadeMs := -1;
      Q.FollowMs := Max(-1, C.LiveMs);
      L.Cues := L.Cues + [Q];
    end;
    H := Default(TLegacyItem);
    H.Name := Old.Name;
    Keep(L, H);
  end;
end;

{ --- Zeitleisten --- }

function TImporter.MusicFile(const FileName: string): string;
var
  P: Integer;
  Name: string;
  Pair: TPair<string, TBytes>;
begin
  Result := FileName;
  P := Pos('\projecttemp\', FileName.ToLower);
  Name := '';
  if P > 0 then
    Name := Copy(FileName, P + Length('\ProjectTemp\'), MaxInt);
  // Lag die Musik im alten Projekt, bekommt sie einen eigenen Ordner
  for Pair in FSource.Files do
    if SameText(Pair.Key, Name) or ((P > 0) or not TFile.Exists(FileName)) and
      SameText(ExtractFileName(Pair.Key), ExtractFileName(FileName)) then
    begin
      if FOptions.MediaFolder = '' then
        Exit(ExtractFileName(FileName));
      Result := System.IOUtils.TPath.Combine(FOptions.MediaFolder, ExtractFileName(Pair.Key));
      if not TFile.Exists(Result) then
      begin
        try
          ForceDirectories(FOptions.MediaFolder);
          TFile.WriteAllBytes(Result, Pair.Value);
        except
          on E: Exception do
            FMessages.Warning(Format(Tr('Die Musikdatei "%s" konnte nicht gespeichert werden: %s'),
              [ExtractFileName(Result), E.Message]));
        end;
      end;
      Exit;
    end;
end;

function TImporter.LengthOf(const FileName: string): Integer;
begin
  Result := 0;
  if Assigned(FOptions.AudioLength) then
    Result := FOptions.AudioLength(FileName);
  if Result <= 0 then
    FMessages.Warning(Format(Tr('Die Musikdatei "%s" wurde nicht gefunden. Lege sie neben die neue ' +
      'Projektdatei oder ordne sie unter "Abläufe" neu zu.'), [ExtractFileName(FileName)]));
end;

function TImporter.Attributes(const ItemId: string): TArray<string>;

  function KeysOf(const Values: TArray<TSceneValue>): TArray<string>;
  var
    I: Integer;
  begin
    SetLength(Result, Length(Values));
    for I := 0 to High(Values) do
      Result[I] := Values[I].FixtureId + '|' + Values[I].Attribute;
  end;

var
  Item: TShowItem;
  Step: TSequenceStep;
  Id: string;
begin
  Result := nil;
  Item := FDest.FindItem(ItemId);
  if Item is TScene then
    Result := KeysOf(TScene(Item).Values)
  else if Item is TSequence then
    for Step in TSequence(Item).Steps do
    begin
      Result := Result + KeysOf(Step.Values);
      for Id in Step.SceneIds do
        Result := Result + Attributes(Id);
    end
  else if (Item is TEffect) and (TEffect(Item).Target in [etPosition, etDimmer]) then
    for Id in TEffect(Item).FixtureIds do
      if TEffect(Item).Target = etDimmer then
        Result := Result + [Id + '|dimmer']
      else
        Result := Result + [Id + '|pan', Id + '|tilt']
  else
    Result := [AnyAttribute];
end;

procedure TImporter.PlanTracks(T: TTimeline; const Events: TArray<TPlannedEvent>; TotalMs: Integer);
type
  TKeys = TDictionary<string, Boolean>;
var
  Plan: TList<TPlannedClip>;
  Keys: TObjectDictionary<string, TKeys>;

  function KeysOf(const ItemId: string): TKeys;
  var
    S: string;
  begin
    if Keys.TryGetValue(ItemId, Result) then
      Exit;
    Result := TKeys.Create;
    Keys.Add(ItemId, Result);
    for S in Attributes(ItemId) do
      Result.AddOrSetValue(S, True);
  end;

  function Conflict(const A, B: string): Boolean;
  var
    S: string;
  begin
    if KeysOf(A).ContainsKey(AnyAttribute) or KeysOf(B).ContainsKey(AnyAttribute) then
      Exit(True);
    for S in KeysOf(A).Keys do
      if KeysOf(B).ContainsKey(S) then
        Exit(True);
    Result := False;
  end;

  /// Alle Werte der Szene sind durch spätere Szenen überschrieben. Laufende Effekte
  /// und Sequenzen endeten früher nur durch einen Stoppbefehl.
  function EndOf(Index: Integer; const ItemId: string): Integer;
  var
    K: Integer;
    Open: TKeys;
    Id, S: string;
  begin
    Open := nil;
    try
      if FDest.FindScene(ItemId) <> nil then
        Open := TKeys.Create(KeysOf(ItemId));
      for K := Index + 1 to High(Events) do
      begin
        if HasId(Events[K].Items, ItemId) then
          Exit(Events[K].StartMs);
        if (Open = nil) or Events[K].Stop then
          Continue;
        for Id in Events[K].Items do
          if FDest.FindScene(Id) <> nil then
            for S in KeysOf(Id).Keys do
              Open.Remove(S);
        if Open.Count = 0 then
          // Der Nachfolger blendet ein, solange bleibt der alte Wert darunter stehen
          Exit(Min(TotalMs, Events[K].StartMs + Events[K].FadeMs));
      end;
      Result := TotalMs;
    finally
      Open.Free;
    end;
  end;

  function LaneFree(Before, Lane, StartMs: Integer): Boolean;
  var
    K: Integer;
  begin
    for K := 0 to Before - 1 do
      if (Plan[K].Lane = Lane) and (Plan[K].EndMs > StartMs) then
        Exit(False);
    Result := True;
  end;

var
  C, Other: TPlannedClip;
  I, K, Lanes: Integer;
  Item: string;
  Tracks: TArray<TTrack>;
  Clip: TClip;
begin
  Keys := TObjectDictionary<string, TKeys>.Create([doOwnsValues]);
  Plan := TList<TPlannedClip>.Create;
  try
    for I := 0 to High(Events) do
      if not Events[I].Stop then
        for Item in Events[I].Items do
        begin
          if FDest.FindItem(Item) is TAudioScene then
          begin
            Drop(Tr('Audioszenen innerhalb von Zeitleisten'));
            Continue;
          end;
          C.StartMs := Events[I].StartMs;
          C.FadeMs := Events[I].FadeMs;
          C.ItemId := Item;
          C.Lane := 0;
          C.EndMs := EndOf(I, Item);
          if C.EndMs - C.StartMs >= MinClipMs then
            Plan.Add(C);
        end;

    // Was dieselben Kanäle später übernimmt, liegt auf einer höheren Spur
    Lanes := 1;
    for I := 0 to Plan.Count - 1 do
    begin
      C := Plan[I];
      for K := 0 to I - 1 do
        if (Plan[K].EndMs > C.StartMs) and (Plan[K].Lane >= C.Lane) and
          Conflict(Plan[K].ItemId, C.ItemId) then
          C.Lane := Plan[K].Lane + 1;
      while (C.Lane < MaxLanes) and not LaneFree(I, C.Lane, C.StartMs) do
        Inc(C.Lane);
      if C.Lane >= MaxLanes then
      begin
        C.Lane := MaxLanes - 1;
        for K := 0 to I - 1 do
          if (Plan[K].Lane = C.Lane) and (Plan[K].EndMs > C.StartMs) then
          begin
            Other := Plan[K];
            Other.EndMs := C.StartMs;
            Plan[K] := Other;
          end;
      end;
      Plan[I] := C;
      Lanes := Max(Lanes, C.Lane + 1);
    end;

    Tracks := nil;
    for I := 1 to Lanes do
      Tracks := Tracks + [TTrack.Create(Format(Tr('Licht %d'), [I]), False)];
    for C in Plan do
      if C.EndMs - C.StartMs >= MinClipMs then
      begin
        Clip := TClip.Create(C.StartMs, C.EndMs - C.StartMs);
        Clip.ItemId := C.ItemId;
        Clip.FadeInMs := EnsureRange(C.FadeMs, 0, Clip.LengthMs);
        K := Lanes - 1 - C.Lane; // die oberste Spur gewinnt
        Tracks[K].Clips := Tracks[K].Clips + [Clip];
      end;
    T.Tracks := Tracks + T.Tracks;
  finally
    Plan.Free;
    Keys.Free;
  end;
end;

procedure TImporter.AddTimelines;

  procedure Sort(var List: TArray<TPlannedEvent>);
  var
    I, K: Integer;
    X: TPlannedEvent;
  begin
    // Einfügen, damit gleichzeitige Einträge ihre Reihenfolge behalten
    for I := 1 to High(List) do
    begin
      X := List[I];
      K := I;
      while (K > 0) and (List[K - 1].StartMs > X.StartMs) do
      begin
        List[K] := List[K - 1];
        Dec(K);
      end;
      List[K] := X;
    end;
  end;

var
  Show: TLegacyAudioShow;
  Layer: TLegacyAudioLayer;
  E: TLegacyAudioEvent;
  Sound: TLegacyAudioScene;
  Audio: TAudioScene;
  Old: TLegacyTimeList;
  Time: TLegacyTimeEntry;
  T: TTimeline;
  Track: TTrack;
  Clip: TClip;
  P: TPlannedEvent;
  Events: TArray<TPlannedEvent>;
  S: TScene;
  H: TLegacyItem;
  Ms, Total: Integer;
begin
  for Sound in FSource.AudioScenes do
  begin
    Audio := TAudioScene.Create;
    Audio.FileName := MusicFile(Sound.FileName);
    LengthOf(Audio.FileName); // meldet fehlende Dateien
    Audio.FadeMs := Max(0, Sound.FadeInMs);
    Audio.ReleaseMs := Max(0, Sound.FadeOutMs);
    if Sound.Volume > 1 then
      Audio.Volume := Clamp01(Sound.Volume / 100)
    else if Sound.Volume > 0 then
      Audio.Volume := Sound.Volume;
    Keep(Audio, Sound.Item);
  end;

  for Show in FSource.AudioShows do
  begin
    if Show.FileName = '' then
      Continue;
    Events := nil;
    Total := 0;
    for Layer in Show.Layers do
      for E in Layer.Events do
      begin
        P.StartMs := EnsureRange(Round(E.Position * 1000), 0, MaxTimelineMs - 60000);
        P.FadeMs := Max(0, E.FadeMs);
        P.Stop := E.Stop;
        P.Items := nil;
        Total := Max(Total, P.StartMs + P.FadeMs);
        if E.UseScene then
          P.Items := Resolve(E.SceneId)
        else if E.Look.Devices <> nil then
        begin
          H := Default(TLegacyItem);
          H.Name := E.Name;
          H.Category := ChangeFileExt(Show.FileName, '');
          S := NewScene(H, E.FadeMs);
          S.Values := LookValues(E.Look);
          P.Items := [S.Id];
        end;
        if P.Items = nil then
          Drop(Tr('Audioeffekte ohne übertragbaren Inhalt'))
        else
          Events := Events + [P];
      end;
    Sort(Events);
    T := TTimeline.Create;
    Track := TTrack.Create(Tr('Musik'), True);
    Clip := TClip.Create(0, MinClipMs);
    Clip.FileName := MusicFile(System.IOUtils.TPath.Combine(Show.Folder, Show.FileName));
    Ms := LengthOf(Clip.FileName);
    if Ms <= 0 then
      Ms := Total + 30000;
    Clip.LengthMs := EnsureRange(Ms, MinClipMs, MaxTimelineMs);
    Track.Clips := [Clip];
    T.Tracks := [Track];
    PlanTracks(T, Events, Max(Clip.LengthMs, Total + 1000));
    H := Default(TLegacyItem);
    H.Name := ChangeFileExt(Show.FileName, '');
    Keep(T, H);
  end;

  for Old in FSource.TimeLists do
  begin
    if Old.Entries = nil then
      Continue;
    Events := nil;
    Total := 0;
    for Time in Old.Entries do
    begin
      P.StartMs := EnsureRange(Int64(Time.Seconds) * 1000 + Time.Frame * 40, 0, MaxTimelineMs - 60000);
      P.FadeMs := 0;
      P.Stop := False;
      P.Items := Resolve(Time.Id);
      Total := Max(Total, P.StartMs);
      if P.Items = nil then
        Drop(Tr('Timecode-Einträge ohne übertragbaren Inhalt'))
      else
      begin
        if FDest.FindItem(P.Items[0]) is TScene then
          P.FadeMs := FDest.FindItem(P.Items[0]).FadeMs;
        Events := Events + [P];
      end;
    end;
    Sort(Events);
    T := TTimeline.Create;
    T.Tracks := nil;
    T.Timecode := True;
    PlanTracks(T, Events, Total + 60000);
    H := Default(TLegacyItem);
    H.Name := Old.Name;
    Keep(T, H);
  end;
end;

{ --- Bedienung --- }

function TImporter.CommandButton(const C: TLegacyCommand; var B: TPanelButton): Boolean;
begin
  Result := True;
  B.ItemId := '';
  if (C.Kind = CmdStopAll) or (C.Kind = CmdEffectsStop) then
    B.Action := paStopAll
  else if C.Kind = CmdTap then
    B.Action := paTap
  else if C.Kind = CmdMaster then
    B.Action := paMaster
  else if (C.Ids <> nil) and ((C.Kind = CmdSceneStart) or (C.Kind = CmdSceneToggle) or
    (C.Kind = CmdEffectStart) or (C.Kind = CmdSceneFlash)) then
  begin
    B.Action := paToggle;
    if C.Kind = CmdSceneFlash then
      B.Action := paFlash;
    B.ItemId := ResolveOne(C.Ids[0]);
    Result := B.ItemId <> '';
  end
  else
    Result := False;
end;

procedure TImporter.AddPanel;
var
  Old: TLegacyButton;
  Pages: TObjectDictionary<TPoint, TPanelPage>;
  Page: TPanelPage;
  At: TPoint;
  B: TPanelButton;
  K, X, Y: Integer;
  Ok: Boolean;
begin
  // Größere Panels verteilen sich auf mehrere Seiten
  Pages := TObjectDictionary<TPoint, TPanelPage>.Create;
  try
    for Old in FSource.Buttons do
    begin
      if Old.Kind = 0 then
        Continue;
      B := Default(TPanelButton);
      B.Column := Old.Column mod MaxPanelColumns;
      B.Row := Old.Row mod MaxPanelRows;
      B.Title := Old.Name;
      B.Color := -1;
      Ok := Old.Kind in [1, 3, 4, 6];
      if Ok then
      begin
        K := FindCommand(Old.Id);
        if K >= 0 then
          Ok := CommandButton(FSource.CommandScenes[K].Command, B)
        else
        begin
          if Old.Kind in [4, 6] then
            B.Action := paFlash
          else
            B.Action := paToggle;
          B.ItemId := ResolveOne(Old.Id);
          Ok := B.ItemId <> '';
        end;
      end;
      if not Ok then
      begin
        if Old.Kind in [2, 5, 7] then
          Drop(Tr('Tasten mit Skripten'))
        else
          Drop(Tr('Tasten ohne übertragbare Funktion'));
        Continue;
      end;
      // Übliche Grau- und Systemfarben sind keine Gestaltung
      K := SwapColor(Old.Color);
      if (K >= 0) and (Max(Max(K shr 16, (K shr 8) and $FF), K and $FF) -
        Min(Min(K shr 16, (K shr 8) and $FF), K and $FF) > 40) then
        B.Color := K;
      At := TPoint.Create(Old.Column div MaxPanelColumns, Old.Row div MaxPanelRows);
      if not Pages.TryGetValue(At, Page) then
      begin
        Page := TPanelPage.Create;
        Page.Columns := 1;
        Page.Rows := 1;
        Pages.Add(At, Page);
      end;
      Page.Columns := Max(Page.Columns, B.Column + 1);
      Page.Rows := Max(Page.Rows, B.Row + 1);
      Page.SetButton(B);
    end;
    for Y := 0 to FSource.PanelRows div MaxPanelRows do
      for X := 0 to FSource.PanelColumns div MaxPanelColumns do
        if Pages.TryGetValue(TPoint.Create(X, Y), Page) then
        begin
          Page.Name := Tr('Kontrollpanel');
          if FDest.Panels.Count > 0 then
            Page.Name := Format(Tr('Kontrollpanel %d'), [FDest.Panels.Count + 1]);
          FDest.Panels.Add(Page);
        end;
  finally
    Pages.Free;
  end;
end;

procedure TImporter.AddFaders;
var
  Bank: TLegacyFaderBank;
  F: TLegacyFader;
  Page: TPanelPage;
  B: TPanelButton;
  I: Integer;
  S: TScene;
  D: TLegacyDeviceValues;
  H: TLegacyItem;
begin
  for Bank in FSource.FaderBanks do
  begin
    Page := TPanelPage.Create;
    Page.Name := Bank.Name;
    if (Page.Name = '') or Page.Name.ToLower.StartsWith('neue') then
      Page.Name := Tr('Submaster');
    Page.Columns := 8;
    Page.Rows := 1;
    for I := 0 to High(Bank.Faders) do
    begin
      F := Bank.Faders[I];
      B := Default(TPanelButton);
      B.Column := I mod 8;
      B.Row := I div 8;
      B.Title := F.Name;
      B.Color := -1;
      B.Action := paFader;
      if F.UseScene then
        B.ItemId := ResolveOne(F.SceneId)
      else if F.Devices <> nil then
      begin
        H := Default(TLegacyItem);
        H.Name := F.Name;
        H.Category := Tr('Submaster');
        S := NewScene(H, 0);
        for D in F.Devices do
          ConvertDevice(S, D);
        MergeCells(S);
        if S.Values = nil then
          FDest.RemoveItem(S.Id)
        else
          B.ItemId := S.Id;
      end
      else if F.UseCommand and CommandButton(F.Command, B) then
        if B.Action <> paMaster then
          B.Action := paFader;
      if (B.ItemId = '') and (B.Action <> paMaster) then
      begin
        if F.UseCommand or F.UseScene then
          Drop(Tr('Submaster ohne übertragbare Funktion'));
        Continue;
      end;
      Page.Rows := Max(Page.Rows, B.Row + 1);
      Page.SetButton(B);
    end;
    if Page.Buttons = nil then
      Page.Free
    else
      FDest.Panels.Add(Page);
  end;
end;

procedure TImporter.AddMidi;
var
  M: TLegacyMidi;
  R: TRemoteBinding;
  B: TPanelButton;
  Ok: Boolean;
  N: Integer;
begin
  for M in FSource.Midi do
  begin
    R := Default(TRemoteBinding);
    case M.Status and $F0 of
      $80, $90: R.Source := Format('midi:note:%d:%d', [M.Status and $F + 1, M.Data1]);
      $B0: R.Source := Format('midi:cc:%d:%d', [M.Status and $F + 1, M.Data1]);
      $C0: R.Source := Format('midi:program:%d:%d', [M.Status and $F + 1, M.Data1]);
    end;
    B := Default(TPanelButton);
    Ok := R.Source <> '';
    if Ok then
      if M.Command.Kind = CmdSubmaster then
      begin
        // Regler des ersten Submasterfensters
        N := -1;
        if M.Command.Numbers <> nil then
          N := M.Command.Numbers[0] - 1;
        Ok := (FSource.FaderBanks <> nil) and InRange(N, 0, 15) and FSource.FaderBanks[0].Faders[N].UseScene;
        if Ok then
        begin
          B.Action := paFader;
          B.ItemId := ResolveOne(FSource.FaderBanks[0].Faders[N].SceneId);
          Ok := B.ItemId <> '';
        end;
      end
      else
        Ok := CommandButton(M.Command, B);
    if not Ok then
    begin
      Drop(Tr('MIDI-Zuordnungen ohne übertragbare Funktion'));
      Continue;
    end;
    R.Action := B.Action;
    R.ItemId := B.ItemId;
    FDest.SetBinding(R);
  end;
end;

procedure TImporter.Run;
var
  I: Integer;
  Item: TLegacyItem;
begin
  FDest.Title := FSource.Title;
  FDest.Author := FSource.Author;
  for I := 0 to High(FSource.Groups) do
    FGroups.AddOrSetValue(FSource.Groups[I].Item.Id, I);
  AddDevices;
  AddScenes;
  AddMoves;
  AddNodes;
  PlaceDevices;
  AddGroups;
  AddSequences;
  AddTimelines;
  AddCombinations;
  AddCueLists;
  AddPanel;
  AddFaders;
  AddMidi;
  for Item in FSource.OtherScenes do
    Drop(Tr('Skript-, Plugin- und Mediacenter-Szenen'));
  FMessages.Info(Tr('Das alte Projekt bleibt unverändert. Speichere das neue Projekt unter eigenem Namen.'));
  FMessages.Info(Tr('Dein DMX-Interface richtest du einmal neu ein: oben auf "Kein Ausgang" klicken.'));
  ReportDropped;
  FDest.CheckPatch(FMessages);
end;

end.
