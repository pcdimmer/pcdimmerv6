unit PCD.Clock;

{ Zeitgeber für Zeitleisten.

  TShowClock ist die Uhr einer Zeitleiste. Läuft Musik, gibt die Soundkarte die Zeit
  vor (AudioAt), sonst die Uhr des Rechners. Mit MIDI-Timecode folgt sie dem
  Empfänger TTimecode. Alle Methoden dürfen aus jedem Thread aufgerufen werden; die
  aktuelle Zeit (Millisekunden, Zeitbasis des Kernels) wird immer mitgegeben. }

interface

uses
  System.SysUtils, System.SyncObjs;

type
  TTimecodeFormat = (tf24, tf25, tf30Drop, tf30);

  /// Empfängt MIDI-Timecode (MTC)
  TTimecode = class
  private
    FLock: TCriticalSection;
    FPieces: array [0 .. 7] of Byte;
    FExpected: Integer; // nächstes Stück einer lückenlosen Folge
    FLocked: Boolean;
    FQuarters: Integer; // Viertelbilder seit dem letzten vollständigen Code
    FCode: Double;      // Millisekunden
    FSince: Double;     // Zeitpunkt, an dem der Code 0 gewesen wäre
    FLast: Double;      // letzter Empfang
    FHeld: Double;      // Stand, solange nichts läuft
    FFormat: TTimecodeFormat;
    FSeen: Boolean;
    procedure Reached(CodeMs, AtMs: Double);
  public
    constructor Create;
    destructor Destroy; override;
    /// Datenbyte einer Viertelbild-Nachricht ($F1)
    procedure QuarterFrame(Data: Byte; AtMs: Double);
    /// Vollständiger Code beim Positionieren (F0 7F .. 01 01 hh mm ss ff F7)
    function SysEx(const Data: TBytes; AtMs: Double): Boolean;
    function Position(NowMs: Double): Double;
    function Running(NowMs: Double): Boolean;
    /// Es kam schon einmal Timecode an
    property Seen: Boolean read FSeen;
    property Format: TTimecodeFormat read FFormat;
  end;

  TClockState = record
    Generation: Integer; // wechselt bei jedem Start und Sprung
    Running: Boolean;
    Position: Double;    // ohne Wiederholung gezählt
    Following: Boolean;  // folgt Timecode, die Musik passt sich an
  end;

  TShowClock = class
  private
    FLock: TCriticalSection;
    FGeneration: Integer;
    FPlaying: Boolean;
    FBase, FSince: Double; // Stand beim Start und Zeitpunkt dazu
    FWaitUntil: Double;    // größer 0: wartet auf die Soundkarte
    FSynced: Boolean;
    FLoop: Boolean;
    FLoopFrom, FLoopTo: Double;
    FTimecode: TTimecode;  // oder nil
    FTimecodeOffset: Double;
    function Raw(NowMs: Double): Double;
    function Wrapped(Position: Double): Double;
    procedure Restart(Position, NowMs: Double);
  public
    /// Beim Start auf die Soundkarte warten
    HasAudio: Boolean;
    /// Licht früher (positiv) oder später schalten
    LeadMs: Double;
    constructor Create;
    destructor Destroy; override;
    procedure Play(NowMs: Double);
    procedure Pause(NowMs: Double);
    procedure Seek(Position, NowMs: Double);
    procedure SetLoop(Active: Boolean; FromMs, ToMs, NowMs: Double);
    procedure Follow(Timecode: TTimecode; OffsetMs: Double);
    /// Stelle auf der Zeitleiste
    function Position(NowMs: Double): Double;
    /// Läuft gerade; mit Timecode nur, solange welcher ankommt
    function Running(NowMs: Double): Boolean;
    function Following: Boolean;
    /// Gestartet, auch wenn gerade auf Timecode gewartet wird
    property Playing: Boolean read FPlaying;

    { Für die Musikausgabe }
    function State(NowMs: Double): TClockState;
    function Loops(out FromMs, ToMs: Double): Boolean;
    /// Zum Zeitpunkt AtMs war genau diese Stelle zu hören (ohne Wiederholung gezählt)
    procedure AudioAt(Generation: Integer; Position, AtMs: Double);
    /// Es kommt kein Ton: nicht weiter warten
    procedure AudioMissing(Generation: Integer; NowMs: Double);
  end;

const
  FrameRates: array [TTimecodeFormat] of Double = (24, 25, 30000 / 1001, 30);

/// "1:23,456", ab einer Stunde "1:02:03,456"
function TimeText(Ms: Double; Digits: Integer = 3): string;
/// Versteht "83,4", "1:23,4" und "1:02:03"
function ParseTime(const Text: string; out Ms: Integer): Boolean;
/// "01:02:03:04" mit Bildnummer
function TimecodeText(Ms: Double; Format: TTimecodeFormat): string;

implementation

uses
  System.Math;

const
  AudioTimeout = 10000;

function TimeText(Ms: Double; Digits: Integer): string;
var
  Scale, T, Sec: Int64;
begin
  Digits := EnsureRange(Digits, 0, 3);
  Scale := Round(IntPower(10, Digits));
  if Ms < 0 then
    Exit('-' + TimeText(-Ms, Digits));
  T := Trunc(Ms * Scale / 1000 + 0.0001);
  Sec := T div Scale;
  if Sec >= 3600 then
    Result := System.SysUtils.Format('%d:%.2d:%.2d', [Sec div 3600, Sec div 60 mod 60, Sec mod 60])
  else
    Result := System.SysUtils.Format('%d:%.2d', [Sec div 60, Sec mod 60]);
  if Digits > 0 then
    Result := Result + ',' + System.SysUtils.Format('%.*d', [Digits, T mod Scale]);
end;

function ParseTime(const Text: string; out Ms: Integer): Boolean;
var
  Parts: TArray<string>;
  I: Integer;
  V, Sum: Double;
begin
  Parts := Trim(Text).Replace(',', '.').Split([':']);
  Result := InRange(Length(Parts), 1, 3);
  Sum := 0;
  for I := 0 to High(Parts) do
  begin
    Result := Result and TryStrToFloat(Trim(Parts[I]), V, TFormatSettings.Invariant) and (V >= 0) and
      ((I = 0) or (V < 60)) and ((I = High(Parts)) or (Frac(V) = 0));
    if not Result then
      Exit;
    Sum := Sum * 60 + V;
  end;
  Result := Result and (Sum <= 24 * 3600);
  if Result then
    Ms := Round(Sum * 1000);
end;

function CodeToMs(H, M, S, F: Integer; Format: TTimecodeFormat): Double;
var
  Frames, Minutes: Int64;
begin
  case Format of
    tf24: Frames := 24;
    tf25: Frames := 25;
  else
    Frames := 30;
  end;
  Minutes := H * 60 + M;
  Frames := (Minutes * 60 + S) * Frames + F;
  if Format = tf30Drop then
    Dec(Frames, 2 * (Minutes - Minutes div 10)); // jede Minute fehlen zwei Nummern, außer jeder zehnten
  Result := Frames * 1000 / FrameRates[Format];
end;

function TimecodeText(Ms: Double; Format: TTimecodeFormat): string;
var
  F, N, D, M: Int64;
begin
  if Ms < 0 then
    Ms := 0;
  F := Trunc(Ms * FrameRates[Format] / 1000 + 0.001);
  N := Round(FrameRates[Format]);
  if Format = tf30Drop then
  begin
    D := F div 17982; // zehn Minuten
    M := F mod 17982;
    F := F + 18 * D;
    if M >= 1800 then
      F := F + 2 * ((M - 1800) div 1798 + 1);
  end;
  Result := System.SysUtils.Format('%.2d:%.2d:%.2d:%.2d', [F div (N * 3600), F div (N * 60) mod 60, F div N mod 60, F mod N]);
end;

{ TTimecode }

constructor TTimecode.Create;
begin
  inherited;
  FLock := TCriticalSection.Create;
  FLast := -1E9;
  FFormat := tf25;
end;

destructor TTimecode.Destroy;
begin
  FLock.Free;
  inherited;
end;

procedure TTimecode.Reached(CodeMs, AtMs: Double);
var
  Since: Double;
begin
  Since := AtMs - CodeMs;
  // Schwankungen der Übertragung glätten, Sprünge sofort übernehmen
  if (AtMs - FLast > 120) or (Abs(Since - FSince) > 50) then
    FSince := Since
  else
    FSince := FSince + (Since - FSince) * 0.15;
  FLast := AtMs;
  FHeld := CodeMs;
  FSeen := True;
end;

procedure TTimecode.QuarterFrame(Data: Byte; AtMs: Double);
var
  Piece, H, M, S, F: Integer;
begin
  FLock.Enter;
  try
    Piece := Data shr 4 and 7;
    if AtMs - FLast > 500 then
      FLocked := False;
    if Piece <> FExpected then
    begin
      // Lücke oder rückwärts: neu anfangen
      FLocked := False;
      FExpected := 0;
      if Piece <> 0 then
        Exit;
    end;
    FPieces[Piece] := Data and $F;
    FExpected := (Piece + 1) and 7;
    if Piece = 7 then
    begin
      F := FPieces[0] or (FPieces[1] and 1) shl 4;
      S := FPieces[2] or (FPieces[3] and 3) shl 4;
      M := FPieces[4] or (FPieces[5] and 3) shl 4;
      H := FPieces[6] or (FPieces[7] and 1) shl 4;
      FFormat := TTimecodeFormat(FPieces[7] shr 1 and 3);
      FCode := CodeToMs(H, M, S, F, FFormat);
      // Der Code gilt für das erste Stück, seitdem sind sieben Viertelbilder vergangen
      FQuarters := 7;
      FLocked := True;
    end
    else if FLocked then
      Inc(FQuarters);
    if FLocked then
      Reached(FCode + FQuarters * 250 / FrameRates[FFormat], AtMs);
  finally
    FLock.Leave;
  end;
end;

function TTimecode.SysEx(const Data: TBytes; AtMs: Double): Boolean;
begin
  Result := (Length(Data) >= 10) and (Data[0] = $F0) and (Data[1] = $7F) and (Data[3] = 1) and (Data[4] = 1);
  if not Result then
    Exit;
  FLock.Enter;
  try
    FFormat := TTimecodeFormat(Data[5] shr 5 and 3);
    FHeld := CodeToMs(Data[5] and $1F, Data[6] and $3F, Data[7] and $3F, Data[8] and $1F, FFormat);
    FLast := -1E9; // steht, bis Viertelbilder kommen
    FLocked := False;
    FExpected := 0;
    FSeen := True;
  finally
    FLock.Leave;
  end;
end;

function TTimecode.Running(NowMs: Double): Boolean;
begin
  FLock.Enter;
  try
    Result := NowMs - FLast < 150;
  finally
    FLock.Leave;
  end;
end;

function TTimecode.Position(NowMs: Double): Double;
begin
  FLock.Enter;
  try
    if NowMs - FLast < 150 then
      Result := NowMs - FSince
    else
      Result := FHeld;
  finally
    FLock.Leave;
  end;
end;

{ TShowClock }

constructor TShowClock.Create;
begin
  inherited;
  FLock := TCriticalSection.Create;
end;

destructor TShowClock.Destroy;
begin
  FLock.Free;
  inherited;
end;

function TShowClock.Raw(NowMs: Double): Double;
begin
  if FTimecode <> nil then
    Exit(FTimecode.Position(NowMs) - FTimecodeOffset);
  if not FPlaying then
    Exit(FBase);
  if FWaitUntil > 0 then
  begin
    if NowMs < FWaitUntil then
      Exit(FBase);
    FWaitUntil := 0;
    FSince := NowMs;
  end;
  Result := FBase + Max(0, NowMs - FSince);
end;

function TShowClock.Wrapped(Position: Double): Double;
var
  Len: Double;
begin
  Result := Position;
  Len := FLoopTo - FLoopFrom;
  // Wer hinter der Wiederholung startet, bleibt dort
  if FLoop and (FTimecode = nil) and (Len >= 1) and (FBase < FLoopTo) and (Position >= FLoopTo) then
    Result := FLoopFrom + (Position - FLoopFrom) - Floor((Position - FLoopFrom) / Len) * Len;
end;

procedure TShowClock.Restart(Position, NowMs: Double);
begin
  FBase := Max(0, Position);
  FSince := NowMs;
  FSynced := False;
  FWaitUntil := 0;
  if FPlaying and HasAudio then
    FWaitUntil := NowMs + AudioTimeout;
  Inc(FGeneration);
end;

procedure TShowClock.Play(NowMs: Double);
begin
  FLock.Enter;
  try
    if FPlaying then
      Exit;
    FPlaying := True;
    Restart(FBase, NowMs);
  finally
    FLock.Leave;
  end;
end;

procedure TShowClock.Pause(NowMs: Double);
var
  Position: Double;
begin
  FLock.Enter;
  try
    if not FPlaying then
      Exit;
    Position := Wrapped(Raw(NowMs));
    FPlaying := False;
    Restart(Position, NowMs);
  finally
    FLock.Leave;
  end;
end;

procedure TShowClock.Seek(Position, NowMs: Double);
begin
  FLock.Enter;
  try
    Restart(Position, NowMs);
  finally
    FLock.Leave;
  end;
end;

procedure TShowClock.SetLoop(Active: Boolean; FromMs, ToMs, NowMs: Double);
var
  Position: Double;
begin
  FLock.Enter;
  try
    if (FLoop = Active) and (not Active or (FLoopFrom = FromMs) and (FLoopTo = ToMs)) then
      Exit;
    Position := Wrapped(Raw(NowMs));
    FLoop := Active;
    FLoopFrom := FromMs;
    FLoopTo := ToMs;
    if FPlaying then
      Restart(Position, NowMs);
  finally
    FLock.Leave;
  end;
end;

procedure TShowClock.Follow(Timecode: TTimecode; OffsetMs: Double);
begin
  FLock.Enter;
  try
    if FTimecode <> Timecode then
      Inc(FGeneration);
    FTimecode := Timecode;
    FTimecodeOffset := OffsetMs;
  finally
    FLock.Leave;
  end;
end;

function TShowClock.Following: Boolean;
begin
  Result := FTimecode <> nil;
end;

function TShowClock.Position(NowMs: Double): Double;
begin
  FLock.Enter;
  try
    Result := Wrapped(Raw(NowMs));
  finally
    FLock.Leave;
  end;
end;

function TShowClock.Running(NowMs: Double): Boolean;
begin
  FLock.Enter;
  try
    Result := FPlaying and ((FTimecode = nil) or FTimecode.Running(NowMs));
  finally
    FLock.Leave;
  end;
end;

function TShowClock.State(NowMs: Double): TClockState;
begin
  FLock.Enter;
  try
    Result.Generation := FGeneration;
    Result.Position := Raw(NowMs);
    Result.Following := FTimecode <> nil;
    Result.Running := FPlaying and ((FTimecode = nil) or FTimecode.Running(NowMs));
  finally
    FLock.Leave;
  end;
end;

function TShowClock.Loops(out FromMs, ToMs: Double): Boolean;
begin
  FLock.Enter;
  try
    FromMs := FLoopFrom;
    ToMs := FLoopTo;
    Result := FLoop and (FTimecode = nil) and (FBase < FLoopTo) and (FLoopTo - FLoopFrom >= 1);
  finally
    FLock.Leave;
  end;
end;

procedure TShowClock.AudioAt(Generation: Integer; Position, AtMs: Double);
var
  Since: Double;
begin
  FLock.Enter;
  try
    if (Generation <> FGeneration) or not FPlaying or (FTimecode <> nil) then
      Exit;
    Since := AtMs - (Position - FBase);
    if not FSynced or (Abs(Since - FSince) > 100) then
      FSince := Since
    else
      FSince := FSince + (Since - FSince) * 0.05; // Messfehler glätten
    FSynced := True;
    FWaitUntil := 0;
  finally
    FLock.Leave;
  end;
end;

procedure TShowClock.AudioMissing(Generation: Integer; NowMs: Double);
begin
  FLock.Enter;
  try
    if (Generation = FGeneration) and (FWaitUntil > 0) then
    begin
      FWaitUntil := 0;
      FSince := NowMs;
    end;
  finally
    FLock.Leave;
  end;
end;

end.
