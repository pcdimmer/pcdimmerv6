unit PCD.Curves;

{ Dimmkurven als vorberechnete Tabellen }

interface

type
  TDimmerCurve = (dcLinear, dcSwitch, dcSine, dcInverseSine, dcSCurve, dcCubic,
    dcSteps, dcLogLed, dcGamma22);

const
  CurveKeys: array [TDimmerCurve] of string = ('linear', 'switch', 'sine',
    'inverseSine', 'sCurve', 'cubic', 'steps', 'logLed', 'gamma22');
  CurveNames: array [TDimmerCurve] of string = ('Linear', 'Schalter',
    'Viertelsinus', 'Exponentiell', 'Doppelt exponentiell', 'Kubisch',
    'Treppenstufen', 'Logarithmisch (LED)', 'Gamma 2,2 (LED)');

/// Value muss zwischen 0 und 1 liegen
function ApplyCurve(Curve: TDimmerCurve; Value: Single): Single;
function CurveFromKey(const Key: string): TDimmerCurve;

implementation

uses
  System.SysUtils, System.Math;

const
  TableSize = 1024;

var
  Tables: array [TDimmerCurve, 0 .. TableSize] of Single;

function Compute(Curve: TDimmerCurve; X: Double): Double;
begin
  case Curve of
    dcSine: Result := Sin(X * Pi / 2);
    dcInverseSine: Result := 1 - Sin((1 - X) * Pi / 2);
    dcSCurve: Result := Power((Cos(Sqr(1 - X) * Pi) + 1) / 2, 4);
    dcCubic: Result := (Power(2 * X - 1, 3) + 1) / 2;
    dcLogLed: // wie "Logarithmisch 1" aus Version 5
      if X >= 1 then
        Result := 1
      else
        Result := Min(1, Log2(1 - X) / -8);
    dcGamma22: Result := Power(X, 2.2);
  else
    Result := X;
  end;
end;

function ApplyCurve(Curve: TDimmerCurve; Value: Single): Single;
var
  P: Single;
  I: Integer;
begin
  case Curve of
    dcLinear: Result := Value;
    // Sprungkurven direkt rechnen, eine Tabelle würde die Kanten verschleifen
    dcSwitch: if Value < 0.5 then Result := 0 else Result := 1;
    dcSteps: if Value >= 1 then Result := 1 else Result := Trunc(Value * 5) / 5;
  else
    P := Value * TableSize;
    I := Trunc(P);
    if I >= TableSize then
      Exit(Tables[Curve, TableSize]);
    Result := Tables[Curve, I] + (Tables[Curve, I + 1] - Tables[Curve, I]) * (P - I);
  end;
end;

function CurveFromKey(const Key: string): TDimmerCurve;
begin
  for Result := Low(TDimmerCurve) to High(TDimmerCurve) do
    if SameText(Key, CurveKeys[Result]) then
      Exit;
  Result := dcLinear;
end;

procedure BuildTables;
var
  C: TDimmerCurve;
  I: Integer;
begin
  for C := Low(TDimmerCurve) to High(TDimmerCurve) do
    for I := 0 to TableSize do
      Tables[C, I] := EnsureRange(Compute(C, I / TableSize), 0, 1);
end;

initialization
  BuildTables;

end.
