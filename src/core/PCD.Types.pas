unit PCD.Types;

{ Gemeinsame Grundtypen von PC_DIMMER 6.
  Alle Werte im Programm sind Fließkommazahlen von 0 bis 1. Erst die Ausgabe
  wandelt sie in 8- oder 16-Bit-DMX-Werte um. }

interface

uses
  System.SysUtils, System.Generics.Collections;

const
  UniverseSize = 512;

type
  EPCDError = class(Exception);

  TDmxUniverse = array [0 .. UniverseSize - 1] of Byte;
  PDmxUniverse = ^TDmxUniverse;
  TDmxFrame = TArray<TDmxUniverse>;

  /// Bedeutung eines Gerätekanals
  TChannelKind = (ckGeneric, ckDimmer, ckShutter, ckRed, ckGreen, ckBlue,
    ckWhite, ckAmber, ckUV, ckCyan, ckMagenta, ckYellow, ckPan, ckTilt,
    ckColorWheel1, ckColorWheel2, ckGobo1, ckGobo2, ckGobo1Rot, ckGobo2Rot,
    ckPrism, ckPrismRot, ckIris, ckFocus, ckZoom, ckFrost, ckSpeed, ckFog);
  TChannelKinds = set of TChannelKind;

const
  AdditiveColorKinds: TChannelKinds = [ckRed, ckGreen, ckBlue, ckWhite, ckAmber, ckUV];

  /// Schlüssel, unter denen Eigenschaften in Szenen und Projekten gespeichert werden
  ChannelKindKeys: array [TChannelKind] of string = ('generic', 'dimmer',
    'shutter', 'r', 'g', 'b', 'w', 'a', 'uv', 'c', 'm', 'y', 'pan', 'tilt',
    'color1', 'color2', 'gobo1', 'gobo2', 'gobo1rot', 'gobo2rot', 'prisma',
    'prismarot', 'iris', 'focus', 'zoom', 'frost', 'speed', 'fog');

type
  /// Ecken des Bewegungsbereichs im Uhrzeigersinn: oben links, oben rechts,
  /// unten rechts, unten links
  TCornerValues = array [0 .. 3] of Double;

  /// Stellung eines Bewegtscheinwerfers
  TAimPair = record
    Pan, Tilt: Single;
  end;

  /// Kalibrierung eines Bewegtscheinwerfers: Pan/Tilt 0..1 bewegen sich nur noch
  /// innerhalb eines Vierecks
  TCalibration = record
    Name: string;
    Pan, Tilt: TCornerValues;
    /// Fünfter Punkt: So weit weicht die Bühnenmitte vom Mittelwert der Ecken ab
    PanCenter, TiltCenter: Double;
    /// So weit darf es über die Ecken hinausgehen, als Anteil des Vierecks (0..MaxExtra)
    Extra: Double;
    /// Stellungen für die Umgebung der Bühne als Gitter von -MaxExtra bis 1+MaxExtra, zeilenweise.
    /// Leer = jenseits der Ecken geht es gerade weiter. Wird berechnet, nicht gespeichert
    Beyond: TArray<TAimPair>;
    class function Create(const AName: string): TCalibration; static;
    /// Der ganze Bewegungsbereich, wie ohne Kalibrierung
    class function Whole: TCalibration; static;
    /// Stellung zu einer Wunschrichtung, noch ohne Rücksicht auf die Grenzen
    procedure Follow(P, T: Double; out APan, ATilt: Double);
    /// Rechnet eine Wunschrichtung in die Stellung des Geräts um
    procedure Map(P, T: Double; out APan, ATilt: Double);
    /// Kann das Gerät diese Wunschrichtung wirklich einnehmen?
    function Reaches(P, T: Double): Boolean;
    /// Sucht die Wunschrichtung zu einer Stellung des Geräts
    function Unmap(APan, ATilt: Double; out P, T: Double): Boolean;
    /// Verschiebt die Mitte gegenüber From, ohne den Bewegungsbereich zu verlassen
    procedure SetCenter(const From: TCalibration; DPan, DTilt: Double);
  end;

const
  /// Weiter als eine ganze Bühnenbreite über die Ecken hinaus lässt sich kein Bereich erweitern
  MaxExtra = 1.0;
  /// Vorgabe der Bühnenkalibrierung: reicht bei üblichen Bühnen bis ins Publikum
  StageExtra = 0.75;
  /// Gitter von TCalibration.Beyond: Felder je Bühnenbreite und Punkte je Zeile
  BeyondSteps = 16;
  BeyondSize = Round((1 + 2 * MaxExtra) * BeyondSteps) + 1;

type
  TMessageSeverity = (msInfo, msWarning, msError);

  TPCDMessage = record
    Severity: TMessageSeverity;
    Text: string;
  end;

  /// Sammelt Meldungen, damit einzelne Fehler nicht den ganzen Vorgang abbrechen
  TMessageList = class(TList<TPCDMessage>)
  public
    procedure Info(const Text: string);
    procedure Warning(const Text: string);
    procedure Error(const Text: string);
    function CountOf(Severity: TMessageSeverity): Integer;
    function AsText: string;
  end;

function ChannelKindFromKey(const Key: string): TChannelKind;
function NewId: string;
function Clamp01(Value: Double): Double; inline;
/// Größter Bereich für Pan und Tilt: Über die Ecken einer Kalibrierung hinaus
function ClampAim(Value: Double; Extra: Double = MaxExtra): Double;
/// Pan und Tilt dürfen über 0..1 hinausgehen, alles andere nicht
function IsAimKey(const Attribute: string): Boolean;
function ByteToValue(Value: Integer): Double; inline;
function ValueToByte(Value: Double): Byte; inline;
/// Bilineare Interpolation zwischen den vier Ecken. Center wirkt in der Mitte voll und
/// läuft bis zum Rand auf null aus. Jenseits der Ecken geht es gerade weiter
function BetweenCorners(const Corners: TCornerValues; P, T: Double; Center: Double = 0): Double;

implementation

uses
  PCD.Lang, System.Math, System.Types;

function ChannelKindFromKey(const Key: string): TChannelKind;
begin
  for Result := Low(TChannelKind) to High(TChannelKind) do
    if SameText(Key, ChannelKindKeys[Result]) then
      Exit;
  Result := ckGeneric;
end;

function NewId: string;
begin
  Result := TGUID.NewGuid.ToString.ToLower.Trim(['{', '}']);
end;

function Clamp01(Value: Double): Double;
begin
  if not(Value > 0) then // fängt auch NaN ab
    Result := 0
  else if Value > 1 then
    Result := 1
  else
    Result := Value;
end;

function ClampAim(Value, Extra: Double): Double;
begin
  if not(Value > -Extra) then // fängt auch NaN ab
    Result := -Extra
  else if Value > 1 + Extra then
    Result := 1 + Extra
  else
    Result := Value;
end;

function IsAimKey(const Attribute: string): Boolean;
begin
  Result := SameText(Attribute, ChannelKindKeys[ckPan]) or SameText(Attribute, ChannelKindKeys[ckTilt]);
end;

function ByteToValue(Value: Integer): Double;
begin
  Result := EnsureRange(Value, 0, 255) / 255;
end;

function ValueToByte(Value: Double): Byte;
begin
  Result := Trunc(Clamp01(Value) * 255 + 0.5);
end;

function BetweenCorners(const Corners: TCornerValues; P, T, Center: Double): Double;
begin
  Result := (1 - T) * ((1 - P) * Corners[0] + P * Corners[1]) + T * ((1 - P) * Corners[3] + P * Corners[2]);
  if (Center <> 0) and (P > 0) and (P < 1) and (T > 0) and (T < 1) then
    Result := Result + Center * 16 * P * (1 - P) * T * (1 - T);
end;

{ TCalibration }

class function TCalibration.Create(const AName: string): TCalibration;
const
  Low = 0.25;
  High = 0.75;
begin
  Result.Name := AName;
  Result.Pan[0] := Low;
  Result.Pan[1] := High;
  Result.Pan[2] := High;
  Result.Pan[3] := Low;
  Result.Tilt[0] := Low;
  Result.Tilt[1] := Low;
  Result.Tilt[2] := High;
  Result.Tilt[3] := High;
  Result.PanCenter := 0;
  Result.TiltCenter := 0;
  Result.Extra := 0;
  Result.Beyond := nil;
end;

class function TCalibration.Whole: TCalibration;
var
  I: Integer;
begin
  Result := TCalibration.Create('');
  for I := 0 to 3 do
  begin
    Result.Pan[I] := Ord(I in [1, 2]);
    Result.Tilt[I] := Ord(I >= 2);
  end;
end;

procedure TCalibration.SetCenter(const From: TCalibration; DPan, DTilt: Double);
var
  P, T: Double;
begin
  From.Follow(0.5, 0.5, P, T);
  PanCenter := Clamp01(P + DPan) - BetweenCorners(Pan, 0.5, 0.5);
  TiltCenter := Clamp01(T + DTilt) - BetweenCorners(Tilt, 0.5, 0.5);
end;

procedure TCalibration.Follow(P, T: Double; out APan, ATilt: Double);
var
  X, Y: Double;
  I, K, N: Integer;
  A, B, C, D: Double;
begin
  if (Beyond = nil) or (P >= 0) and (P <= 1) and (T >= 0) and (T <= 1) then
  begin
    APan := BetweenCorners(Pan, P, T, PanCenter);
    ATilt := BetweenCorners(Tilt, P, T, TiltCenter);
    Exit;
  end;
  X := (P + MaxExtra) * BeyondSteps;
  Y := (T + MaxExtra) * BeyondSteps;
  I := EnsureRange(Floor(X), 0, BeyondSize - 2);
  K := EnsureRange(Floor(Y), 0, BeyondSize - 2);
  X := X - I;
  Y := Y - K;
  A := (1 - X) * (1 - Y);
  B := X * (1 - Y);
  C := (1 - X) * Y;
  D := X * Y;
  N := K * BeyondSize + I;
  APan := A * Beyond[N].Pan + B * Beyond[N + 1].Pan + C * Beyond[N + BeyondSize].Pan + D * Beyond[N + BeyondSize + 1].Pan;
  ATilt := A * Beyond[N].Tilt + B * Beyond[N + 1].Tilt + C * Beyond[N + BeyondSize].Tilt + D * Beyond[N + BeyondSize + 1].Tilt;
end;

procedure TCalibration.Map(P, T: Double; out APan, ATilt: Double);
begin
  Follow(ClampAim(P, Extra), ClampAim(T, Extra), APan, ATilt);
  APan := Clamp01(APan);
  ATilt := Clamp01(ATilt);
end;

function TCalibration.Reaches(P, T: Double): Boolean;
const
  Slack = 1E-4;
var
  A, B: Double;
begin
  Result := InRange(P, -Extra - Slack, 1 + Extra + Slack) and InRange(T, -Extra - Slack, 1 + Extra + Slack);
  if Result then
  begin
    Follow(P, T, A, B);
    Result := InRange(A, -Slack, 1 + Slack) and InRange(B, -Slack, 1 + Slack);
  end;
end;

function TCalibration.Unmap(APan, ATilt: Double; out P, T: Double): Boolean;
const
  Starts: array [0 .. 10] of TPointF = ((X: 0.5; Y: 0.5), (X: 0.15; Y: 0.15), (X: 0.85; Y: 0.15), (X: 0.85; Y: 0.85),
    (X: 0.15; Y: 0.85), (X: 0.2; Y: 1.4), (X: 0.8; Y: 1.4), (X: 0.2; Y: -0.3), (X: 0.8; Y: -0.3), (X: -0.3; Y: 0.5),
    (X: 1.3; Y: 0.5));
  H = 1E-4;
var
  N, I: Integer;
  EP, ET, A, B, C, D, Det, DP, DT, L: Double;

  procedure Miss(AP, AT: Double; out E, F: Double);
  begin
    Follow(AP, AT, E, F);
    E := E - APan;
    F := F - ATilt;
  end;

begin
  // Newton-Verfahren: Eine Umkehrformel gibt es wegen des fünften Punktes nicht
  for N := 0 to IfThen(Beyond = nil, 4, High(Starts)) do
  begin
    P := Starts[N].X;
    T := Starts[N].Y;
    for I := 1 to 40 do
    begin
      Miss(P, T, EP, ET);
      if Abs(EP) + Abs(ET) < 1E-6 then
      begin
        if InRange(P, -Extra - 0.001, 1 + Extra + 0.001) and InRange(T, -Extra - 0.001, 1 + Extra + 0.001) then
          Exit(True);
        Break;
      end;
      Miss(P + H, T, A, C);
      Miss(P, T + H, B, D);
      A := (A - EP) / H;
      B := (B - EP) / H;
      C := (C - ET) / H;
      D := (D - ET) / H;
      Det := A * D - B * C;
      if Abs(Det) < 1E-9 then
        Break;
      DP := (B * ET - D * EP) / Det;
      DT := (C * EP - A * ET) / Det;
      L := Max(1, Hypot(DP, DT) / 0.4); // nicht zu weit springen
      P := EnsureRange(P + DP / L, -2, 3);
      T := EnsureRange(T + DT / L, -2, 3);
    end;
  end;
  Result := False;
end;

{ TMessageList }

procedure TMessageList.Info(const Text: string);
var
  M: TPCDMessage;
begin
  M.Severity := msInfo;
  M.Text := Text;
  Add(M);
end;

procedure TMessageList.Warning(const Text: string);
var
  M: TPCDMessage;
begin
  M.Severity := msWarning;
  M.Text := Text;
  Add(M);
end;

procedure TMessageList.Error(const Text: string);
var
  M: TPCDMessage;
begin
  M.Severity := msError;
  M.Text := Text;
  Add(M);
end;

function TMessageList.CountOf(Severity: TMessageSeverity): Integer;
var
  M: TPCDMessage;
begin
  Result := 0;
  for M in Self do
    if M.Severity = Severity then
      Inc(Result);
end;

function TMessageList.AsText: string;
const
  Prefix: array [TMessageSeverity] of string = ('Info: ', 'Warnung: ', 'Fehler: ');
var
  M: TPCDMessage;
begin
  Result := '';
  for M in Self do
    Result := Result + Tr(Prefix[M.Severity]) + M.Text + sLineBreak;
end;

end.
