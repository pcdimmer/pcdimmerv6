unit PCD.Beat;

{ Hört auf die Soundkarte und meldet Bassschläge.

  Ein Bandpass lässt nur den eingestellten Bereich durch. Ein Schlag ist, was dort in
  kurzer Zeit deutlich lauter wird, gemessen an den lautesten Stellen der letzten
  Sekunden. Dadurch muss niemand den Pegel einstellen. Das geht schneller als über eine
  FFT, die erst einen ganzen Abschnitt sammeln muss; sie dient hier nur der Anzeige. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs, PCD.Types, PCD.Items, PCD.Wasapi;

const
  /// Vor der Kennung eines Wiedergabegeräts: mithören, was der PC dort abspielt
  LoopPrefix = 'loop:';
  BeatSampleRate = 48000;
  SpectrumSize = 4096;

type
  TBiquad = record
    B0, B1, B2, A1, A2, Z1, Z2: Double;
    procedure Design(HighPass: Boolean; Hz, Q: Double);
    function Run(X: Double): Double; inline;
  end;

  /// Findet Schläge in einem Tonsignal mit 48 kHz
  TBeatDetector = class
  private
    FFilters: array [0 .. 3] of TBiquad;
    FEnvelope, FPeak, FShare: Double;
    FRecent: array [0 .. 11] of Double; // Hüllkurve der letzten 60 ms
    FHop, FSample, FSince: Integer;
    FArmed: Boolean;
    function EndHop: Boolean;
  public
    constructor Create;
    procedure Configure(const S: TBeatSettings);
    /// True, wenn hier ein Schlag beginnt
    function Feed(Sample: Single): Boolean;
  end;

  TBeatListener = class(TThread)
  private
    FDeviceId, FOpenId: string;
    FOnHit: TProc;
    FLock: TCriticalSection;
    FDetector: TBeatDetector;
    FRing: array [0 .. SpectrumSize - 1] of Single;
    FRingPos: Integer;
    FError: string;
    FHits: Integer;
    FLoudAt: Double;
    FClient: IAudioClient;
    FCapture: IAudioCaptureClient;
    procedure Open;
    procedure Close;
    procedure Read;
    function GetError: string;
    procedure SetError(const Value: string);
  protected
    procedure Execute; override;
  public
    /// OnHit kommt aus dem Thread der Tonaufnahme
    constructor Create(const DeviceId: string; const Settings: TBeatSettings; const OnHit: TProc);
    destructor Destroy; override;
    procedure Configure(const Settings: TBeatSettings);
    /// Wertet Töne aus; nil = Stille
    procedure Process(Samples: PSingle; Count, Channels: Integer);
    /// Lautstärke (0..1) in Bands Abschnitten zwischen LowHz und HighHz, logarithmisch geteilt
    function Spectrum(Bands: Integer; LowHz, HighHz: Double): TArray<Single>;
    /// In den letzten Sekunden kam überhaupt Ton an
    function HasSignal: Boolean;
    property DeviceId: string read FDeviceId;
    property Error: string read GetError;
    property Hits: Integer read FHits;
  end;

implementation

uses
  PCD.Lang, System.Math, Winapi.ActiveX;

const
  Hop = 240;         // 5 ms
  MinGap = 44;       // 220 ms: schneller als 270 BPM ist kein Takt
  ReleaseMs = 80;
  PeakMs = 4000;
  Quiet = 0.0003;    // -70 dB
  Loopback = $00020000;
  Convert = $80000000 or $08000000;

{ TBiquad }

procedure TBiquad.Design(HighPass: Boolean; Hz, Q: Double);
var
  W, Alpha, C, A0: Double;
begin
  W := 2 * Pi * EnsureRange(Hz, 5, 20000) / BeatSampleRate;
  C := Cos(W);
  Alpha := Sin(W) / (2 * Q);
  A0 := 1 + Alpha;
  if HighPass then
  begin
    B0 := (1 + C) / 2 / A0;
    B1 := -(1 + C) / A0;
  end
  else
  begin
    B0 := (1 - C) / 2 / A0;
    B1 := (1 - C) / A0;
  end;
  B2 := B0;
  A1 := -2 * C / A0;
  A2 := (1 - Alpha) / A0;
end;

function TBiquad.Run(X: Double): Double;
begin
  Result := B0 * X + Z1;
  Z1 := B1 * X - A1 * Result + Z2;
  Z2 := B2 * X - A2 * Result;
end;

{ TBeatDetector }

constructor TBeatDetector.Create;
begin
  inherited;
  FArmed := True;
  FSince := MinGap;
  Configure(TBeatSettings.Default);
end;

procedure TBeatDetector.Configure(const S: TBeatSettings);
const
  // Butterworth vierter Ordnung
  Q: array [0 .. 1] of Double = (0.5412, 1.3066);
var
  I: Integer;
begin
  for I := 0 to 1 do
  begin
    FFilters[I].Design(True, S.LowHz, Q[I]);
    FFilters[2 + I].Design(False, S.HighHz, Q[I]);
  end;
  FShare := 0.6 - 0.45 * S.Sensitivity;
end;

function TBeatDetector.Feed(Sample: Single): Boolean;
const
  Release = 1 / (ReleaseMs * BeatSampleRate / 1000);
var
  X: Double;
  I: Integer;
begin
  X := Sample + 1E-15; // hält die Filter von winzigen, langsam zu rechnenden Zahlen fern
  for I := 0 to High(FFilters) do
    X := FFilters[I].Run(X);
  X := Abs(X);
  if X > FEnvelope then
    FEnvelope := X
  else
    FEnvelope := FEnvelope * (1 - Release);
  Inc(FSample);
  Result := False;
  if FSample = Hop then
  begin
    FSample := 0;
    Result := EndHop;
  end;
end;

function TBeatDetector.EndHop: Boolean;
var
  Rise: Double;
begin
  Rise := FEnvelope - MinValue(FRecent);
  FRecent[FHop] := FEnvelope;
  FHop := (FHop + 1) mod Length(FRecent);
  FPeak := Max(FPeak * (1 - Hop * 1000 / BeatSampleRate / PeakMs), FEnvelope);
  Inc(FSince);
  if Rise < FPeak * FShare / 2 then
    FArmed := True;
  Result := FArmed and (FSince >= MinGap) and (FEnvelope > Quiet) and (Rise > FPeak * FShare);
  if Result then
  begin
    FArmed := False;
    FSince := 0;
  end;
end;

{ TBeatListener }

constructor TBeatListener.Create(const DeviceId: string; const Settings: TBeatSettings; const OnHit: TProc);
begin
  FDeviceId := DeviceId;
  FOnHit := OnHit;
  FLock := TCriticalSection.Create;
  FDetector := TBeatDetector.Create;
  FDetector.Configure(Settings);
  FLoudAt := -1E9;
  inherited Create(False);
end;

destructor TBeatListener.Destroy;
begin
  inherited; // wartet auf das Ende des Threads
  FDetector.Free;
  FLock.Free;
end;

function TBeatListener.GetError: string;
begin
  FLock.Enter;
  try
    Result := FError;
    UniqueString(Result);
  finally
    FLock.Leave;
  end;
end;

procedure TBeatListener.SetError(const Value: string);
begin
  FLock.Enter;
  try
    FError := Value;
  finally
    FLock.Leave;
  end;
end;

procedure TBeatListener.Configure(const Settings: TBeatSettings);
begin
  FLock.Enter;
  try
    FDetector.Configure(Settings);
  finally
    FLock.Leave;
  end;
end;

procedure TBeatListener.Process(Samples: PSingle; Count, Channels: Integer);
var
  I, K, Hit: Integer;
  V, Loud: Single;
begin
  Hit := 0;
  Loud := 0;
  FLock.Enter;
  try
    for I := 1 to Count do
    begin
      V := 0;
      if Samples <> nil then
      begin
        for K := 1 to Channels do
        begin
          V := V + Samples^;
          Inc(Samples);
        end;
        V := V / Channels;
        if IsNan(V) or IsInfinite(V) then
          V := 0; // würde sonst für immer im Filter bleiben
        Loud := Max(Loud, Abs(V));
      end;
      FRing[FRingPos] := V;
      FRingPos := (FRingPos + 1) mod SpectrumSize;
      if FDetector.Feed(V) then
        Inc(Hit);
    end;
    if Loud > 0.001 then
      FLoudAt := NowMs;
    Inc(FHits, Hit);
  finally
    FLock.Leave;
  end;
  if (Hit > 0) and Assigned(FOnHit) then
    FOnHit();
end;

function TBeatListener.HasSignal: Boolean;
begin
  Result := NowMs - FLoudAt < 2000;
end;

function TBeatListener.Spectrum(Bands: Integer; LowHz, HighHz: Double): TArray<Single>;
var
  Re, Im: TArray<Double>;
  I, J, K, Len, Half, First, Last: Integer;
  T, U, WRe, WIm, Si, Co: Double;
begin
  SetLength(Re, SpectrumSize);
  SetLength(Im, SpectrumSize);
  FLock.Enter;
  try
    for I := 0 to SpectrumSize - 1 do
      Re[I] := FRing[(FRingPos + I) mod SpectrumSize] * (0.5 - 0.5 * Cos(2 * Pi * I / SpectrumSize));
  finally
    FLock.Leave;
  end;
  J := 0;
  for I := 1 to SpectrumSize - 1 do
  begin
    K := SpectrumSize shr 1;
    while J and K <> 0 do
    begin
      J := J xor K;
      K := K shr 1;
    end;
    J := J or K;
    if I < J then
    begin
      T := Re[I];
      Re[I] := Re[J];
      Re[J] := T;
    end;
  end;
  Len := 2;
  while Len <= SpectrumSize do
  begin
    Half := Len div 2;
    for K := 0 to Half - 1 do
    begin
      SinCos(-2 * Pi * K / Len, Si, Co);
      I := K;
      while I < SpectrumSize do
      begin
        J := I + Half;
        WRe := Re[J] * Co - Im[J] * Si;
        WIm := Re[J] * Si + Im[J] * Co;
        Re[J] := Re[I] - WRe;
        Im[J] := Im[I] - WIm;
        Re[I] := Re[I] + WRe;
        Im[I] := Im[I] + WIm;
        Inc(I, Len);
      end;
    end;
    Len := Len * 2;
  end;
  SetLength(Result, Bands);
  for I := 0 to Bands - 1 do
  begin
    T := LowHz * Power(HighHz / LowHz, I / Bands) * SpectrumSize / BeatSampleRate;
    U := LowHz * Power(HighHz / LowHz, (I + 1) / Bands) * SpectrumSize / BeatSampleRate;
    First := EnsureRange(Round(T), 1, SpectrumSize div 2 - 1);
    Last := EnsureRange(Max(First, Round(U) - 1), First, SpectrumSize div 2 - 1);
    T := 0;
    for K := First to Last do
      T := Max(T, Hypot(Re[K], Im[K]) * 4 / SpectrumSize);
    // -72 dB bis 0 dB
    Result[I] := EnsureRange(1 + 20 * Log10(Max(T, 1E-9)) / 72, 0, 1);
  end;
end;

procedure TBeatListener.Open;
var
  E: IMMDeviceEnumerator;
  D: IMMDevice;
  F: TWaveFormat;
  Loop: Boolean;
  Id: string;
  P: PWideChar;
  Code: HResult;
begin
  E := Enumerator;
  Loop := FDeviceId.StartsWith(LoopPrefix);
  Id := FDeviceId;
  if Loop then
    Id := Id.Substring(Length(LoopPrefix));
  FOpenId := '';
  if Id = '' then
  begin
    if Loop then
      Check(E.GetDefaultAudioEndpoint(0, 1, D), Tr('Es ist keine Soundkarte angeschlossen'))
    else
      Check(E.GetDefaultAudioEndpoint(1, 1, D), Tr('Es ist kein Mikrofon oder Eingang angeschlossen'));
    if Succeeded(D.GetId(P)) then
    begin
      FOpenId := P;
      CoTaskMemFree(P);
    end;
  end
  else if Failed(E.GetDevice(PChar(Id), D)) then
    raise EPCDError.Create(Tr('Der gewählte Toneingang ist nicht angeschlossen'));
  Check(D.Activate(IAudioClient, CLSCTX_ALL, nil, FClient), Tr('Der Toneingang lässt sich nicht öffnen'));
  F.Tag := 3; // Fließkomma
  F.Channels := 2;
  F.SamplesPerSec := BeatSampleRate;
  F.BitsPerSample := 32;
  F.BlockAlign := 8;
  F.AvgBytesPerSec := BeatSampleRate * 8;
  F.Size := 0;
  Code := FClient.Initialize(0, Convert or DWORD(IfThen(Loop, Loopback, 0)), 200 * 10000, 0, F, nil);
  if Code = E_ACCESSDENIED then
    raise EPCDError.Create(Tr('Windows erlaubt den Zugriff auf das Mikrofon nicht. Schalte ihn in den ' +
      'Windows-Einstellungen unter "Datenschutz", "Mikrofon" für Desktop-Apps ein.'));
  Check(Code, Tr('Der Toneingang lässt sich nicht öffnen'));
  Check(FClient.GetService(IAudioCaptureClient, FCapture), Tr('Der Toneingang lässt sich nicht öffnen'));
  Check(FClient.Start, Tr('Der Toneingang lässt sich nicht öffnen'));
end;

procedure TBeatListener.Close;
begin
  if FClient <> nil then
    FClient.Stop;
  FCapture := nil;
  FClient := nil;
end;

procedure TBeatListener.Read;
const
  Silent = 2;
var
  Frames: UINT32;
  Flags: DWORD;
  Buf: Pointer;
begin
  while not Terminated do
  begin
    Check(FCapture.GetNextPacketSize(Frames), Tr('Der Toneingang antwortet nicht'));
    if Frames = 0 then
      Exit;
    Check(FCapture.GetBuffer(Buf, Frames, Flags, nil, nil), Tr('Der Toneingang antwortet nicht'));
    try
      if Flags and Silent <> 0 then
        Buf := nil;
      Process(Buf, Frames, 2);
    finally
      FCapture.ReleaseBuffer(Frames);
    end;
  end;
end;

procedure TBeatListener.Execute;
var
  Opened: Boolean;
  RetryAt, CheckAt, DataAt: Double;
  Before: Integer;
  D: IMMDevice;
  P: PWideChar;
  Same: Boolean;
begin
  NameThreadForDebugging('PCD Takt');
  if FDeviceId = SilentDevice then
    Exit;
  Priority := tpHigher;
  CoInitializeEx(nil, COINIT_MULTITHREADED);
  try
    Opened := False;
    RetryAt := 0;
    CheckAt := 0;
    DataAt := 0;
    while not Terminated do
    begin
      Sleep(5);
      try
        if not Opened then
        begin
          if NowMs < RetryAt then
            Continue;
          Open;
          Opened := True;
          SetError('');
          CheckAt := NowMs + 2000;
          DataAt := NowMs;
        end;
        Before := FRingPos;
        Read;
        if FRingPos <> Before then
          DataAt := NowMs
        else if NowMs - DataAt > 100 then
        begin
          // Beim Mithören schweigt Windows ganz, wenn nichts abgespielt wird
          Process(nil, Round((NowMs - DataAt) * BeatSampleRate / 1000), 1);
          DataAt := NowMs;
        end;
        if (FOpenId <> '') and (NowMs > CheckAt) then
        begin
          // Anderes Standardgerät eingestellt?
          CheckAt := NowMs + 2000;
          if Succeeded(Enumerator.GetDefaultAudioEndpoint(Ord(not FDeviceId.StartsWith(LoopPrefix)), 1, D)) and
            Succeeded(D.GetId(P)) then
          begin
            Same := FOpenId = string(P);
            CoTaskMemFree(P);
            if not Same then
            begin
              Close;
              Opened := False;
            end;
          end;
          D := nil;
        end;
      except
        on E: Exception do
        begin
          // Abgezogen oder gesperrt: jede Sekunde ein neuer Versuch
          SetError(E.Message);
          Close;
          Opened := False;
          RetryAt := NowMs + 1000;
        end;
      end;
    end;
    D := nil;
    Close;
  finally
    CoUninitialize;
  end;
end;

end.
