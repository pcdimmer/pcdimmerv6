unit App.Midi;

{ MIDI-Ein- und -Ausgänge über die Windows-Multimedia-Schnittstelle. Ein- und
  Ausgang eines Geräts gehören über ihren Namen zusammen. }

interface

uses
  Winapi.Windows, Winapi.MMSystem, System.SysUtils, System.Classes, System.Generics.Collections, PCD.Clock;

type
  /// Führt etwas im Hauptthread aus; darf aus jedem Thread aufgerufen werden
  TPostProc = reference to procedure(const P: TProc);

  TMidiPort = class;
  TMidiEvent = procedure(Port: TMidiPort; const Data: TBytes) of object;

  TMidiPort = class
  private
    FIn: HMIDIIN;
    FOut: HMIDIOUT;
    FPending: TList<PMidiHdr>;
    FPost: TPostProc;
    FOnMessage: TMidiEvent;
    FAlive: IInterface; // verhindert Zustellung nach dem Schließen
    FTimecode: TTimecode;
    FLong: array [0 .. 1] of TMidiHdr; // Empfangspuffer für lange Nachrichten
    FLongData: array [0 .. 1, 0 .. 511] of Byte;
    procedure FreeDone(Wait: Boolean);
  public
    Name: string;
    Error: string;
    constructor Create(const AName: string; InIndex, OutIndex: Integer; const Post: TPostProc;
      OnMessage: TMidiEvent; Timecode: TTimecode = nil);
    destructor Destroy; override;
    procedure Send(const Data: TBytes);
    function HasOutput: Boolean;
  end;

  TMidiDevice = record
    Name: string;
    InIndex, OutIndex: Integer; // -1 = nur Eingang
  end;

/// Alle angeschlossenen Geräte mit Eingang
function MidiDevices: TArray<TMidiDevice>;

/// Übersetzt eine Kurznachricht in Quelle und Wert 0..1, z. B. "midi:cc:1:7"
function ParseMidi(const Data: TBytes; out Source: string; out Value: Double): Boolean;
/// Nachricht, die am Gerät LED oder Motorregler auf den Wert stellt; nil = nicht möglich
function BuildMidi(const Source: string; Value: Double): TBytes;
/// Schritte eines Endlosreglers aus dem Reglerwert (1..63 rechts, 65..127 links)
function RelativeSteps(Value: Double): Integer;

implementation

uses
  PCD.Lang, System.Math, System.Diagnostics;

type
  TAlive = class(TInterfacedObject)
  public
    Port: TMidiPort;
  end;

function BaseName(const Name: string): string;
var
  P: Integer;
begin
  // "MIDIIN2 (Gerät)" und "MIDIOUT2 (Gerät)" sind zwei Seiten desselben Anschlusses
  Result := Name.ToUpper.Replace('MIDIIN', '').Replace('MIDIOUT', '');
  // Windows stellt bei mehreren gleichen Geräten eine Nummer voran: "2- Gerät"
  P := Result.IndexOf('- ');
  if (P > 0) and (P <= 2) and (StrToIntDef(Result.Substring(0, P), -1) >= 0) then
    Result := Result.Substring(0, P) + Result.Substring(P + 2);
  Result := Result.Replace(' ', '');
end;

function MidiDevices: TArray<TMidiDevice>;
var
  I, K: Integer;
  InCaps: TMidiInCaps;
  OutCaps: TMidiOutCaps;
  D: TMidiDevice;
  Outs: TArray<string>;
  Used: TDictionary<string, Integer>;
begin
  Result := nil;
  Outs := nil;
  for I := 0 to Integer(midiOutGetNumDevs) - 1 do
    if midiOutGetDevCaps(I, @OutCaps, SizeOf(OutCaps)) = MMSYSERR_NOERROR then
      Outs := Outs + [BaseName(OutCaps.szPname)]
    else
      Outs := Outs + [''];
  Used := TDictionary<string, Integer>.Create;
  try
    for I := 0 to Integer(midiInGetNumDevs) - 1 do
      if midiInGetDevCaps(I, @InCaps, SizeOf(InCaps)) = MMSYSERR_NOERROR then
      begin
        D.Name := string(InCaps.szPname).Trim;
        D.InIndex := I;
        D.OutIndex := -1;
        for K := 0 to High(Outs) do
          if (Outs[K] <> '') and (Outs[K] = BaseName(InCaps.szPname)) then
          begin
            D.OutIndex := K;
            Outs[K] := '';
            Break;
          end;
        if Used.TryGetValue(D.Name, K) then
        begin
          Used[D.Name] := K + 1;
          D.Name := Format('%s #%d', [D.Name, K + 1]);
        end
        else
          Used.Add(D.Name, 1);
        Result := Result + [D];
      end;
  finally
    Used.Free;
  end;
end;

function ParseMidi(const Data: TBytes; out Source: string; out Value: Double): Boolean;
var
  Channel: Integer;
begin
  Result := False;
  if Length(Data) < 2 then
    Exit;
  Channel := (Data[0] and $0F) + 1;
  Result := True;
  case Data[0] shr 4 of
    8:
      begin
        Source := Format('midi:note:%d:%d', [Channel, Data[1]]);
        Value := 0;
      end;
    9:
      begin
        Source := Format('midi:note:%d:%d', [Channel, Data[1]]);
        Value := Data[2] / 127; // Anschlagstärke 0 heißt loslassen
      end;
    $B:
      begin
        Source := Format('midi:cc:%d:%d', [Channel, Data[1]]);
        Value := Data[2] / 127;
      end;
    $C:
      begin
        Source := Format('midi:program:%d:%d', [Channel, Data[1]]);
        Value := 1;
      end;
    $E:
      begin
        Source := Format('midi:pitch:%d:0', [Channel]);
        Value := (Data[1] + Data[2] shl 7) / 16383;
      end;
  else
    Result := False;
  end;
end;

function BuildMidi(const Source: string; Value: Double): TBytes;
var
  P: TArray<string>;
  Channel, Number, V: Integer;
begin
  Result := nil;
  P := Source.Split([':']);
  if (Length(P) <> 4) or (P[0] <> 'midi') then
    Exit;
  Channel := StrToIntDef(P[2], 0) - 1;
  Number := StrToIntDef(P[3], -1);
  if not InRange(Channel, 0, 15) or not InRange(Number, 0, 127) then
    Exit;
  Value := EnsureRange(Value, 0, 1);
  V := Round(Value * 127);
  if P[1] = 'note' then
    Result := [$90 or Channel, Number, V]
  else if P[1] = 'cc' then
    Result := [$B0 or Channel, Number, V]
  else if P[1] = 'pitch' then
  begin
    V := Round(Value * 16383);
    Result := [$E0 or Channel, V and $7F, V shr 7];
  end;
end;

function RelativeSteps(Value: Double): Integer;
begin
  Result := Round(Value * 127);
  if Result > 64 then
    Result := Result - 128
  else if Result = 64 then
    Result := 0;
end;

{ TMidiPort }

function NowMs: Double;
begin
  Result := TStopwatch.GetTimeStamp * (1000 / TStopwatch.Frequency); // Zeitbasis des Kernels
end;

procedure MidiInProc(Handle: HMIDIIN; Msg: UINT; Instance, Param1, Param2: DWORD_PTR); stdcall;
var
  Data: TBytes;
  Header: PMidiHdr;
  Alive: IInterface;
  Port: TMidiPort;
begin
  Port := TMidiPort(Instance);
  if Msg = MIM_LONGDATA then
  begin
    Header := PMidiHdr(Param1);
    if Header.dwBytesRecorded = 0 then
      Exit; // Gerät wird geschlossen
    SetLength(Data, Header.dwBytesRecorded);
    Move(Header.lpData^, Data[0], Length(Data));
    if Port.FTimecode <> nil then
      Port.FTimecode.SysEx(Data, NowMs);
    // Windows verbietet, den Puffer schon hier zurückzugeben
    Alive := Port.FAlive;
    Port.FPost(
      procedure
      var
        P: TMidiPort;
      begin
        P := (Alive as TAlive).Port;
        if P <> nil then
          midiInAddBuffer(P.FIn, Header, SizeOf(TMidiHdr));
      end);
    Exit;
  end;
  if Msg <> MIM_DATA then
    Exit;
  if Byte(Param1) >= $F0 then
  begin
    // Timecode gleich hier auswerten, der Umweg über den Hauptthread wäre zu ungenau
    if (Byte(Param1) = $F1) and (Port.FTimecode <> nil) then
      Port.FTimecode.QuarterFrame(Byte(Param1 shr 8), NowMs);
    Exit;
  end;
  Data := [Byte(Param1), Byte(Param1 shr 8), Byte(Param1 shr 16)];
  Alive := Port.FAlive;
  Port.FPost(
    procedure
    var
      P: TMidiPort;
    begin
      P := (Alive as TAlive).Port;
      if (P <> nil) and Assigned(P.FOnMessage) then
        P.FOnMessage(P, Data);
    end);
end;

constructor TMidiPort.Create(const AName: string; InIndex, OutIndex: Integer; const Post: TPostProc;
  OnMessage: TMidiEvent; Timecode: TTimecode);
var
  I: Integer;
  Code: MMRESULT;
  A: TAlive;
begin
  inherited Create;
  Name := AName;
  FPost := Post;
  FOnMessage := OnMessage;
  FTimecode := Timecode;
  FPending := TList<PMidiHdr>.Create;
  A := TAlive.Create;
  A.Port := Self;
  FAlive := A;
  Code := midiInOpen(@FIn, InIndex, DWORD_PTR(@MidiInProc), DWORD_PTR(Self), CALLBACK_FUNCTION);
  if Code <> MMSYSERR_NOERROR then
  begin
    FIn := 0;
    if Code = MMSYSERR_ALLOCATED then
      Error := Tr('Ein anderes Programm benutzt das Gerät.')
    else
      Error := Format(Tr('Das Gerät lässt sich nicht öffnen (Fehler %d).'), [Code]);
    Exit;
  end;
  for I := 0 to High(FLong) do
  begin
    FLong[I].lpData := @FLongData[I];
    FLong[I].dwBufferLength := SizeOf(FLongData[I]);
    if midiInPrepareHeader(FIn, @FLong[I], SizeOf(TMidiHdr)) = MMSYSERR_NOERROR then
      midiInAddBuffer(FIn, @FLong[I], SizeOf(TMidiHdr));
  end;
  midiInStart(FIn);
  if (OutIndex >= 0) and (midiOutOpen(@FOut, OutIndex, 0, 0, CALLBACK_NULL) <> MMSYSERR_NOERROR) then
    FOut := 0;
end;

destructor TMidiPort.Destroy;
var
  I: Integer;
begin
  if FAlive <> nil then
    (FAlive as TAlive).Port := nil;
  if FIn <> 0 then
  begin
    midiInStop(FIn);
    midiInReset(FIn);
    for I := 0 to High(FLong) do
      midiInUnprepareHeader(FIn, @FLong[I], SizeOf(TMidiHdr));
    midiInClose(FIn);
  end;
  if FOut <> 0 then
  begin
    FreeDone(True);
    midiOutReset(FOut);
    FreeDone(False);
    midiOutClose(FOut);
  end;
  FPending.Free;
  inherited;
end;

function TMidiPort.HasOutput: Boolean;
begin
  Result := FOut <> 0;
end;

procedure TMidiPort.FreeDone(Wait: Boolean);
var
  I, Tries: Integer;
  H: PMidiHdr;
begin
  Tries := 0;
  repeat
    for I := FPending.Count - 1 downto 0 do
    begin
      H := FPending[I];
      if (H.dwFlags and MHDR_DONE <> 0) and
        (midiOutUnprepareHeader(FOut, H, SizeOf(TMidiHdr)) <> MIDIERR_STILLPLAYING) then
      begin
        FreeMem(H.lpData);
        Dispose(H);
        FPending.Delete(I);
      end;
    end;
    Inc(Tries);
    if Wait and (FPending.Count > 0) then
      Sleep(5);
  until not Wait or (FPending.Count = 0) or (Tries > 40);
end;

procedure TMidiPort.Send(const Data: TBytes);
var
  H: PMidiHdr;
  Msg: Cardinal;
begin
  if (FOut = 0) or (Data = nil) then
    Exit;
  if Data[0] <> $F0 then
  begin
    Msg := Data[0];
    if Length(Data) > 1 then
      Msg := Msg or Data[1] shl 8;
    if Length(Data) > 2 then
      Msg := Msg or Data[2] shl 16;
    midiOutShortMsg(FOut, Msg);
    Exit;
  end;
  FreeDone(False);
  if FPending.Count > 100 then
    Exit; // das Gerät nimmt nichts mehr an
  New(H);
  FillChar(H^, SizeOf(H^), 0);
  GetMem(H.lpData, Length(Data));
  Move(Data[0], H.lpData^, Length(Data));
  H.dwBufferLength := Length(Data);
  H.dwBytesRecorded := Length(Data);
  if (midiOutPrepareHeader(FOut, H, SizeOf(H^)) = MMSYSERR_NOERROR) and
    (midiOutLongMsg(FOut, H, SizeOf(H^)) = MMSYSERR_NOERROR) then
    FPending.Add(H)
  else
  begin
    midiOutUnprepareHeader(FOut, H, SizeOf(H^));
    FreeMem(H.lpData);
    Dispose(H);
  end;
end;

end.
