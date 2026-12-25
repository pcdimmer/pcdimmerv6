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

  /// Kalibrierung eines Bewegtscheinwerfers: Pan/Tilt 0..1 bewegen sich nur noch
  /// innerhalb eines Vierecks
  TCalibration = record
    Name: string;
    Pan, Tilt: TCornerValues;
    class function Create(const AName: string): TCalibration; static;
    /// Rechnet eine Wunschrichtung in die Stellung des Geräts um
    procedure Map(P, T: Double; out APan, ATilt: Double);
  end;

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
function ByteToValue(Value: Integer): Double; inline;
function ValueToByte(Value: Double): Byte; inline;
/// Bilineare Interpolation zwischen den vier Ecken
function BetweenCorners(const Corners: TCornerValues; P, T: Double): Double;

implementation

uses
  PCD.Lang, System.Math;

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

function ByteToValue(Value: Integer): Double;
begin
  Result := EnsureRange(Value, 0, 255) / 255;
end;

function ValueToByte(Value: Double): Byte;
begin
  Result := Trunc(Clamp01(Value) * 255 + 0.5);
end;

function BetweenCorners(const Corners: TCornerValues; P, T: Double): Double;
begin
  Result := (1 - T) * ((1 - P) * Corners[0] + P * Corners[1]) + T * ((1 - P) * Corners[3] + P * Corners[2]);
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
end;

procedure TCalibration.Map(P, T: Double; out APan, ATilt: Double);
begin
  APan := BetweenCorners(Pan, P, T);
  ATilt := BetweenCorners(Tilt, P, T);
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
