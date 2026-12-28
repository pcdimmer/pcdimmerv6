unit PCD.Color;

{ Übersetzt Farbwünsche in Geräteeigenschaften und umgekehrt die aktuellen
  Kanalwerte in das, was auf der Bühne zu sehen ist. }

interface

uses
  System.SysUtils, PCD.Types, PCD.FixtureType, PCD.Project, PCD.Patch;

const
  /// Abstand zweier Zellen eines Matrixgeräts auf der Bühne in Metern
  CellSizeMeters = 0.24;

type
  TRGB = record
    R, G, B: Single;
    class function Create(AR, AG, AB: Single): TRGB; static;
    class function FromInt(Color: Integer): TRGB; static; // $RRGGBB
    function ToInt: Integer;
  end;

  TAttributeValue = record
    Attribute: string;
    Value: Double;
  end;

  /// Gewähltes Muster eines Goborads
  TGoboVisual = record
    Image: string;      // Bilddatei, leer = offen
    Turn: Single;       // eingestellter Winkel, 0..1 = eine Umdrehung
    Speed: Single;      // -1..1, links bis rechts herum
  end;

  /// Sichtbarer Zustand eines Geräts
  TFixtureVisual = record
    Cells: TArray<TRGB>;  // Farbe je Zelle, Dimmer bereits eingerechnet
    Intensity: Single;    // 0..1 hellste Zelle
    HasPanTilt: Boolean;
    Pan, Tilt: Single;    // 0..1
    Gobos: array [0 .. 1] of TGoboVisual;
  end;

/// Kann das Gerät überhaupt Farben darstellen?
function CanSetColor(FixtureType: TFixtureType): Boolean;
/// Farbmischung (RGB, CMY) oder der ähnlichste Eintrag des Farbrads
function ColorToAttributes(FixtureType: TFixtureType; const Color: TRGB;
  MixWhite: Boolean = False): TArray<TAttributeValue>;
function ComputeVisual(Fixture: TFixture; Patch: TPatch; const Values: TArray<Single>;
  Master: Single): TFixtureVisual;
/// Position einer Zelle im Raster eines Matrixgeräts
procedure CellPosition(FixtureType: TFixtureType; Cell: Integer; out X, Y: Integer);
function HsvToRgb(H, S, V: Single): TRGB; // H 0..1
procedure RgbToHsv(const C: TRGB; out H, S, V: Single);

implementation

uses
  System.Math;

{ TRGB }

class function TRGB.Create(AR, AG, AB: Single): TRGB;
begin
  Result.R := AR;
  Result.G := AG;
  Result.B := AB;
end;

function TRGB.ToInt: Integer;
begin
  Result := ValueToByte(R) shl 16 or ValueToByte(G) shl 8 or ValueToByte(B);
end;

class function TRGB.FromInt(Color: Integer): TRGB;
begin
  Result := TRGB.Create(((Color shr 16) and $FF) / 255, ((Color shr 8) and $FF) / 255,
    (Color and $FF) / 255);
end;

function CanSetColor(FixtureType: TFixtureType): Boolean;
var
  C: TFixtureChannel;
begin
  if FixtureType.Has(ckRed) or FixtureType.Has(ckCyan) then
    Exit(True);
  C := FixtureType.FindKind(ckColorWheel1);
  Result := (C <> nil) and (Length(C.Ranges) > 0);
end;

function ColorToAttributes(FixtureType: TFixtureType; const Color: TRGB;
  MixWhite: Boolean): TArray<TAttributeValue>;
var
  Res: TArray<TAttributeValue>;

  procedure PutKey(const Key: string; Value: Double);
  var
    A: TAttributeValue;
  begin
    A.Attribute := Key;
    A.Value := Clamp01(Value);
    Res := Res + [A];
  end;

  procedure Put(Kind: TChannelKind; Value: Double);
  var
    C: TFixtureChannel;
  begin
    for C in FixtureType.Channels do
      if C.Kind = Kind then
        PutKey(C.Key, Value);
  end;

var
  Wheel, BestWheel: TFixtureChannel;
  S: TFixtureRange;
  I: Integer;
  SC: TRGB;
  Distance, Best, BestValue: Double;

  function WhiteSlot(C: TFixtureChannel): Double;
  var
    R: TFixtureRange;
  begin
    for R in C.Ranges do
      if (R.Color = $FFFFFF) or (R.Func = rfOpen) then
        Exit(R.Middle);
    Result := -1;
  end;

begin
  Res := nil;
  if FixtureType.Has(ckRed) or FixtureType.Has(ckGreen) or FixtureType.Has(ckBlue) then
  begin
    Put(ckRed, Color.R);
    Put(ckGreen, Color.G);
    Put(ckBlue, Color.B);
    if MixWhite then
      Put(ckWhite, Min(Color.R, Min(Color.G, Color.B)));
  end
  else if FixtureType.Has(ckCyan) then
  begin
    Put(ckCyan, 1 - Color.R);
    Put(ckMagenta, 1 - Color.G);
    Put(ckYellow, 1 - Color.B);
  end
  else
  begin
    // Ähnlichste Farbe auf allen Farbrädern; die übrigen Räder auf Weiß
    Best := MaxDouble;
    BestValue := 0;
    BestWheel := nil;
    for Wheel in FixtureType.Channels do
      if Wheel.Kind in [ckColorWheel1, ckColorWheel2] then
        for S in Wheel.Ranges do
          if S.Color >= 0 then
          begin
            SC := TRGB.FromInt(S.Color);
            Distance := Sqr(SC.R - Color.R) + Sqr(SC.G - Color.G) + Sqr(SC.B - Color.B);
            if Distance < Best then
            begin
              Best := Distance;
              BestValue := S.Middle;
              BestWheel := Wheel;
            end;
          end;
    if BestWheel <> nil then
      for I := 0 to FixtureType.Channels.Count - 1 do
      begin
        Wheel := FixtureType.Channels[I];
        if Wheel = BestWheel then
          PutKey(Wheel.Key, BestValue)
        else if (Wheel.Kind in [ckColorWheel1, ckColorWheel2]) and (WhiteSlot(Wheel) >= 0) then
          PutKey(Wheel.Key, WhiteSlot(Wheel));
      end;
  end;
  Result := Res;
end;

procedure CellPosition(FixtureType: TFixtureType; Cell: Integer; out X, Y: Integer);
begin
  // Reihenfolgen 1 bis 4 wie in Version 5
  case FixtureType.CellOrder of
    3, 4:
      begin
        X := Cell div FixtureType.CellsY;
        Y := Cell mod FixtureType.CellsY;
        if (FixtureType.CellOrder = 4) and Odd(X) then
          Y := FixtureType.CellsY - 1 - Y;
      end;
  else
    Y := Cell div FixtureType.CellsX;
    X := Cell mod FixtureType.CellsX;
    if (FixtureType.CellOrder = 2) and Odd(Y) then
      X := FixtureType.CellsX - 1 - X;
  end;
end;

function ComputeVisual(Fixture: TFixture; Patch: TPatch; const Values: TArray<Single>;
  Master: Single): TFixtureVisual;
var
  T: TFixtureType;

  function Value(const Key: string; Cell: Integer; Default: Single): Single;
  var
    P: TArray<Integer>;
  begin
    P := Patch.Find(Fixture.Id, Key);
    if P = nil then
      Exit(Default);
    if Cell > High(P) then
      Cell := 0;
    if P[Cell] > High(Values) then
      Exit(Default);
    Result := Values[P[Cell]];
  end;

  function KindValue(Kind: TChannelKind; Cell: Integer; Default: Single): Single;
  begin
    Result := Value(ChannelKindKeys[Kind], Cell, Default);
  end;

var
  Cell: Integer;
  C: TRGB;
  W, A, U, Dim: Single;
  Wheel, Shutter: TFixtureChannel;
  Kind: TChannelKind;
  I: Integer;
  Tint: TRGB;

  procedure FindGobo(Wheel, Rotation: TChannelKind; out G: TGoboVisual);
  var
    C: TFixtureChannel;
    Fn: TFixtureFunction;
    N: Integer;
    V: Single;
  begin
    G := Default(TGoboVisual);
    C := T.FindKind(Wheel);
    if C = nil then
      Exit;
    N := C.RangeAt(KindValue(Wheel, 0, 0));
    if N < 0 then
      Exit;
    G.Image := C.Ranges[N].Image;
    C := T.FindKind(Rotation);
    if (G.Image = '') or (C = nil) then
      Exit;
    V := KindValue(Rotation, 0, 0);
    N := C.RangeAt(V);
    if (N >= 0) and (C.Ranges[N].Func in [rfRotateLeft, rfRotateRight, rfStop]) then
    begin
      for Fn in T.ChannelFunctions(C) do
        if Fn.Style = fsRotation then
          G.Speed := Fn.FromParam(V) * 2 - 1;
    end
    else
      G.Turn := V;
  end;

begin
  T := Fixture.FixtureType;
  FindGobo(ckGobo1, ckGobo1Rot, Result.Gobos[0]);
  FindGobo(ckGobo2, ckGobo2Rot, Result.Gobos[1]);
  Result.HasPanTilt := T.Has(ckPan) and T.Has(ckTilt);
  Result.Pan := KindValue(ckPan, 0, 0.5);
  Result.Tilt := KindValue(ckTilt, 0, 0.5);
  // Pan/Tilt sind hier Wunschrichtungen. Eine Umkehrung am Gerät gleicht nur dessen
  // Montage aus und ändert die Richtung auf der Bühne nicht.
  Result.Intensity := 0;
  SetLength(Result.Cells, T.CellCount);
  Wheel := T.FindKind(ckColorWheel1);
  Shutter := T.FindKind(ckShutter);
  for Cell := 0 to High(Result.Cells) do
  begin
    if T.Has(ckRed) or T.Has(ckGreen) or T.Has(ckBlue) then
      C := TRGB.Create(KindValue(ckRed, Cell, 0), KindValue(ckGreen, Cell, 0), KindValue(ckBlue, Cell, 0))
    else if T.Has(ckCyan) then
      C := TRGB.Create(1 - KindValue(ckCyan, Cell, 0), 1 - KindValue(ckMagenta, Cell, 0),
        1 - KindValue(ckYellow, Cell, 0))
    else if T.Has(ckWhite) or T.Has(ckAmber) or T.Has(ckUV) then
      C := TRGB.Create(0, 0, 0)
    else
      C := TRGB.Create(1, 1, 1);
    W := KindValue(ckWhite, Cell, 0);
    A := KindValue(ckAmber, Cell, 0);
    U := KindValue(ckUV, Cell, 0);
    C.R := Min(1, C.R + W + A + U * 0.35);
    C.G := Min(1, C.G + W + A * 0.6);
    C.B := Min(1, C.B + W + U);
    for Kind := ckColorWheel1 to ckColorWheel2 do
      if T.Has(Kind) then
        with T.FindKind(Kind) do
        begin
          I := RangeAt(KindValue(Kind, Cell, 0));
          if (I >= 0) and (Ranges[I].Color >= 0) then
          begin
            Tint := TRGB.FromInt(Ranges[I].Color);
            C := TRGB.Create(C.R * Tint.R, C.G * Tint.G, C.B * Tint.B);
          end;
        end;
    // Ohne Dimmer (auch virtuell) leuchtet ein Gerät nur, wenn es Farben mischt
    Dim := KindValue(ckDimmer, Cell, Ord(T.Has(ckRed) or T.Has(ckCyan) or (Wheel <> nil))) * Master;
    if Shutter <> nil then
    begin
      I := Shutter.RangeAt(KindValue(ckShutter, Cell, 1));
      if (I >= 0) and (Shutter.Ranges[I].Func = rfClosed) then
        Dim := 0;
    end;
    C.R := C.R * Dim;
    C.G := C.G * Dim;
    C.B := C.B * Dim;
    Result.Cells[Cell] := C;
    Result.Intensity := Max(Result.Intensity, Max(C.R, Max(C.G, C.B)));
  end;
end;

function HsvToRgb(H, S, V: Single): TRGB;
var
  I: Integer;
  F, P, Q, T: Single;
begin
  H := Frac(H) * 6;
  if H < 0 then
    H := H + 6;
  I := Trunc(H);
  F := H - I;
  P := V * (1 - S);
  Q := V * (1 - S * F);
  T := V * (1 - S * (1 - F));
  case I of
    0: Result := TRGB.Create(V, T, P);
    1: Result := TRGB.Create(Q, V, P);
    2: Result := TRGB.Create(P, V, T);
    3: Result := TRGB.Create(P, Q, V);
    4: Result := TRGB.Create(T, P, V);
  else
    Result := TRGB.Create(V, P, Q);
  end;
end;

procedure RgbToHsv(const C: TRGB; out H, S, V: Single);
var
  Lo, D: Single;
begin
  V := Max(C.R, Max(C.G, C.B));
  Lo := Min(C.R, Min(C.G, C.B));
  D := V - Lo;
  H := 0;
  S := 0;
  if (V <= 0) or (D <= 0) then
    Exit;
  S := D / V;
  if V = C.R then
    H := (C.G - C.B) / D
  else if V = C.G then
    H := 2 + (C.B - C.R) / D
  else
    H := 4 + (C.R - C.G) / D;
  H := H / 6;
  if H < 0 then
    H := H + 1;
end;

end.
