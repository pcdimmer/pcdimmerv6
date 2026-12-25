unit PCD.Json;

{ Hilfsfunktionen, um JSON tolerant zu lesen und kompakt zu schreiben }

interface

uses
  System.SysUtils, System.JSON;

type
  TJSONObjectHelper = class helper for TJSONObject
  public
    function Str(const Name: string; const Default: string = ''): string;
    function Int(const Name: string; Default: Integer = 0): Integer;
    function Num(const Name: string; Default: Double = 0): Double;
    function Bool(const Name: string; Default: Boolean = False): Boolean;
    function Arr(const Name: string): TJSONArray;
    function Obj(const Name: string): TJSONObject;
    procedure PutStr(const Name, Value: string);
    procedure PutInt(const Name: string; Value: Integer);
    procedure PutNum(const Name: string; Value: Double);
    procedure PutBool(const Name: string; Value: Boolean);
  end;

/// Wertet JSON aus und löst bei Syntaxfehlern eine verständliche Meldung aus
function ParseJson(const Bytes: TBytes): TJSONValue;
function JsonToBytes(Value: TJSONValue): TBytes;

implementation

uses
  PCD.Lang, System.Math, PCD.Types;

function ParseJson(const Bytes: TBytes): TJSONValue;
var
  Text: string;
begin
  try
    Text := TEncoding.UTF8.GetString(Bytes);
  except
    on EEncodingError do
      raise EPCDError.Create(Tr('Ungültige Zeichenkodierung'));
  end;
  if (Text <> '') and (Text[1] = #$FEFF) then
    Delete(Text, 1, 1);
  try
    Result := TJSONObject.ParseJSONValue(Text, False, True);
  except
    on E: Exception do
      raise EPCDError.Create(Tr('Ungültiges JSON: ') + E.Message);
  end;
  if Result = nil then
    raise EPCDError.Create(Tr('Ungültiges oder leeres JSON'));
end;

function JsonToBytes(Value: TJSONValue): TBytes;
begin
  Result := TEncoding.UTF8.GetBytes(Value.Format(1));
end;

{ TJSONObjectHelper }

function TJSONObjectHelper.Str(const Name, Default: string): string;
var
  V: TJSONValue;
begin
  V := GetValue(Name);
  if V is TJSONString then // umfasst auch Zahlen
    Result := V.Value
  else
    Result := Default;
end;

function TJSONObjectHelper.Num(const Name: string; Default: Double): Double;
var
  V: TJSONValue;
begin
  V := GetValue(Name);
  try
    // Nicht über V.Value: Das liefert Zahlen mit dem Dezimalzeichen von Windows
    if V is TJSONNumber then
      Result := TJSONNumber(V).AsDouble
    else if not((V is TJSONString) and TryStrToFloat(V.Value, Result, TFormatSettings.Invariant)) then
      Result := Default;
  except
    on EConvertError do
      Result := Default;
  end;
  if IsNan(Result) or IsInfinite(Result) then
    Result := Default;
end;

function TJSONObjectHelper.Int(const Name: string; Default: Integer): Integer;
var
  D: Double;
begin
  D := Num(Name, Default);
  if Abs(D) > MaxInt then
    Result := Default
  else
    Result := Round(D);
end;

function TJSONObjectHelper.Bool(const Name: string; Default: Boolean): Boolean;
var
  V: TJSONValue;
begin
  V := GetValue(Name);
  if V is TJSONTrue then
    Result := True
  else if V is TJSONFalse then
    Result := False
  else if V is TJSONBool then
    Result := TJSONBool(V).AsBoolean
  else
    Result := Default;
end;

function TJSONObjectHelper.Arr(const Name: string): TJSONArray;
var
  V: TJSONValue;
begin
  V := GetValue(Name);
  if V is TJSONArray then
    Result := TJSONArray(V)
  else
    Result := nil;
end;

function TJSONObjectHelper.Obj(const Name: string): TJSONObject;
var
  V: TJSONValue;
begin
  V := GetValue(Name);
  if V is TJSONObject then
    Result := TJSONObject(V)
  else
    Result := nil;
end;

procedure TJSONObjectHelper.PutStr(const Name, Value: string);
begin
  AddPair(Name, TJSONString.Create(Value));
end;

procedure TJSONObjectHelper.PutInt(const Name: string; Value: Integer);
begin
  AddPair(Name, TJSONNumber.Create(Value));
end;

procedure TJSONObjectHelper.PutNum(const Name: string; Value: Double);
begin
  // 6 Nachkommastellen: feiner als ein 16-Bit-Schritt (0,000015), aber gut lesbar
  AddPair(Name, TJSONNumber.Create(FloatToStr(RoundTo(Value, -6), TFormatSettings.Invariant)));
end;

procedure TJSONObjectHelper.PutBool(const Name: string; Value: Boolean);
begin
  AddPair(Name, TJSONBool.Create(Value));
end;

end.
