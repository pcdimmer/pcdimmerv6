unit App.QrCode;

{ QR-Code für kurze Texte (Versionen 1 bis 5, Fehlerkorrektur L), damit das Handy
  die Adresse der Weboberfläche nur zu fotografieren braucht. }

interface

uses
  System.SysUtils;

type
  TQrMatrix = TArray<TArray<Boolean>>; // [Zeile][Spalte], True = schwarz

/// Höchstens 106 Zeichen; löst sonst EArgumentException aus
function MakeQrCode(const Text: string): TQrMatrix;
/// Fehlerkorrektur nach Reed-Solomon (öffentlich für Tests)
function QrErrorCode(const Data: TBytes; Count: Integer): TBytes;

implementation

const
  DataBytes: array [1 .. 5] of Integer = (19, 34, 55, 80, 108);
  EccBytes: array [1 .. 5] of Integer = (7, 10, 15, 20, 26);

function GfMul(A, B: Integer): Integer;
begin
  Result := 0;
  while B > 0 do
  begin
    if Odd(B) then
      Result := Result xor A;
    A := A shl 1;
    if A > 255 then
      A := A xor $11D;
    B := B shr 1;
  end;
end;

function QrErrorCode(const Data: TBytes; Count: Integer): TBytes;
var
  Gen: TBytes;
  I, K, Root, Factor: Integer;
begin
  // Generatorpolynom (höchster Koeffizient 1 weggelassen)
  SetLength(Gen, Count);
  Gen[Count - 1] := 1;
  Root := 1;
  for I := 0 to Count - 1 do
  begin
    for K := 0 to Count - 1 do
    begin
      Gen[K] := GfMul(Gen[K], Root);
      if K + 1 < Count then
        Gen[K] := Gen[K] xor Gen[K + 1];
    end;
    Root := GfMul(Root, 2);
  end;
  SetLength(Result, Count);
  FillChar(Result[0], Count, 0);
  for I := 0 to High(Data) do
  begin
    Factor := Data[I] xor Result[0];
    Move(Result[1], Result[0], Count - 1);
    Result[Count - 1] := 0;
    for K := 0 to Count - 1 do
      Result[K] := Result[K] xor GfMul(Gen[K], Factor);
  end;
end;

function MakeQrCode(const Text: string): TQrMatrix;
var
  M, Fixed: TQrMatrix;
  Size: Integer;

  procedure Put(Row, Col: Integer; Black: Boolean);
  begin
    if (Row < 0) or (Col < 0) or (Row >= Size) or (Col >= Size) then
      Exit;
    M[Row][Col] := Black;
    Fixed[Row][Col] := True;
  end;

  procedure Finder(Row, Col: Integer);
  var
    R, C, D: Integer;
  begin
    for R := -4 to 4 do
      for C := -4 to 4 do
      begin
        D := Abs(R);
        if Abs(C) > D then
          D := Abs(C);
        Put(Row + R, Col + C, (D <> 2) and (D <> 4));
      end;
  end;

  procedure Format(Mask: Integer);
  var
    Data, Rest, Bits, I: Integer;

    function Bit(N: Integer): Boolean;
    begin
      Result := (Bits shr N) and 1 = 1;
    end;

  begin
    Data := (1 shl 3) or Mask; // 01 = Fehlerkorrektur L
    Rest := Data;
    for I := 0 to 9 do
      Rest := (Rest shl 1) xor ((Rest shr 9) * $537);
    Bits := ((Data shl 10) or Rest) xor $5412;
    for I := 0 to 5 do
      Put(I, 8, Bit(I));
    Put(7, 8, Bit(6));
    Put(8, 8, Bit(7));
    Put(8, 7, Bit(8));
    for I := 9 to 14 do
      Put(8, 14 - I, Bit(I));
    for I := 0 to 7 do
      Put(8, Size - 1 - I, Bit(I));
    for I := 8 to 14 do
      Put(Size - 15 + I, 8, Bit(I));
    Put(Size - 8, 8, True);
  end;

  function Penalty: Integer;
  const
    Pattern: array [0 .. 6] of Boolean = (True, False, True, True, True, False, True);
  var
    R, C, I, Run, Dark, Dir: Integer;
    Last, V, Hit: Boolean;

    function At(A, B: Integer): Boolean;
    begin
      if Dir = 0 then
        Result := M[A][B]
      else
        Result := M[B][A];
    end;

    function Light(A, From: Integer): Boolean;
    var
      K: Integer;
    begin
      Result := True;
      for K := From to From + 3 do
        if (K >= 0) and (K < Size) and At(A, K) then
          Exit(False);
    end;

  begin
    Result := 0;
    Dark := 0;
    for Dir := 0 to 1 do
      for R := 0 to Size - 1 do
      begin
        Run := 0;
        Last := False;
        for C := 0 to Size - 1 do
        begin
          V := At(R, C);
          if (C > 0) and (V = Last) then
            Inc(Run)
          else
            Run := 1;
          Last := V;
          if Run = 5 then
            Inc(Result, 3)
          else if Run > 5 then
            Inc(Result);
          if C + 6 < Size then
          begin
            Hit := True;
            for I := 0 to 6 do
              Hit := Hit and (At(R, C + I) = Pattern[I]);
            if Hit and (Light(R, C - 4) or Light(R, C + 7)) then
              Inc(Result, 40);
          end;
        end;
      end;
    for R := 0 to Size - 1 do
      for C := 0 to Size - 1 do
      begin
        Inc(Dark, Ord(M[R][C]));
        if (R > 0) and (C > 0) and (M[R][C] = M[R - 1][C]) and (M[R][C] = M[R][C - 1]) and
          (M[R][C] = M[R - 1][C - 1]) then
          Inc(Result, 3);
      end;
    Inc(Result, Abs(Dark * 20 - Size * Size * 10) div (Size * Size) * 10);
  end;

  function Masked(Mask, R, C: Integer): Boolean;
  begin
    case Mask of
      0: Result := (R + C) mod 2 = 0;
      1: Result := R mod 2 = 0;
      2: Result := C mod 3 = 0;
      3: Result := (R + C) mod 3 = 0;
      4: Result := (R div 2 + C div 3) mod 2 = 0;
      5: Result := (R * C) mod 2 + (R * C) mod 3 = 0;
      6: Result := ((R * C) mod 2 + (R * C) mod 3) mod 2 = 0;
    else
      Result := ((R + C) mod 2 + (R * C) mod 3) mod 2 = 0;
    end;
  end;

var
  Bytes, Data: TBytes;
  Version, I, R, C, BitPos, Best, BestScore, Score, Mask, Step: Integer;
  Plain, BestM: TQrMatrix;

  procedure AddBits(Value, Count: Integer);
  var
    K: Integer;
  begin
    for K := Count - 1 downto 0 do
    begin
      if (Value shr K) and 1 = 1 then
        Data[BitPos div 8] := Data[BitPos div 8] or ($80 shr (BitPos mod 8));
      Inc(BitPos);
    end;
  end;

  function CopyOf(const Src: TQrMatrix): TQrMatrix;
  var
    K: Integer;
  begin
    SetLength(Result, Size);
    for K := 0 to Size - 1 do
      Result[K] := Copy(Src[K]);
  end;

begin
  Bytes := TEncoding.UTF8.GetBytes(Text);
  Version := 1;
  while (Version <= 5) and (Length(Bytes) + 2 > DataBytes[Version]) do
    Inc(Version);
  if Version > 5 then
    raise EArgumentException.Create('Der Text ist zu lang für den QR-Code');
  Size := 17 + 4 * Version;
  SetLength(M, Size, Size);
  SetLength(Fixed, Size, Size);

  SetLength(Data, DataBytes[Version]);
  BitPos := 0;
  AddBits(4, 4); // Bytes
  AddBits(Length(Bytes), 8);
  for I := 0 to High(Bytes) do
    AddBits(Bytes[I], 8);
  I := (BitPos + 4 + 7) div 8; // Ende-Kennung, dann Füllbytes
  Step := 0;
  while I < Length(Data) do
  begin
    if Odd(Step) then
      Data[I] := $11
    else
      Data[I] := $EC;
    Inc(I);
    Inc(Step);
  end;
  Data := Data + QrErrorCode(Data, EccBytes[Version]);

  for I := 0 to Size - 1 do
  begin
    Put(6, I, not Odd(I));
    Put(I, 6, not Odd(I));
  end;
  Finder(3, 3);
  Finder(3, Size - 4);
  Finder(Size - 4, 3);
  if Version > 1 then
    for R := -2 to 2 do
      for C := -2 to 2 do
        Put(Size - 7 + R, Size - 7 + C, (Abs(R) = 2) or (Abs(C) = 2) or ((R = 0) and (C = 0)));
  Format(0); // belegt die Plätze

  // Daten im Zickzack von rechts unten
  BitPos := 0;
  C := Size - 1;
  while C > 0 do
  begin
    if C = 6 then
      C := 5;
    for I := 0 to Size - 1 do
      for Step := 0 to 1 do
      begin
        R := I;
        if ((C + 1) and 2) = 0 then
          R := Size - 1 - I;
        if not Fixed[R][C - Step] then
        begin
          if BitPos < Length(Data) * 8 then
            M[R][C - Step] := (Data[BitPos div 8] shr (7 - BitPos mod 8)) and 1 = 1;
          Inc(BitPos);
        end;
      end;
    Dec(C, 2);
  end;

  Plain := CopyOf(M);
  Best := -1;
  BestScore := MaxInt;
  for Mask := 0 to 7 do
  begin
    M := CopyOf(Plain);
    for R := 0 to Size - 1 do
      for C := 0 to Size - 1 do
        if not Fixed[R][C] and Masked(Mask, R, C) then
          M[R][C] := not M[R][C];
    Format(Mask);
    Score := Penalty;
    if Score < BestScore then
    begin
      BestScore := Score;
      Best := Mask;
      BestM := M;
    end;
  end;
  Assert(Best >= 0);
  Result := BestM;
end;

end.
