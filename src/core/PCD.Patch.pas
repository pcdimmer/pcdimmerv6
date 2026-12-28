unit PCD.Patch;

{ Übersetzt die Geräte eines Projekts in Kernelkanäle und löst Eigenschaften
  wie "Gerät X, Rot" in Kanalnummern auf. }

interface

uses
  System.SysUtils, System.Generics.Collections, PCD.Types, PCD.FixtureType,
  PCD.Project, PCD.Kernel;

type
  TParamOwner = record
    FixtureId: string;
    Key: string;   // Kanalschlüssel ohne Zelle
    Cell: Integer; // 0-basiert
    CellCount: Integer;
  end;

  TPatch = class
  private
    FParams: TArray<TParamInfo>;
    FKeys: TArray<string>;                    // eindeutiger Name je Kanal
    FOwners: TArray<TParamOwner>;
    FLookup: TDictionary<string, TArray<Integer>>;
    FUniverseCount: Integer;
    FProject: TProject; // nur während des Aufbaus
    procedure AddLookup(const Key: string; Param: Integer);
    procedure AddFixture(F: TFixture);
  public
    constructor Create(Project: TProject);
    destructor Destroy; override;
    /// Attribute: Kanalschlüssel wie "r" (alle Zellen) oder "r@3" (nur Zelle 3).
    /// "dimmer" findet auch den virtuellen Dimmer.
    function Find(const FixtureId, Attribute: string): TArray<Integer>;
    function SceneTargets(Scene: TScene): TArray<TKernelTarget>;
    /// Wandelt Kanalwerte in Szenenwerte um. Haben alle Zellen eines Matrixgeräts
    /// denselben Wert, entsteht nur ein gemeinsamer Eintrag.
    function ToSceneValues(const Targets: TArray<TKernelTarget>): TArray<TSceneValue>;
    /// Zuordnung der bisherigen Kanalnummern zu diesem Patch
    function MapFrom(Old: TPatch): TArray<Integer>;
    property Owners: TArray<TParamOwner> read FOwners;
    property Params: TArray<TParamInfo> read FParams;
    property UniverseCount: Integer read FUniverseCount;
  end;

implementation

uses
  System.Math, PCD.Aim;

{ TPatch }

constructor TPatch.Create(Project: TProject);
var
  F: TFixture;
  O: TOutputConfig;
  R: TOutputRoute;
begin
  inherited Create;
  FProject := Project;
  FLookup := TDictionary<string, TArray<Integer>>.Create;
  for F in Project.Fixtures do
  begin
    FUniverseCount := Max(FUniverseCount, F.Universe + 1);
    AddFixture(F);
  end;
  for O in Project.Outputs do
    for R in O.Routes do
      FUniverseCount := Max(FUniverseCount, R.Universe + 1);
end;

destructor TPatch.Destroy;
begin
  FLookup.Free;
  inherited;
end;

procedure TPatch.AddLookup(const Key: string; Param: Integer);
var
  List: TArray<Integer>;
begin
  if not FLookup.TryGetValue(Key, List) then
    List := nil;
  FLookup.AddOrSetValue(Key, List + [Param]);
end;

/// Der Wert 0..1 gilt für den Regelbereich, nicht für den ganzen Kanal
procedure SetOutputRange(var Info: TParamInfo; C: TFixtureChannel);
var
  R: TFixtureRange;
  I: Integer;

  function Level(Raw: Integer; Top: Boolean): Single;
  begin
    if C.FineOffset < 0 then
      Result := Raw / 255
    else
      Result := (Raw * 256 + IfThen(Top, 255, 0)) / 65535;
  end;

begin
  R := C.Ranges[C.MainRange];
  Info.OutLow := Level(R.ValueFrom, False);
  Info.OutHigh := Level(R.ValueTo, True);
  if R.Reversed then
  begin
    Info.OutLow := Level(R.ValueTo, True);
    Info.OutHigh := Level(R.ValueFrom, False);
  end;
  I := C.Find(rfClosed);
  if I >= 0 then
    Info.OutZero := C.Ranges[I].Middle;
end;

procedure TPatch.AddFixture(F: TFixture);

  procedure AddParam(const Info: TParamInfo; const Key: string; Cell, CellCount: Integer);
  var
    Base, CellKey: string;
    Owner: TParamOwner;
  begin
    Owner.FixtureId := F.Id;
    Owner.Key := Key;
    Owner.Cell := Cell;
    Owner.CellCount := CellCount;
    FOwners := FOwners + [Owner];
    Base := F.Id + '|' + Key.ToLower;
    CellKey := Base + '@' + (Cell + 1).ToString;
    AddLookup(Base, Length(FParams));
    AddLookup(CellKey, Length(FParams));
    FKeys := FKeys + [CellKey];
    FParams := FParams + [Info];
  end;

var
  Cell, BaseAddress, Dimmer, Pan, Tilt: Integer;
  C: TFixtureChannel;
  Info: TParamInfo;
  Extra: Boolean;
  Area: TCalibration;
begin
  Dimmer := -1;
  if F.FixtureType.NeedsVirtualDimmer then
  begin
    // Ein Dimmer je Zelle, gemeinsam bedient als "dimmer"; voll aufgezogen, damit eine
    // gewählte Farbe sofort zu sehen ist
    Info := TParamInfo.Create;
    Info.Default := 1;
    Info.IsIntensity := True;
    Info.Curve := F.Curve;
    Dimmer := Length(FParams);
    for Cell := 0 to F.FixtureType.CellCount - 1 do
      AddParam(Info, ChannelKindKeys[ckDimmer], Cell, F.FixtureType.CellCount);
  end;
  for Cell := 0 to F.FixtureType.CellCount - 1 do
  begin
    BaseAddress := F.Address + Cell * F.FixtureType.ChannelCount;
    Pan := -1;
    Tilt := -1;
    for C in F.FixtureType.Channels do
    begin
      Info := TParamInfo.Create;
      if (BaseAddress + Max(C.Offset, C.FineOffset)) >= UniverseSize then
        Continue; // ragt über das Universum hinaus, wird von CheckPatch gemeldet
      Info.Universe := F.Universe;
      Info.Address := BaseAddress + C.Offset;
      if C.FineOffset >= 0 then
        Info.FineAddress := BaseAddress + C.FineOffset;
      Info.Default := C.Default;
      Info.MinValue := C.MinValue;
      Info.MaxValue := C.MaxValue;
      Info.Snap := not C.Fade;
      Info.Invert := ((C.Kind = ckPan) and F.InvertPan) or ((C.Kind = ckTilt) and F.InvertTilt);
      Info.IsIntensity := C.Kind = ckDimmer;
      if Info.IsIntensity then
        Info.Curve := F.Curve;
      if (Dimmer >= 0) and (C.Kind in AdditiveColorKinds) then
        Info.IntensityParam := Dimmer + Cell;
      Extra := C.HasExtra;
      if C.MainRange >= 0 then
        SetOutputRange(Info, C);
      if Extra then
        Info.ExtraParam := Length(FParams) + 1; // folgt unmittelbar
      if (C.Kind = ckPan) and (Pan < 0) then
        Pan := Length(FParams);
      if (C.Kind = ckTilt) and (Tilt < 0) then
        Tilt := Length(FParams);
      AddParam(Info, C.Key, Cell, F.FixtureType.CellCount);
      if Extra then
      begin
        Info := TParamInfo.Create;
        Info.Snap := True;
        AddParam(Info, C.Key + ExtraSuffix, Cell, F.FixtureType.CellCount);
      end;
    end;
    if (Pan >= 0) and (Tilt >= 0) then
    begin
      FParams[Pan].IsAim := True;
      FParams[Tilt].IsAim := True;
    end;
    if (Pan >= 0) and (Tilt >= 0) and CurrentArea(FProject, F, Area) then
    begin
      FParams[Pan].AimPartner := Tilt;
      FParams[Pan].AimArea := Area;
      FParams[Pan].AimExtra := Area.Extra;
      FParams[Tilt].AimPartner := Pan;
      FParams[Tilt].AimIsTilt := True;
      FParams[Tilt].AimArea := Area;
      FParams[Tilt].AimExtra := Area.Extra;
    end;
  end;
end;

function TPatch.Find(const FixtureId, Attribute: string): TArray<Integer>;
begin
  if not FLookup.TryGetValue(FixtureId + '|' + Attribute.ToLower, Result) then
    Result := nil;
end;

function TPatch.SceneTargets(Scene: TScene): TArray<TKernelTarget>;
var
  V: TSceneValue;
  Param, N: Integer;
begin
  SetLength(Result, Length(Scene.Values));
  N := 0;
  for V in Scene.Values do
    for Param in Find(V.FixtureId, V.Attribute) do
    begin
      if N = Length(Result) then
        SetLength(Result, Max(16, N * 2));
      Result[N] := TKernelTarget.Create(Param, V.Value,
        IfThen(V.FadeMs >= 0, V.FadeMs, Scene.FadeMs), V.DelayMs);
      Inc(N);
    end;
  SetLength(Result, N);
end;

function TPatch.ToSceneValues(const Targets: TArray<TKernelTarget>): TArray<TSceneValue>;
var
  Values: TDictionary<Integer, Single>;
  T: TKernelTarget;
  V: TSceneValue;
  O: TParamOwner;
  Param: Integer;
  Same: Boolean;
  Other: Single;
begin
  Result := nil;
  Values := TDictionary<Integer, Single>.Create;
  try
    for T in Targets do
      Values.AddOrSetValue(T.Param, T.Value);
    for T in Targets do
    begin
      if (T.Param < 0) or (T.Param > High(FOwners)) then
        Continue;
      O := FOwners[T.Param];
      V.FixtureId := O.FixtureId;
      V.Attribute := O.Key;
      V.Value := T.Value;
      V.FadeMs := -1;
      V.DelayMs := 0;
      if O.CellCount > 1 then
      begin
        Same := True;
        for Param in Find(O.FixtureId, O.Key) do
          Same := Same and Values.TryGetValue(Param, Other) and (Other = T.Value);
        if not Same then
          V.Attribute := O.Key + '@' + (O.Cell + 1).ToString
        else if O.Cell > 0 then
          Continue;
      end;
      Result := Result + [V];
    end;
  finally
    Values.Free;
  end;
end;

function TPatch.MapFrom(Old: TPatch): TArray<Integer>;
var
  NewIndex: TDictionary<string, Integer>;
  I: Integer;
begin
  NewIndex := TDictionary<string, Integer>.Create;
  try
    for I := 0 to High(FKeys) do
      NewIndex.Add(FKeys[I], I);
    SetLength(Result, Length(Old.FKeys));
    for I := 0 to High(Old.FKeys) do
      if not NewIndex.TryGetValue(Old.FKeys[I], Result[I]) then
        Result[I] := -1;
  finally
    NewIndex.Free;
  end;
end;

end.
