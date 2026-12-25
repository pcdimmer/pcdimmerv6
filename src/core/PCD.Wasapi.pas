unit PCD.Wasapi;

{ Die Schnittstellen von Windows für Soundkarten und die Liste der Geräte }

interface

uses
  Winapi.Windows, Winapi.ActiveX, Winapi.PropSys, System.SysUtils, PCD.Types;

type
  IMMDevice = interface(IUnknown)
    ['{D666063F-1587-4E43-81F1-B948E807363F}']
    function Activate(const IID: TGUID; ClsCtx: DWORD; Params: Pointer; out Value): HResult; stdcall;
    function OpenPropertyStore(Access: DWORD; out Store: IPropertyStore): HResult; stdcall;
    function GetId(out Id: PWideChar): HResult; stdcall;
    function GetState(out State: DWORD): HResult; stdcall;
  end;

  IMMDeviceCollection = interface(IUnknown)
    ['{0BD7A1BE-7A1A-44DB-8397-CC5392387B5E}']
    function GetCount(out Count: UINT): HResult; stdcall;
    function Item(Index: UINT; out Device: IMMDevice): HResult; stdcall;
  end;

  IMMDeviceEnumerator = interface(IUnknown)
    ['{A95664D2-9614-4F35-A746-DE8DB63617E6}']
    function EnumAudioEndpoints(Flow: Integer; StateMask: DWORD; out Devices: IMMDeviceCollection): HResult; stdcall;
    function GetDefaultAudioEndpoint(Flow, Role: Integer; out Device: IMMDevice): HResult; stdcall;
    function GetDevice(Id: PWideChar; out Device: IMMDevice): HResult; stdcall;
  end;

  TWaveFormat = packed record
    Tag, Channels: Word;
    SamplesPerSec, AvgBytesPerSec: DWORD;
    BlockAlign, BitsPerSample, Size: Word;
  end;

  IAudioClient = interface(IUnknown)
    ['{1CB9AD4C-DBFA-4c32-B178-C2F568A703B2}']
    function Initialize(ShareMode: Integer; Flags: DWORD; Duration, Periodicity: Int64;
      const Format: TWaveFormat; Session: PGUID): HResult; stdcall;
    function GetBufferSize(out Frames: UINT32): HResult; stdcall;
    function GetStreamLatency(out Latency: Int64): HResult; stdcall;
    function GetCurrentPadding(out Frames: UINT32): HResult; stdcall;
    function IsFormatSupported(ShareMode: Integer; const Format: TWaveFormat; out Closest: Pointer): HResult; stdcall;
    function GetMixFormat(out Format: Pointer): HResult; stdcall;
    function GetDevicePeriod(Default, Minimum: PInt64): HResult; stdcall;
    function Start: HResult; stdcall;
    function Stop: HResult; stdcall;
    function Reset: HResult; stdcall;
    function SetEventHandle(Event: THandle): HResult; stdcall;
    function GetService(const IID: TGUID; out Value): HResult; stdcall;
  end;

  IAudioRenderClient = interface(IUnknown)
    ['{F294ACFC-3146-4483-A7BF-ADDCA7C260E2}']
    function GetBuffer(Frames: UINT32; out Buf: Pointer): HResult; stdcall;
    function ReleaseBuffer(Frames: UINT32; Flags: DWORD): HResult; stdcall;
  end;

  IAudioCaptureClient = interface(IUnknown)
    ['{C8ADBD64-E71E-48a0-A4DE-185C395CD317}']
    function GetBuffer(out Buf: Pointer; out Frames: UINT32; out Flags: DWORD; Position, Counter: PUInt64): HResult; stdcall;
    function ReleaseBuffer(Frames: UINT32): HResult; stdcall;
    function GetNextPacketSize(out Frames: UINT32): HResult; stdcall;
  end;

  IAudioClock = interface(IUnknown)
    ['{CD63314F-3FBA-4a1b-812C-EF96358728E7}']
    function GetFrequency(out Frequency: UInt64): HResult; stdcall;
    function GetPosition(out Position, Counter: UInt64): HResult; stdcall;
    function GetCharacteristics(out Value: DWORD): HResult; stdcall;
  end;

const
  CLSID_MMDeviceEnumerator: TGUID = '{BCDE0395-E52F-467C-8E3D-C4579291692E}';
  /// Als Gerät: läuft ohne Ton (Tests, Rechner ohne Soundkarte)
  SilentDevice = 'silent';
  FriendlyName: TPropertyKey = (fmtid: '{a45c254e-df1c-4efd-8020-67d146a850e0}'; pid: 14);
  StreamFlags = $00040000 or $80000000 or $08000000; // Ereignis, Umwandlung, gute Qualität

type
  TAudioDevice = record
    Id, Name: string;
  end;

/// Angeschlossene Geräte zur Wiedergabe, mit Capture die zur Aufnahme
function AudioDevices(Capture: Boolean = False): TArray<TAudioDevice>;
function Enumerator: IMMDeviceEnumerator;
/// Löst bei einem Fehlercode von Windows eine Meldung aus
procedure Check(Code: HResult; const What: string);
/// Uhr mit hoher Auflösung, dieselbe wie bei Zeitangaben der Soundkarte
function NowMs: Double;

implementation

uses
  PCD.Lang, System.Diagnostics;

procedure Check(Code: HResult; const What: string);
begin
  if Failed(Code) then
    raise EPCDError.CreateFmt(Tr('%s (Fehler %.8x)'), [What, Cardinal(Code)]);
end;

function NowMs: Double;
begin
  Result := TStopwatch.GetTimeStamp * (1000 / TStopwatch.Frequency);
end;

function Enumerator: IMMDeviceEnumerator;
begin
  Check(CoCreateInstance(CLSID_MMDeviceEnumerator, nil, CLSCTX_ALL, IMMDeviceEnumerator, Result),
    Tr('Windows findet keine Soundkarte'));
end;

function AudioDevices(Capture: Boolean): TArray<TAudioDevice>;
var
  L: IMMDeviceCollection;
  D: IMMDevice;
  Store: IPropertyStore;
  N, I: UINT;
  P: PWideChar;
  V: TPropVariant;
  A: TAudioDevice;
begin
  Result := nil;
  CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  try
    Check(Enumerator.EnumAudioEndpoints(Ord(Capture), 1, L), '');
    Check(L.GetCount(N), '');
    I := 0;
    while I < N do
    begin
      if Succeeded(L.Item(I, D)) and Succeeded(D.GetId(P)) then
      begin
        A.Id := P;
        CoTaskMemFree(P);
        A.Name := Tr('Soundkarte ') + (I + 1).ToString;
        FillChar(V, SizeOf(V), 0);
        if Succeeded(D.OpenPropertyStore(0, Store)) and Succeeded(Store.GetValue(FriendlyName, V)) then
        begin
          if V.vt = VT_LPWSTR then
            A.Name := V.pwszVal;
          PropVariantClear(V);
        end;
        Result := Result + [A];
      end;
      Inc(I);
    end;
  except
    on EPCDError do; // ohne Soundkarte bleibt die Liste leer
  end;
  L := nil;
  D := nil;
  Store := nil;
  CoUninitialize;
end;

end.
