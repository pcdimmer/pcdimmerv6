unit PCD.Media;

{ Musik lesen und abspielen, mit den Bordmitteln von Windows: Media Foundation
  entpackt MP3, M4A/AAC, WMA, FLAC und WAV, WASAPI gibt aus.

  Jede Datei wird im Hintergrund einmal ganz entpackt und liegt danach in einer
  temporären Datei, die Windows beim Beenden selbst löscht. So stimmt jede Stelle auf
  die Millisekunde (beim Springen in MP3-Dateien wäre das sonst nicht so), und auch
  stundenlange Aufnahmen brauchen kaum Arbeitsspeicher. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  PCD.Types, PCD.Clock, PCD.Wasapi;

const
  SampleRate = 48000;
  PeakFrames = 480;      // 10 ms je Wert der Wellenform
  BlockPeaks = 2048;
  BlockFrames = PeakFrames * BlockPeaks; // Blockgröße passt zum 64-KB-Raster von Windows
  AudioExtensions = '.mp3;.m4a;.aac;.mp4;.wma;.wav;.flac';

type
  TStereo = record
    L, R: SmallInt;
  end;
  PStereo = ^TStereo;

  TPeak = record
    Low, High, Loud: ShortInt; // kleinster, größter Wert und mittlere Lautstärke
  end;

  TAudioState = (asLoading, asReady, asFailed);

  TAudioData = class;

  /// Zählt Verweise: Die Datei bleibt offen, solange jemand sie spielt oder zeigt
  IAudioData = interface
    function Data: TAudioData;
  end;

  TAudioData = class(TInterfacedObject, IAudioData)
  private type
    TBlock = record
      Samples: PStereo;
      Peaks: TArray<TPeak>;
    end;
    TLoader = class(TThread)
    private
      FOwner: TAudioData;
    protected
      procedure Execute; override;
    end;
  private
    FFileName: string;
    FFile: THandle;
    FBlocks: array [0 .. 4319] of TBlock; // über 24 Stunden
    FFrames: Int64;   // fertig entpackt
    FPeaks: Integer;
    FState: TAudioState;
    FError: string;
    FEstimateMs: Double;
    FLoader: TLoader;
    FPeakMin, FPeakMax, FPeakCount: Integer;
    FPeakSum: Double;
    procedure OpenStore;
    procedure Append(Source: PStereo; Count: Integer);
    procedure FinishPeak;
    procedure Decode(const Cancelled: TFunc<Boolean>);
  public
    constructor Create(const AFileName: string);
    destructor Destroy; override;
    function Data: TAudioData;
    /// Stille außerhalb der Datei
    function Sample(Index: Int64): TStereo; inline;
    function Peak(Index: Integer): TPeak; inline;
    /// Wartet auf das Ende des Entpackens (Tests)
    function WaitReady(TimeoutMs: Cardinal): Boolean;
    /// Wartet, bis die Länge bekannt ist; dauert nur Bruchteile einer Sekunde
    procedure WaitDuration;
    /// Länge; solange noch entpackt wird, die Angabe der Datei
    function DurationMs: Double;
    property FileName: string read FFileName;
    property Frames: Int64 read FFrames;
    property PeakCount: Integer read FPeaks;
    property State: TAudioState read FState;
    property Error: string read FError;
  end;

  /// Alle gerade benutzten Musikdateien
  TAudioLibrary = class
  private
    FFiles: TDictionary<string, IAudioData>;
  public
    constructor Create;
    destructor Destroy; override;
    /// Beginnt bei Bedarf mit dem Entpacken; nil = Datei fehlt
    function Get(const FileName: string): IAudioData;
    /// Behält nur diese Dateien
    procedure Keep(const FileNames: TArray<string>);
  end;

  /// Ein Stück Musik, wie es auf der Zeitleiste liegt
  TAudioPart = record
    Data: IAudioData;
    StartMs, LengthMs, OffsetMs, FadeInMs, FadeOutMs: Double;
    Volume: Single;
    Pan: Single; // -1 = nur links, 0 = Mitte, 1 = nur rechts
  end;

  TStereoFloat = record
    L, R: Single;
  end;
  PStereoFloat = ^TStereoFloat;

  TAudioSink = class;

  /// Spielt die Musik einer Zeitleiste und stellt deren Uhr
  TAudioPlayer = class(TThread)
  private
    FClock: TShowClock;
    FLock: TCriticalSection;
    FParts: TArray<TAudioPart>;
    FWake: TEvent;
    FFade, FFadeStep: Single; // Ausblenden beim Beenden
    FLevel, FLevelNow: Single;
    FDone: Boolean;
    FError: string;
    { Zustand des Threads }
    FSink: TAudioSink;
    FPosition: Double; // nächste auszugebende Stelle, Millisekunden ohne Wiederholung
    FRate: Double;
    FWritten: Int64;
    procedure Fill;
    procedure Mix(Target: PStereoFloat; Count: Integer);
    function PartsReady(Position: Double): Boolean;
  protected
    procedure Execute; override;
    procedure TerminatedSet; override;
  public
    /// Mithören für Tests: bekommt jeden fertig gemischten Abschnitt
    OnMixed: TProc<PStereoFloat, Integer>;
    constructor Create(Clock: TShowClock; const DeviceId: string);
    destructor Destroy; override;
    procedure SetParts(const Parts: TArray<TAudioPart>);
    /// Nach Start, Pause oder Sprung sofort reagieren
    procedure Wake;
    procedure FadeOut(Ms: Integer);
    /// Gesamtlautstärke 0..1, folgt ohne Knacken
    property Level: Single read FLevel write FLevel;
    /// Ausgeblendet, kann freigegeben werden
    property Done: Boolean read FDone;
    property Error: string read FError;
  end;

  TAudioSink = class
  protected
    FEvent: THandle;
  public
    procedure Open; virtual; abstract;
    procedure Reset; virtual; abstract;
    procedure Start; virtual; abstract;
    procedure Stop; virtual; abstract;
    function Writable: Integer; virtual; abstract;
    function BeginWrite(Count: Integer): PStereoFloat; virtual; abstract;
    procedure EndWrite(Count: Integer); virtual; abstract;
    /// So viele Millisekunden waren zum Zeitpunkt AtMs zu hören
    function Heard(out Ms, AtMs: Double): Boolean; virtual; abstract;
    property Event: THandle read FEvent;
  end;

function IsAudioFile(const FileName: string): Boolean;
/// Sucht eine verschobene Musikdatei beim Projekt; liefert '' wenn sie fehlt
function ResolveAudioFile(const FileName, ProjectFolder: string): string;
/// Bestimmt Tempo und ersten Schlag
function DetectBeat(Data: TAudioData; out Bpm, OffsetMs: Double): Boolean;

implementation

uses
  PCD.Lang, System.Math, System.IOUtils, System.Diagnostics, Winapi.ActiveX, Winapi.PropSys;

{ --- Media Foundation --- }

type
  IMFAttributes = interface(IUnknown)
    ['{2cd2d921-c447-44a7-a13c-4adabfc247e3}']
    function GetItem(const Key: TGUID; Value: Pointer): HResult; stdcall;
    function GetItemType(const Key: TGUID; out AType: Integer): HResult; stdcall;
    function CompareItem(const Key: TGUID; Value: Pointer; out Same: BOOL): HResult; stdcall;
    function Compare(Other: Pointer; AType: Integer; out Same: BOOL): HResult; stdcall;
    function GetUINT32(const Key: TGUID; out Value: UINT32): HResult; stdcall;
    function GetUINT64(const Key: TGUID; out Value: UInt64): HResult; stdcall;
    function GetDouble(const Key: TGUID; out Value: Double): HResult; stdcall;
    function GetGUID(const Key: TGUID; out Value: TGUID): HResult; stdcall;
    function GetStringLength(const Key: TGUID; out Len: UINT32): HResult; stdcall;
    function GetString(const Key: TGUID; Value: PWideChar; Size: UINT32; Len: PUINT): HResult; stdcall;
    function GetAllocatedString(const Key: TGUID; out Value: PWideChar; out Len: UINT32): HResult; stdcall;
    function GetBlobSize(const Key: TGUID; out Size: UINT32): HResult; stdcall;
    function GetBlob(const Key: TGUID; Buf: Pointer; Size: UINT32; Len: PUINT): HResult; stdcall;
    function GetAllocatedBlob(const Key: TGUID; out Buf: Pointer; out Size: UINT32): HResult; stdcall;
    function GetUnknown(const Key, IID: TGUID; out Value): HResult; stdcall;
    function SetItem(const Key: TGUID; Value: Pointer): HResult; stdcall;
    function DeleteItem(const Key: TGUID): HResult; stdcall;
    function DeleteAllItems: HResult; stdcall;
    function SetUINT32(const Key: TGUID; Value: UINT32): HResult; stdcall;
    function SetUINT64(const Key: TGUID; Value: UInt64): HResult; stdcall;
    function SetDouble(const Key: TGUID; Value: Double): HResult; stdcall;
    function SetGUID(const Key, Value: TGUID): HResult; stdcall;
    function SetString(const Key: TGUID; Value: PWideChar): HResult; stdcall;
    function SetBlob(const Key: TGUID; Buf: Pointer; Size: UINT32): HResult; stdcall;
    function SetUnknown(const Key: TGUID; Value: IUnknown): HResult; stdcall;
    function LockStore: HResult; stdcall;
    function UnlockStore: HResult; stdcall;
    function GetCount(out Count: UINT32): HResult; stdcall;
    function GetItemByIndex(Index: UINT32; out Key: TGUID; Value: Pointer): HResult; stdcall;
    function CopyAllItems(Target: IMFAttributes): HResult; stdcall;
  end;

  IMFMediaType = interface(IMFAttributes)
    ['{44ae0fa8-ea31-4109-8d2e-4cae4997c555}']
    function GetMajorType(out Value: TGUID): HResult; stdcall;
    function IsCompressedFormat(out Value: BOOL): HResult; stdcall;
    function IsEqual(Other: IMFMediaType; out Flags: DWORD): HResult; stdcall;
    function GetRepresentation(Id: TGUID; out Value: Pointer): HResult; stdcall;
    function FreeRepresentation(Id: TGUID; Value: Pointer): HResult; stdcall;
  end;

  IMFMediaBuffer = interface(IUnknown)
    ['{045FA593-8799-42b8-BC8D-8968C6453507}']
    function Lock(out Buf: Pointer; MaxLen, Len: PDWORD): HResult; stdcall;
    function Unlock: HResult; stdcall;
    function GetCurrentLength(out Len: DWORD): HResult; stdcall;
    function SetCurrentLength(Len: DWORD): HResult; stdcall;
    function GetMaxLength(out Len: DWORD): HResult; stdcall;
  end;

  IMFSample = interface(IMFAttributes)
    ['{c40a00f2-b93a-4d80-ae8c-5a1c634f58e4}']
    function GetSampleFlags(out Flags: DWORD): HResult; stdcall;
    function SetSampleFlags(Flags: DWORD): HResult; stdcall;
    function GetSampleTime(out Time: Int64): HResult; stdcall;
    function SetSampleTime(Time: Int64): HResult; stdcall;
    function GetSampleDuration(out Duration: Int64): HResult; stdcall;
    function SetSampleDuration(Duration: Int64): HResult; stdcall;
    function GetBufferCount(out Count: DWORD): HResult; stdcall;
    function GetBufferByIndex(Index: DWORD; out Buf: IMFMediaBuffer): HResult; stdcall;
    function ConvertToContiguousBuffer(out Buf: IMFMediaBuffer): HResult; stdcall;
  end;

  IMFSourceReader = interface(IUnknown)
    ['{70ae66f2-c809-4e4f-8915-bdcb406b7993}']
    function GetStreamSelection(Stream: DWORD; out Selected: BOOL): HResult; stdcall;
    function SetStreamSelection(Stream: DWORD; Selected: BOOL): HResult; stdcall;
    function GetNativeMediaType(Stream, Index: DWORD; out T: IMFMediaType): HResult; stdcall;
    function GetCurrentMediaType(Stream: DWORD; out T: IMFMediaType): HResult; stdcall;
    function SetCurrentMediaType(Stream: DWORD; Reserved: Pointer; T: IMFMediaType): HResult; stdcall;
    function SetCurrentPosition(const TimeFormat: TGUID; const Position: TPropVariant): HResult; stdcall;
    function ReadSample(Stream, ControlFlags: DWORD; Actual: PDWORD; out Flags: DWORD; Timestamp: PInt64;
      out Sample: IMFSample): HResult; stdcall;
    function Flush(Stream: DWORD): HResult; stdcall;
    function GetServiceForStream(Stream: DWORD; const Service, IID: TGUID; out Value): HResult; stdcall;
    function GetPresentationAttribute(Stream: DWORD; const Key: TGUID; out Value: TPropVariant): HResult; stdcall;
  end;

const
  MF_VERSION = $00020070;
  MF_MT_MAJOR_TYPE: TGUID = '{48eba18e-f8c9-4687-bf11-0a74c9f96a8f}';
  MF_MT_SUBTYPE: TGUID = '{f7e34c9a-42e8-4714-b74b-cb29d72c35e5}';
  MFMediaType_Audio: TGUID = '{73647561-0000-0010-8000-00AA00389B71}';
  MFAudioFormat_PCM: TGUID = '{00000001-0000-0010-8000-00AA00389B71}';
  MF_MT_AUDIO_NUM_CHANNELS: TGUID = '{37e48bf5-645e-4c5b-89de-ada9e29b696a}';
  MF_MT_AUDIO_SAMPLES_PER_SECOND: TGUID = '{5faeeae7-0290-4c31-9e8a-c534f68d9dba}';
  MF_MT_AUDIO_BITS_PER_SAMPLE: TGUID = '{f2deb57f-40fa-4764-aa33-ed4f2d1ff669}';
  MF_MT_AUDIO_BLOCK_ALIGNMENT: TGUID = '{322de230-9eeb-43bd-ab7a-ff412251541d}';
  MF_MT_AUDIO_AVG_BYTES_PER_SECOND: TGUID = '{1aab75c8-cfef-451c-ab95-ac034b8e1731}';
  MF_PD_DURATION: TGUID = '{6c990d33-bb8e-477a-8598-0d5d96fcd88a}';
  AllStreams = DWORD($FFFFFFFE);
  AudioStream = DWORD($FFFFFFFD);
  MediaSource = DWORD($FFFFFFFF);
  FlagError = 1;
  FlagEnd = 2;

{$WARN SYMBOL_PLATFORM OFF}
function MFStartup(Version, Flags: DWORD): HResult; stdcall; external 'mfplat.dll' delayed;
function MFShutdown: HResult; stdcall; external 'mfplat.dll' delayed;
function MFCreateMediaType(out T: IMFMediaType): HResult; stdcall; external 'mfplat.dll' delayed;
function MFCreateSourceReaderFromURL(URL: PWideChar; Attributes: IMFAttributes;
  out Reader: IMFSourceReader): HResult; stdcall; external 'mfreadwrite.dll' delayed;

{$WARN SYMBOL_PLATFORM ON}

function IsAudioFile(const FileName: string): Boolean;
var
  E: string;
begin
  for E in AudioExtensions.Split([';']) do
    if SameText(ExtractFileExt(FileName), E) then
      Exit(True);
  Result := False;
end;

function ResolveAudioFile(const FileName, ProjectFolder: string): string;
var
  Parts: TArray<string>;
  I: Integer;
begin
  if (FileName = '') or FileExists(FileName) then
    Exit(FileName);
  Result := '';
  if ProjectFolder = '' then
    Exit;
  // Projekt und Musik sind gemeinsam umgezogen: Ende des Pfades beim Projekt suchen
  Parts := FileName.Split(['\', '/']);
  for I := 1 to High(Parts) do
  begin
    if Parts[I] = '..' then
      Continue;
    Result := TPath.Combine(ProjectFolder, string.Join('\', Copy(Parts, I, MaxInt)));
    if FileExists(Result) then
      Exit;
  end;
  Result := '';
end;

{ TAudioData }

constructor TAudioData.Create(const AFileName: string);
begin
  inherited Create;
  FFileName := AFileName;
  FFile := INVALID_HANDLE_VALUE;
  FPeakMin := MaxInt;
  FPeakMax := -MaxInt;
  FLoader := TLoader.Create(True);
  FLoader.FOwner := Self;
  FLoader.Start;
end;

destructor TAudioData.Destroy;
var
  I: Integer;
begin
  FLoader.Free; // bricht das Entpacken ab und wartet
  for I := 0 to High(FBlocks) do
    if FBlocks[I].Samples <> nil then
      UnmapViewOfFile(FBlocks[I].Samples);
  if FFile <> INVALID_HANDLE_VALUE then
    CloseHandle(FFile);
  inherited;
end;

function TAudioData.Data: TAudioData;
begin
  Result := Self;
end;

function TAudioData.Sample(Index: Int64): TStereo;
var
  P: PStereo;
begin
  if (Index < 0) or (Index >= FFrames) then
    Cardinal(Result) := 0
  else
  begin
    P := FBlocks[Index div BlockFrames].Samples;
    Inc(P, Index mod BlockFrames);
    Result := P^;
  end;
end;

function TAudioData.Peak(Index: Integer): TPeak;
begin
  if (Index < 0) or (Index >= FPeaks) then
    Result := Default(TPeak)
  else
    Result := FBlocks[Index div BlockPeaks].Peaks[Index mod BlockPeaks];
end;

function TAudioData.WaitReady(TimeoutMs: Cardinal): Boolean;
begin
  Result := (WaitForSingleObject(FLoader.Handle, TimeoutMs) = WAIT_OBJECT_0) and (FState = asReady);
end;

procedure TAudioData.WaitDuration;
var
  Start: Double;
begin
  Start := NowMs;
  while (FState = asLoading) and (FEstimateMs <= 0) and (NowMs - Start < 5000) do
    Sleep(2);
end;

function TAudioData.DurationMs: Double;
begin
  Result := FFrames * 1000 / SampleRate;
  if FState = asLoading then
    Result := Max(Result, FEstimateMs);
end;

procedure TAudioData.OpenStore;
var
  Name: string;
begin
  Name := TPath.Combine(TPath.GetTempPath, 'pcdimmer-' + NewId + '.pcm');
  FFile := CreateFile(PChar(Name), GENERIC_READ or GENERIC_WRITE, 0, nil, CREATE_NEW,
    FILE_ATTRIBUTE_TEMPORARY or FILE_FLAG_DELETE_ON_CLOSE, 0);
  if FFile = INVALID_HANDLE_VALUE then
    raise EPCDError.Create(Tr('Der Ordner für temporäre Dateien ist nicht beschreibbar.'));
end;

procedure TAudioData.FinishPeak;
var
  P: TPeak;
  Block: Integer;
begin
  if FPeakCount = 0 then
    Exit;
  P.Low := EnsureRange(FPeakMin div 256, -127, 127);
  P.High := EnsureRange(FPeakMax div 256, -127, 127);
  P.Loud := EnsureRange(Round(Sqrt(FPeakSum / FPeakCount) / 256), 0, 127);
  Block := FPeaks div BlockPeaks;
  if FBlocks[Block].Peaks = nil then
    SetLength(FBlocks[Block].Peaks, BlockPeaks);
  FBlocks[Block].Peaks[FPeaks mod BlockPeaks] := P;
  Inc(FPeaks);
  FPeakMin := MaxInt;
  FPeakMax := -MaxInt;
  FPeakCount := 0;
  FPeakSum := 0;
end;

procedure TAudioData.Append(Source: PStereo; Count: Integer);
var
  Block, Offset, N, I, V: Integer;
  Mapping: THandle;
  Size: Int64;
  Target: PStereo;
begin
  while Count > 0 do
  begin
    Block := FFrames div BlockFrames;
    Offset := FFrames mod BlockFrames;
    if Block > High(FBlocks) then
      raise EPCDError.Create(Tr('Die Datei ist länger als 24 Stunden.'));
    if FBlocks[Block].Samples = nil then
    begin
      Size := Int64(Block + 1) * BlockFrames * SizeOf(TStereo);
      Mapping := CreateFileMapping(FFile, nil, PAGE_READWRITE, Size shr 32, Size and $FFFFFFFF, nil);
      if Mapping = 0 then
        raise EPCDError.Create(Tr('Auf dem Laufwerk für temporäre Dateien ist zu wenig Platz.'));
      Size := Int64(Block) * BlockFrames * SizeOf(TStereo);
      FBlocks[Block].Samples := MapViewOfFile(Mapping, FILE_MAP_WRITE, Size shr 32, Size and $FFFFFFFF,
        BlockFrames * SizeOf(TStereo));
      CloseHandle(Mapping);
      if FBlocks[Block].Samples = nil then
        raise EPCDError.Create(Tr('Zu wenig Speicher für die Musikdatei.'));
    end;
    N := Min(Count, BlockFrames - Offset);
    Target := FBlocks[Block].Samples;
    Inc(Target, Offset);
    Move(Source^, Target^, N * SizeOf(TStereo));
    for I := 1 to N do
    begin
      V := (Source.L + Source.R) div 2;
      FPeakMin := Min(FPeakMin, V);
      FPeakMax := Max(FPeakMax, V);
      FPeakSum := FPeakSum + V * V;
      Inc(FPeakCount);
      if FPeakCount = PeakFrames then
        FinishPeak;
      Inc(Source);
    end;
    TInterlocked.Add(FFrames, N); // erst jetzt für andere Threads sichtbar
    Dec(Count, N);
  end;
end;

procedure TAudioData.Decode(const Cancelled: TFunc<Boolean>);
var
  Reader: IMFSourceReader;
  T: IMFMediaType;
  Sample: IMFSample;
  Buf: IMFMediaBuffer;
  Flags, Len: DWORD;
  P: Pointer;
  Duration: TPropVariant;

  function SetFormat(Full: Boolean): HResult;
  begin
    Check(MFCreateMediaType(T), Tr('Windows kann keine Musik entpacken'));
    T.SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
    T.SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
    T.SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
    T.SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, 2);
    T.SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, SampleRate);
    T.SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, 4);
    T.SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, SampleRate * 4);
    Result := Reader.SetCurrentMediaType(AudioStream, nil, T);
  end;

begin
  Check(MFCreateSourceReaderFromURL(PChar(FFileName), nil, Reader), Tr('Windows kennt dieses Musikformat nicht'));
  Reader.SetStreamSelection(AllStreams, False);
  Check(Reader.SetStreamSelection(AudioStream, True), Tr('Die Datei enthält keinen Ton'));
  Check(SetFormat(True), Tr('Windows kann diese Musikdatei nicht umwandeln'));
  FillChar(Duration, SizeOf(Duration), 0);
  if Succeeded(Reader.GetPresentationAttribute(MediaSource, MF_PD_DURATION, Duration)) then
    FEstimateMs := Duration.uhVal.QuadPart / 10000;
  OpenStore;
  while not Cancelled() do
  begin
    Sample := nil;
    Check(Reader.ReadSample(AudioStream, 0, nil, Flags, nil, Sample), Tr('Die Musikdatei ist beschädigt'));
    if Flags and FlagError <> 0 then
      raise EPCDError.Create(Tr('Die Musikdatei ist beschädigt.'));
    if Sample <> nil then
    begin
      Check(Sample.ConvertToContiguousBuffer(Buf), Tr('Zu wenig Speicher'));
      Check(Buf.Lock(P, nil, @Len), Tr('Zu wenig Speicher'));
      try
        Append(P, Len div SizeOf(TStereo));
      finally
        Buf.Unlock;
      end;
    end;
    if Flags and FlagEnd <> 0 then
      Break;
  end;
  FinishPeak;
  if FFrames = 0 then
    raise EPCDError.Create(Tr('Die Datei enthält keinen Ton.'));
end;

procedure TAudioData.TLoader.Execute;
begin
  NameThreadForDebugging('PCD Musik lesen');
  CoInitializeEx(nil, COINIT_MULTITHREADED);
  try
    try
      Check(MFStartup(MF_VERSION, 1), Tr('Windows Media Foundation fehlt'));
      try
        FOwner.Decode(
          function: Boolean
          begin
            Result := Terminated;
          end);
      finally
        MFShutdown;
      end;
      FOwner.FState := asReady;
    except
      on E: Exception do
      begin
        FOwner.FError := E.Message;
        // Was bis zu einem Fehler gelesen wurde, bleibt spielbar
        if FOwner.FFrames > SampleRate then
          FOwner.FState := asReady
        else
          FOwner.FState := asFailed;
      end;
    end;
  finally
    CoUninitialize;
  end;
end;

{ TAudioLibrary }

constructor TAudioLibrary.Create;
begin
  inherited;
  FFiles := TDictionary<string, IAudioData>.Create;
end;

destructor TAudioLibrary.Destroy;
begin
  FFiles.Free;
  inherited;
end;

function TAudioLibrary.Get(const FileName: string): IAudioData;
var
  Key: string;
begin
  if FileName = '' then
    Exit(nil);
  Key := FileName.ToLower;
  if FFiles.TryGetValue(Key, Result) then
    Exit;
  if not FileExists(FileName) then
    Exit(nil);
  Result := TAudioData.Create(FileName);
  FFiles.Add(Key, Result);
end;

procedure TAudioLibrary.Keep(const FileNames: TArray<string>);
var
  Key, Name: string;
  Found: Boolean;
begin
  for Key in FFiles.Keys.ToArray do
  begin
    Found := False;
    for Name in FileNames do
      Found := Found or (Name.ToLower = Key);
    if not Found then
      FFiles.Remove(Key);
  end;
end;

const
  BufferMs = 100;

type
  TWasapiSink = class(TAudioSink)
  private
    FDeviceId: string;
    FClient: IAudioClient;
    FRender: IAudioRenderClient;
    FClock: IAudioClock;
    FFrequency: UInt64;
    FSize: UINT32;
  public
    constructor Create(const DeviceId: string);
    destructor Destroy; override;
    procedure Open; override;
    procedure Reset; override;
    procedure Start; override;
    procedure Stop; override;
    function Writable: Integer; override;
    function BeginWrite(Count: Integer): PStereoFloat; override;
    procedure EndWrite(Count: Integer); override;
    function Heard(out Ms, AtMs: Double): Boolean; override;
  end;

  /// Verhält sich wie eine Soundkarte, ist aber still
  TSilentSink = class(TAudioSink)
  private
    FBuffer: TArray<TStereoFloat>;
    FWritten: Int64;
    FStarted: Double; // 0 = steht
    function Played: Int64;
  public
    destructor Destroy; override;
    procedure Open; override;
    procedure Reset; override;
    procedure Start; override;
    procedure Stop; override;
    function Writable: Integer; override;
    function BeginWrite(Count: Integer): PStereoFloat; override;
    procedure EndWrite(Count: Integer); override;
    function Heard(out Ms, AtMs: Double): Boolean; override;
  end;

constructor TWasapiSink.Create(const DeviceId: string);
begin
  inherited Create;
  FDeviceId := DeviceId;
  FEvent := CreateEvent(nil, False, False, nil);
end;

destructor TWasapiSink.Destroy;
begin
  if FClient <> nil then
    FClient.Stop;
  FClock := nil;
  FRender := nil;
  FClient := nil;
  CloseHandle(FEvent);
  inherited;
end;

procedure TWasapiSink.Open;
var
  D: IMMDevice;
  F: TWaveFormat;
  E: IMMDeviceEnumerator;
begin
  E := Enumerator;
  // Ist das gewählte Gerät nicht da, lieber über das normale spielen als gar nicht
  if (FDeviceId = '') or Failed(E.GetDevice(PChar(FDeviceId), D)) then
    Check(E.GetDefaultAudioEndpoint(0, 1, D), Tr('Es ist keine Soundkarte angeschlossen'));
  Check(D.Activate(IAudioClient, CLSCTX_ALL, nil, FClient), Tr('Die Soundkarte lässt sich nicht öffnen'));
  F.Tag := 3; // Fließkomma
  F.Channels := 2;
  F.SamplesPerSec := SampleRate;
  F.BitsPerSample := 32;
  F.BlockAlign := 8;
  F.AvgBytesPerSec := SampleRate * 8;
  F.Size := 0;
  Check(FClient.Initialize(0, StreamFlags, BufferMs * 10000, 0, F, nil), Tr('Die Soundkarte lässt sich nicht öffnen'));
  Check(FClient.SetEventHandle(FEvent), Tr('Die Soundkarte lässt sich nicht öffnen'));
  Check(FClient.GetBufferSize(FSize), Tr('Die Soundkarte lässt sich nicht öffnen'));
  Check(FClient.GetService(IAudioRenderClient, FRender), Tr('Die Soundkarte lässt sich nicht öffnen'));
  Check(FClient.GetService(IAudioClock, FClock), Tr('Die Soundkarte lässt sich nicht öffnen'));
  Check(FClock.GetFrequency(FFrequency), Tr('Die Soundkarte lässt sich nicht öffnen'));
end;

procedure TWasapiSink.Reset;
begin
  Check(FClient.Reset, Tr('Die Soundkarte antwortet nicht'));
end;

procedure TWasapiSink.Start;
begin
  Check(FClient.Start, Tr('Die Soundkarte antwortet nicht'));
end;

procedure TWasapiSink.Stop;
begin
  Check(FClient.Stop, Tr('Die Soundkarte antwortet nicht'));
end;

function TWasapiSink.Writable: Integer;
var
  Padding: UINT32;
begin
  Check(FClient.GetCurrentPadding(Padding), Tr('Die Soundkarte antwortet nicht'));
  Result := FSize - Padding;
end;

function TWasapiSink.BeginWrite(Count: Integer): PStereoFloat;
begin
  Check(FRender.GetBuffer(Count, Pointer(Result)), Tr('Die Soundkarte antwortet nicht'));
end;

procedure TWasapiSink.EndWrite(Count: Integer);
begin
  Check(FRender.ReleaseBuffer(Count, 0), Tr('Die Soundkarte antwortet nicht'));
end;

function TWasapiSink.Heard(out Ms, AtMs: Double): Boolean;
var
  Position, Counter: UInt64;
begin
  Result := (FClock.GetPosition(Position, Counter) = S_OK) and (Position > 0);
  if Result then
  begin
    Ms := Position * 1000 / FFrequency;
    AtMs := Counter / 10000;
  end;
end;

destructor TSilentSink.Destroy;
begin
  CloseHandle(FEvent);
  inherited;
end;

procedure TSilentSink.Open;
begin
  FEvent := CreateEvent(nil, False, False, nil);
  SetLength(FBuffer, SampleRate * BufferMs div 1000);
end;

procedure TSilentSink.Reset;
begin
  FWritten := 0;
end;

procedure TSilentSink.Start;
begin
  FStarted := NowMs;
end;

procedure TSilentSink.Stop;
begin
  FStarted := 0;
end;

function TSilentSink.Played: Int64;
begin
  Result := 0;
  if FStarted > 0 then
    Result := Min(FWritten, Trunc((NowMs - FStarted) * SampleRate / 1000));
end;

function TSilentSink.Writable: Integer;
begin
  Result := Length(FBuffer) - (FWritten - Played);
end;

function TSilentSink.BeginWrite(Count: Integer): PStereoFloat;
begin
  Result := @FBuffer[0];
end;

procedure TSilentSink.EndWrite(Count: Integer);
begin
  Inc(FWritten, Count);
end;

function TSilentSink.Heard(out Ms, AtMs: Double): Boolean;
begin
  AtMs := NowMs;
  Ms := Played * 1000 / SampleRate;
  Result := Ms > 0;
end;

{ TAudioPlayer }

constructor TAudioPlayer.Create(Clock: TShowClock; const DeviceId: string);
begin
  FClock := Clock;
  FLock := TCriticalSection.Create;
  FWake := TEvent.Create(nil, False, False, '');
  FFade := 1;
  FLevel := 1;
  FLevelNow := -1; // beim ersten Ton gleich richtig
  FRate := 1;
  if DeviceId = SilentDevice then
    FSink := TSilentSink.Create
  else
    FSink := TWasapiSink.Create(DeviceId);
  inherited Create(False);
end;

destructor TAudioPlayer.Destroy;
begin
  inherited; // beendet den Thread
  FSink.Free;
  FWake.Free;
  FLock.Free;
end;

procedure TAudioPlayer.TerminatedSet;
begin
  inherited;
  FWake.SetEvent;
end;

procedure TAudioPlayer.Wake;
begin
  FWake.SetEvent;
end;

procedure TAudioPlayer.SetParts(const Parts: TArray<TAudioPart>);
begin
  FLock.Enter;
  try
    FParts := Parts;
  finally
    FLock.Leave;
  end;
end;

procedure TAudioPlayer.FadeOut(Ms: Integer);
begin
  FLock.Enter;
  try
    FFadeStep := 1 / Max(1, Ms * SampleRate / 1000);
  finally
    FLock.Leave;
  end;
end;

function TAudioPlayer.PartsReady(Position: Double): Boolean;
var
  P: TAudioPart;
  Need: Double;
begin
  Result := True;
  FLock.Enter;
  try
    for P in FParts do
      if (P.Data <> nil) and (P.Data.Data.State = asLoading) and (Position < P.StartMs + P.LengthMs) then
      begin
        // Eine Sekunde Vorsprung genügt, entpackt wird viel schneller als gespielt
        Need := Max(0, Position - P.StartMs) + P.OffsetMs + 1000;
        Result := Result and (P.Data.Data.Frames >= Need * SampleRate / 1000);
      end;
  finally
    FLock.Leave;
  end;
end;

procedure TAudioPlayer.Mix(Target: PStereoFloat; Count: Integer);
const
  FrameMs = 1000 / SampleRate;
var
  P: TAudioPart;
  T: PStereoFloat;
  I, N, Done: Integer;
  Position, Step, At, Inside, Fraction, Source, LoopFrom, LoopTo: Double;
  Index: Int64;
  Gain, Left, Right: Single;
  A, B: TStereo;
  Loops: Boolean;
begin
  FillChar(Target^, Count * SizeOf(TStereoFloat), 0);
  Step := FrameMs * FRate;
  Loops := FClock.Loops(LoopFrom, LoopTo);
  Done := 0;
  while Done < Count do
  begin
    // Abschnitt bis zum nächsten Rücksprung
    Position := FPosition;
    N := Count - Done;
    if Loops then
    begin
      // Rundungsreste der Summe dürfen den Rücksprung nicht um einen Abtastwert verschieben
      if Position >= LoopTo - Step * 1E-3 then
        Position := Max(LoopFrom, Position -
          Floor((Position - LoopFrom + Step * 1E-3) / (LoopTo - LoopFrom)) * (LoopTo - LoopFrom));
      N := Min(N, Max(1, Ceil((LoopTo - Position) / Step - 1E-6)));
    end;
    for P in FParts do
    begin
      if (P.Data = nil) or (P.Volume <= 0) or (Position + N * Step <= P.StartMs) or
        (Position >= P.StartMs + P.LengthMs) then
        Continue;
      T := Target;
      At := Position;
      Left := Min(1, 1 - P.Pan);
      Right := Min(1, 1 + P.Pan);
      for I := 1 to N do
      begin
        Inside := At - P.StartMs;
        if (Inside >= 0) and (Inside < P.LengthMs) then
        begin
          Gain := P.Volume;
          if Inside < P.FadeInMs then
            Gain := Gain * Sin(Inside / P.FadeInMs * Pi / 2);
          if P.LengthMs - Inside < P.FadeOutMs then
            Gain := Gain * Sin((P.LengthMs - Inside) / P.FadeOutMs * Pi / 2);
          Source := (Inside + P.OffsetMs) * (SampleRate / 1000);
          Index := Floor(Source + 1E-5);
          Fraction := Max(0, Source - Index);
          A := P.Data.Data.Sample(Index);
          if Fraction < 1E-3 then
          begin
            T.L := T.L + A.L * Gain * Left;
            T.R := T.R + A.R * Gain * Right;
          end
          else
          begin
            B := P.Data.Data.Sample(Index + 1);
            T.L := T.L + (A.L + (B.L - A.L) * Fraction) * Gain * Left;
            T.R := T.R + (A.R + (B.R - A.R) * Fraction) * Gain * Right;
          end;
        end;
        At := At + Step;
        Inc(T);
      end;
    end;
    Inc(Target, N);
    Inc(Done, N);
    FPosition := FPosition + N * Step;
  end;
end;

procedure TAudioPlayer.Fill;
const
  LevelStep = 1 / (SampleRate * 0.02);
var
  N, I: Integer;
  First, P: PStereoFloat;
begin
  N := FSink.Writable;
  if N <= 0 then
    Exit;
  First := FSink.BeginWrite(N);
  FLock.Enter;
  try
    Mix(First, N);
    P := First;
    if FLevelNow < 0 then
      FLevelNow := FLevel;
    for I := 1 to N do
    begin
      if FFadeStep > 0 then
        FFade := Max(0, FFade - FFadeStep);
      if FLevelNow <> FLevel then // in höchstens 20 ms zum neuen Wert
        FLevelNow := FLevelNow + EnsureRange(FLevel - FLevelNow, -LevelStep, LevelStep);
      P.L := EnsureRange(P.L * FFade * FLevelNow / 32768, -1, 1);
      P.R := EnsureRange(P.R * FFade * FLevelNow / 32768, -1, 1);
      Inc(P);
    end;
  finally
    FLock.Leave;
  end;
  if Assigned(OnMixed) then
    OnMixed(First, N);
  FSink.EndWrite(N);
  Inc(FWritten, N);
end;

procedure TAudioPlayer.Execute;
var
  Handles: array [0 .. 1] of THandle;
  S: TClockState;
  Opened, Started: Boolean;
  Generation: Integer;
  Base, Ms, AtMs, RetryAt, Drift, Buffered: Double;
begin
  NameThreadForDebugging('PCD Musik');
  Priority := tpHighest;
  CoInitializeEx(nil, COINIT_MULTITHREADED);
  try
    Opened := False;
    Started := False;
    Generation := -1;
    Base := 0;
    RetryAt := 0;
    while not Terminated do
      try
        Handles[0] := FWake.Handle;
        Handles[1] := FSink.Event;
        if Started then
          WaitForMultipleObjects(2, @Handles, False, 10)
        else
          WaitForSingleObject(Handles[0], 10);
        if Terminated then
          Break;
        S := FClock.State(NowMs);
        if (FFadeStep > 0) and ((FFade <= 0) or not Started) then
        begin
          FDone := True;
          if Started then
            FSink.Stop;
          Started := False;
          Continue;
        end;
        if Started and (not S.Running or (S.Generation <> Generation)) then
        begin
          FSink.Stop;
          Started := False;
        end;
        if not S.Running or (NowMs < RetryAt) then
          Continue;
        if not Opened then
        begin
          FSink.Open;
          Opened := True;
          FError := '';
        end;
        if not Started then
        begin
          if not PartsReady(S.Position) then
            Continue;
          FSink.Reset;
          FWritten := 0;
          FRate := 1;
          Generation := S.Generation;
          // Auf ganze Abtastwerte runden, dann ist keine Zwischenrechnung nötig
          Base := Round(S.Position * SampleRate / 1000) * 1000 / SampleRate;
          FPosition := Base;
          Fill;
          FSink.Start;
          Started := True;
          Continue;
        end;
        Fill;
        if not FSink.Heard(Ms, AtMs) then
          Continue;
        if not S.Following then
        begin
          FClock.AudioAt(Generation, Base + Ms, AtMs);
          Continue;
        end;
        // Timecode gibt den Takt vor: unhörbar schneller oder langsamer spielen
        Buffered := FWritten * 1000 / SampleRate - Ms - (NowMs - AtMs);
        Drift := S.Position - (FPosition - Buffered * FRate);
        if Abs(Drift) > 150 then
        begin
          FSink.Stop;
          Started := False;
        end
        else
          FRate := 1 + EnsureRange(Drift / 4000, -0.005, 0.005);
      except
        on E: Exception do
        begin
          // Soundkarte abgezogen: Die Show läuft ohne Ton weiter, jede Sekunde neuer Versuch
          FError := E.Message;
          FClock.AudioMissing(S.Generation, NowMs);
          Started := False;
          Opened := False;
          RetryAt := NowMs + 1000;
          if FSink is TWasapiSink then
          begin
            TWasapiSink(FSink).FClock := nil;
            TWasapiSink(FSink).FRender := nil;
            TWasapiSink(FSink).FClient := nil;
          end;
        end;
      end;
    if FSink is TWasapiSink then
    begin
      if Started then
        TWasapiSink(FSink).FClient.Stop;
      TWasapiSink(FSink).FClock := nil;
      TWasapiSink(FSink).FRender := nil;
      TWasapiSink(FSink).FClient := nil;
    end;
  finally
    CoUninitialize;
  end;
end;

{ --- Takterkennung --- }

function DetectBeat(Data: TAudioData; out Bpm, OffsetMs: Double): Boolean;
const
  Hop = 480; // 10 ms
  HopMs = 10;
var
  Onset: TArray<Double>;
  N, I, K, Lag, Best: Integer;
  Low, LowSum, FullSum, OldLow, OldFull, V, Mean, Score, BestScore, B, Period: Double;
  Index: Int64;
  S: TStereo;
  Auto: TArray<Double>;

  /// Stärke und Lage des Pulses in den Einsätzen bei diesem Tempo
  function Pulse(Tempo: Double; out PhaseMs: Double): Double;
  var
    I: Integer;
    Angle, Re, Im, Si, Co: Double;
  begin
    Re := 0;
    Im := 0;
    for I := 0 to High(Onset) do
      if Onset[I] > 0 then
      begin
        Angle := 2 * Pi * Tempo / 60000 * (I * HopMs);
        SinCos(Angle, Si, Co);
        Re := Re + Onset[I] * Co;
        Im := Im + Onset[I] * Si;
      end;
    Result := Hypot(Re, Im);
    PhaseMs := ArcTan2(Im, Re) / (2 * Pi) * 60000 / Tempo;
  end;

  /// Bewertet ein Tempo samt den halben Schlägen dazwischen. Wer das halbe Tempo
  /// wählt, hätte sonst abwechselnd Schläge auf und neben dem Takt, die sich aufheben.
  function Fit(Tempo: Double; out PhaseMs: Double): Double;
  var
    Half, HalfPhase: Double;
  begin
    Result := Pulse(Tempo, PhaseMs);
    Half := Pulse(Tempo * 2, HalfPhase);
    if Result < 0.3 * Half then
      PhaseMs := HalfPhase;
    Result := Result + Half;
  end;

begin
  Result := False;
  Bpm := 0;
  OffsetMs := 0;
  N := Min(Data.Frames div Hop, 5 * 60 * 100); // fünf Minuten reichen
  if N < 400 then
    Exit;
  SetLength(Onset, N);
  Low := 0;
  OldLow := 0;
  OldFull := 0;
  Index := 0;
  for I := 0 to N - 1 do
  begin
    LowSum := 0;
    FullSum := 0;
    for K := 1 to Hop do
    begin
      S := Data.Sample(Index);
      Inc(Index);
      V := (S.L + S.R) / 65536;
      Low := Low + (V - Low) * 0.02; // Bässe bis etwa 150 Hz
      LowSum := LowSum + Low * Low;
      FullSum := FullSum + V * V;
    end;
    LowSum := Ln(1E-5 + LowSum / Hop);
    FullSum := Ln(1E-5 + FullSum / Hop);
    if I > 0 then
      Onset[I] := 2 * Max(0, LowSum - OldLow) + Max(0, FullSum - OldFull);
    OldLow := LowSum;
    OldFull := FullSum;
  end;
  Mean := 0;
  for V in Onset do
    Mean := Mean + V / N;
  if Mean < 1E-4 then
    Exit;
  for I := 0 to N - 1 do
    Onset[I] := Max(0, Onset[I] - Mean);

  // Grob: Wiederholt sich das Muster nach dieser Zeit (auch nach dem Zwei- und Vierfachen)?
  SetLength(Auto, 4 * 105 + 1);
  for Lag := 1 to High(Auto) do
  begin
    V := 0;
    for I := Lag to N - 1 do
      V := V + Onset[I] * Onset[I - Lag];
    Auto[Lag] := V / (N - Lag);
  end;
  Best := 0;
  BestScore := 0;
  for Lag := 30 to 100 do // 200 bis 60 BPM
  begin
    Score := 0;
    for K := 1 to 4 do
    begin
      V := 0;
      for I := Max(1, Lag * K - K div 2 - 1) to Lag * K + K div 2 + 1 do
        V := Max(V, Auto[Min(I, High(Auto))] * (1 - 0.1 * Abs(I - Lag * K)));
      Score := Score + V;
    end;
    // Gleich gute Vielfache: das üblichste Tempo nehmen
    Score := Score * Exp(-0.5 * Sqr(Ln(6000 / Lag / 122) / Ln(2) / 0.7));
    if Score > BestScore then
    begin
      BestScore := Score;
      Best := Lag;
    end;
  end;
  if Best = 0 then
    Exit;

  // Fein: Tempo, bei dem alle Einsätze am besten zusammenpassen
  BestScore := 0;
  for I := -300 to 300 do
  begin
    B := 6000 / Best * (1 + I * 0.0002);
    Score := Fit(B, V);
    if Score > BestScore then
    begin
      BestScore := Score;
      Bpm := B;
      OffsetMs := V;
    end;
  end;
  if BestScore <= 0 then
    Exit;
  if Abs(Bpm - Round(Bpm)) < 0.06 then
  begin
    Bpm := Round(Bpm);
    Fit(Bpm, OffsetMs);
  end
  else
    Bpm := RoundTo(Bpm, -2);
  Period := 60000 / Bpm;
  while OffsetMs < -HopMs do
    OffsetMs := OffsetMs + Period;
  OffsetMs := Max(0, OffsetMs);
  Result := True;
end;

end.
