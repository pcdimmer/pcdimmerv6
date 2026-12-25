unit PCD.Timeline;

{ Spielt eine Zeitleiste im Kernel ab.

  Was zu sehen ist, hängt allein von der Stelle auf der Zeitleiste ab. Vor- und
  Zurückspringen zeigt deshalb immer genau das, was beim Durchlaufen dort zu sehen
  wäre. Die unterste Spur wird zuerst gemischt, die oberste hat Vorrang.

  Folgt auf einer Spur ein Block unmittelbar auf einen anderen oder überlappen sich
  beide, wird direkt vom einen zum anderen geblendet: Der alte bleibt stehen, bis der
  neue voll eingeblendet ist. Sonst gäbe es dazwischen ein Helligkeitsloch. }

interface

uses
  System.SysUtils, System.Generics.Collections, PCD.Types, PCD.Items, PCD.Project, PCD.Patch,
  PCD.Kernel, PCD.Clock;

function CreateTimelinePlayer(Project: TProject; Patch: TPatch; T: TTimeline; Clock: TShowClock): TKernelPlayer;

implementation

uses
  System.Math, PCD.Flow;

type
  TBlock = class
  public
    StartMs, EndMs, FadeIn, FadeOut: Double;
    Targets: TArray<TKernelTarget>; // Szene oder Lichtpunkte
    Player: TKernelPlayer;          // Sequenz oder Effekt
    Layer: TKernelLayer;
    Next: TBlock;                   // löst diesen Block ohne Lücke ab
    Shared: TArray<Boolean>;        // Kanäle, die der nächste Block übernimmt
    destructor Destroy; override;
    function Relative: Boolean;
    function Params: TArray<Integer>;
  end;

  TTimelinePlayer = class(TKernelPlayer)
  private
    FClock: TShowClock;
    FBlocks: TObjectList<TBlock>; // unterste Spur zuerst, darin nach Beginn
    FLengthMs, FBpm, FBeatOffset: Double;
    FLast: Double;
    FForce: Boolean;
    { Mischung }
    FValue, FAlpha, FOffset, FOffsetWeight: TArray<Single>;
    FUsed, FMoved: TList<Integer>;
    procedure Put(Param: Integer; Value, Weight: Single);
    procedure PutOffset(Param: Integer; Value, Weight: Single);
    function BeatAt(Position: Double): Double;
    procedure ShowBlock(B: TBlock; Position: Double);
  public
    constructor Create(Clock: TShowClock);
    destructor Destroy; override;
    procedure Start(Now: Double); override;
    function Step(Now: Double): Boolean; override;
  end;

{ TBlock }

destructor TBlock.Destroy;
begin
  if Layer <> nil then
    Layer.Free // gibt auch den Ablauf frei
  else
    Player.Free;
  inherited;
end;

function TBlock.Relative: Boolean;
begin
  Result := (Player <> nil) and Player.Relative;
end;

function TBlock.Params: TArray<Integer>;
var
  T: TKernelTarget;
begin
  if Player <> nil then
    Exit(Player.Footprint);
  Result := nil;
  for T in Targets do
    Result := Result + [T.Param];
end;

{ TTimelinePlayer }

constructor TTimelinePlayer.Create(Clock: TShowClock);
begin
  inherited Create;
  FClock := Clock;
  FBlocks := TObjectList<TBlock>.Create(True);
  FUsed := TList<Integer>.Create;
  FMoved := TList<Integer>.Create;
  KeepRunning := True; // Musik läuft weiter, auch wenn gerade etwas anderes zu sehen ist
end;

destructor TTimelinePlayer.Destroy;
begin
  FMoved.Free;
  FUsed.Free;
  FBlocks.Free;
  inherited;
end;

function TTimelinePlayer.BeatAt(Position: Double): Double;
begin
  if FBpm > 0 then
    Result := (Position - FBeatOffset) * FBpm / 60000
  else
    Result := Beat;
end;

procedure TTimelinePlayer.Put(Param: Integer; Value, Weight: Single);
var
  Old: Single;
begin
  if (Weight <= 0) or (Param > High(FValue)) then
    Exit;
  Old := FAlpha[Param];
  if Old <= 0 then
    FUsed.Add(Param);
  if IsSnap(Param) or (Weight >= 1) then
  begin
    FValue[Param] := Value;
    FAlpha[Param] := 1;
    Exit;
  end;
  FAlpha[Param] := Weight + Old * (1 - Weight);
  FValue[Param] := (Value * Weight + FValue[Param] * Old * (1 - Weight)) / FAlpha[Param];
end;

procedure TTimelinePlayer.PutOffset(Param: Integer; Value, Weight: Single);
begin
  if (Weight <= 0) or (Param > High(FOffset)) then
    Exit;
  if FOffsetWeight[Param] <= 0 then
    FMoved.Add(Param);
  FOffsetWeight[Param] := 1;
  FOffset[Param] := FOffset[Param] + Value * Weight;
end;

procedure TTimelinePlayer.ShowBlock(B: TBlock; Position: Double);
var
  W, WShared: Single;
  I: Integer;
  T: TKernelTarget;
  M: TMixValue;
  Inside: Boolean;

  function WeightOf(Param: Integer): Single;
  begin
    if (B.Next <> nil) and (Param <= High(B.Shared)) and B.Shared[Param] then
      Result := WShared
    else
      Result := W;
  end;

begin
  if (Position < B.StartMs) then
    Exit;
  Inside := Position < B.EndMs;
  if not Inside and ((B.Next = nil) or (Position >= B.Next.StartMs + B.Next.FadeIn)) then
    Exit;
  WShared := 1;
  if Position < B.StartMs + B.FadeIn then
    WShared := (Position - B.StartMs) / B.FadeIn;
  W := 0;
  if Inside then
  begin
    W := WShared;
    if Position > B.EndMs - B.FadeOut then
      W := Min(W, (B.EndMs - Position) / B.FadeOut);
  end;
  for T in B.Targets do
    Put(T.Param, T.Value, WeightOf(T.Param));
  if B.Player = nil then
    Exit;
  if B.Layer = nil then
    B.Layer := TKernelLayer.Create(Self, B.Player);
  B.Layer.Show(B.StartMs, Position, BeatAt, IfThen(FBpm > 0, FBpm, Bpm));
  for I := 0 to B.Layer.Count - 1 do
  begin
    M := B.Layer[I];
    if B.Relative then
      PutOffset(M.Param, M.Value, M.Weight * W)
    else
      Put(M.Param, M.Value, M.Weight * WeightOf(M.Param));
  end;
end;

procedure TTimelinePlayer.Start(Now: Double);
begin
  FForce := True;
  Step(Now);
end;

function TTimelinePlayer.Step(Now: Double): Boolean;
var
  Position: Double;
  B: TBlock;
  I: Integer;
  Values, Offsets: TArray<TMixValue>;
begin
  Position := FClock.Position(Now);
  Result := FClock.Following or not FClock.Playing or (Position < FLengthMs) or (FLengthMs <= 0);
  if FClock.Playing then
    Position := Position + FClock.LeadMs;
  if not Result then
  begin
    FClock.Pause(Now);
    // Den Schluss noch zeigen; danach blendet der Kernel aus, was am Ende zu sehen war
    Position := FLengthMs - 0.01;
  end;
  if (Position = FLast) and not FForce then
    Exit;
  FForce := False;
  FLast := Position;
  if Length(FValue) <> ParamCount then
  begin
    FValue := nil;
    FAlpha := nil;
    FOffset := nil;
    FOffsetWeight := nil;
    SetLength(FValue, ParamCount);
    SetLength(FAlpha, ParamCount);
    SetLength(FOffset, ParamCount);
    SetLength(FOffsetWeight, ParamCount);
  end;
  FUsed.Clear;
  FMoved.Clear;
  for B in FBlocks do
    ShowBlock(B, Position);
  SetLength(Values, FUsed.Count);
  for I := 0 to FUsed.Count - 1 do
  begin
    Values[I].Param := FUsed[I];
    Values[I].Value := FValue[FUsed[I]];
    Values[I].Weight := FAlpha[FUsed[I]];
    FAlpha[FUsed[I]] := 0;
    FValue[FUsed[I]] := 0;
  end;
  SetLength(Offsets, FMoved.Count);
  for I := 0 to FMoved.Count - 1 do
  begin
    Offsets[I].Param := FMoved[I];
    Offsets[I].Value := EnsureRange(FOffset[FMoved[I]], -1, 1);
    Offsets[I].Weight := 1;
    FOffset[FMoved[I]] := 0;
    FOffsetWeight[FMoved[I]] := 0;
  end;
  ShowMix(Values, Offsets);
end;

function CreateTimelinePlayer(Project: TProject; Patch: TPatch; T: TTimeline; Clock: TShowClock): TKernelPlayer;
var
  P: TTimelinePlayer;
  Scenes: TDictionary<string, TArray<TKernelTarget>>;
  I: Integer;
  C: TClip;
  B, Previous: TBlock;

  function Targets(Item: TShowItem): TArray<TKernelTarget>;
  begin
    if Scenes.TryGetValue(Item.Id, Result) then
      Exit;
    if Item.Kind = ikScene then
      Result := Patch.SceneTargets(TScene(Item))
    else
      Result := NodeTargets(Project, Patch, TNodeSet(Item), 0);
    Scenes.Add(Item.Id, Result);
  end;

  function CreateBlock(const C: TClip): TBlock;
  var
    Item: TShowItem;
  begin
    Result := nil;
    Item := Project.FindItem(C.ItemId);
    if (Item = nil) or not(Item.Kind in ClipKinds) then
      Exit;
    Result := TBlock.Create;
    Result.StartMs := C.StartMs;
    Result.EndMs := C.EndMs;
    Result.FadeIn := C.FadeInMs;
    Result.FadeOut := C.FadeOutMs;
    try
      case Item.Kind of
        ikScene, ikNodes: Result.Targets := Targets(Item);
        ikSequence: Result.Player := CreateSequencePlayer(Project, Patch, TSequence(Item));
        ikEffect: Result.Player := CreateEffectPlayer(Project, Patch, TEffect(Item));
      end;
    except
      on EPCDError do // leere Sequenz, Effekt ohne passende Geräte
        FreeAndNil(Result);
    end;
  end;

  procedure Link(A, B: TBlock);
  var
    Param: Integer;
  begin
    if (B.StartMs > A.EndMs + 1) or (B.StartMs <= A.StartMs) or (B.EndMs < A.EndMs) or A.Relative or B.Relative then
      Exit;
    A.Next := B;
    SetLength(A.Shared, Length(Patch.Params));
    for Param in B.Params do
      if Param <= High(A.Shared) then
        A.Shared[Param] := True;
  end;

begin
  P := TTimelinePlayer.Create(Clock);
  Scenes := TDictionary<string, TArray<TKernelTarget>>.Create;
  try
    P.ReleaseMs := T.ReleaseMs;
    P.FLengthMs := T.LengthMs;
    P.FBpm := T.Bpm;
    P.FBeatOffset := T.BeatOffsetMs;
    for I := High(T.Tracks) downto 0 do
    begin
      if T.Tracks[I].Audio or T.Tracks[I].Muted then
        Continue;
      Previous := nil;
      for C in T.Tracks[I].Clips do
      begin
        B := CreateBlock(C);
        if B = nil then
          Continue;
        P.FBlocks.Add(B);
        if Previous <> nil then
          Link(Previous, B);
        Previous := B;
      end;
    end;
  finally
    Scenes.Free;
  end;
  Result := P;
end;

end.
