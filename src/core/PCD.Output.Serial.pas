unit PCD.Output.Serial;

{ DMX-Interfaces am seriellen Anschluss (COM). Fast alle USB-Interfaces dieser Art
  enthalten einen FTDI-Baustein und melden sich mit dem üblichen Windows-Treiber als
  COM-Anschluss; eine eigene DLL ist nicht nötig.

  Treiber: enttecpro, eurolitepro, eurolitepro2, enttecopen, dmx4all, minidmx
  Einstellung: port = "COM3"; leer = das einzige angeschlossene USB-Interface }

interface

uses
  System.SysUtils, PCD.Types, PCD.Project, PCD.Output;

type
  ISerialPort = interface
    ['{0B1D7D1E-6C53-4B0C-9B7B-0B5E4F0A5C11}']
    /// Kehrt zurück, wenn Windows alle Bytes angenommen hat
    procedure Write(const Data: TBytes);
    /// Liest höchstens Count Bytes und wartet nicht länger als TimeoutMs
    function Read(Count, TimeoutMs: Integer): TBytes;
    /// Verwirft empfangene Bytes
    procedure ClearInput;
    /// Hält die Leitung kurz auf Low (Beginn eines DMX-Pakets)
    procedure SendBreak;
  end;

  TSerialSetup = record
    Baud: Integer;
    TwoStopBits: Boolean;
    Rts: Boolean;
  end;

  TSerialPortInfo = record
    Port: string;  // "COM3"
    Title: string; // Name laut Gerätemanager
    Usb: Boolean;
  end;

  TOpenSerialPort = reference to function(const Port: string; const Setup: TSerialSetup): ISerialPort;

  TSerialDriver = class(TOutputDriver)
  private
    FPortName: string;
  protected
    FPort: ISerialPort;
    function Setup: TSerialSetup; virtual;
    procedure Open; override;
    procedure Close; override;
  public
    constructor Create(Config: TOutputConfig);
  end;

  /// Paketformat des Enttec Pro, das auch Eurolite verwendet
  TProDriver = class(TSerialDriver)
  private
    FBaud: Integer;
  protected
    function Setup: TSerialSetup; override;
    procedure Send(Port: Integer; const Data: TDmxUniverse); override;
  public
    constructor Create(Config: TOutputConfig; Baud: Integer);
  end;

  /// Einfache Adapter ohne eigenen Prozessor: Der PC erzeugt das DMX-Signal selbst
  TOpenDmxDriver = class(TSerialDriver)
  private
    FLastStart: UInt64;
  protected
    function Setup: TSerialSetup; override;
    procedure Send(Port: Integer; const Data: TDmxUniverse); override;
    function RefreshIntervalMs: Integer; override;
  end;

  TDmx4AllDriver = class(TSerialDriver)
  private
    FLast: TDmxUniverse;
    FHasLast: Boolean;
  protected
    function Setup: TSerialSetup; override;
    procedure Open; override;
    procedure Send(Port: Integer; const Data: TDmxUniverse); override;
    function RefreshIntervalMs: Integer; override;
  end;

  TMiniDmxDriver = class(TSerialDriver)
  protected
    procedure Send(Port: Integer; const Data: TDmxUniverse); override;
  end;

function BuildProPacket(const Data: TDmxUniverse): TBytes;
/// Nur die Unterschiede zu Last; ohne Last alle 512 Kanäle
function BuildDmx4AllPacket(const Data, Last: TDmxUniverse; HasLast: Boolean): TBytes;
function BuildMiniDmxPacket(const Data: TDmxUniverse): TBytes;

/// Alle vorhandenen COM-Anschlüsse
function ListSerialPorts: TArray<TSerialPortInfo>;
/// "Automatisch": der Name des einzigen USB-Anschlusses, sonst eine Exception
function PickSerialPort(const Ports: TArray<TSerialPortInfo>): string;

var
  /// Für Tests austauschbar
  OpenSerialPort: TOpenSerialPort;

implementation

uses
  PCD.Lang, Winapi.Windows, System.Classes, System.Math, System.Win.Registry, System.Generics.Collections,
  System.Generics.Defaults;

const
  WriteTimeoutMs = 1000;
  DcbBinary = $0001;
  DcbDtrEnable = $0010;
  DcbRtsEnable = $1000;
  // 513 Bytes mit je 44 µs sind 22,6 ms unterwegs, auch wenn Windows sie schon abgenommen hat
  DmxFrameMs = 25;

type
  TWindowsSerialPort = class(TInterfacedObject, ISerialPort)
  private
    FName: string;
    FHandle: THandle;
    procedure Fail(const What: string);
    procedure SetReadTimeout(Ms: Integer);
  public
    constructor Create(const Port: string; const Setup: TSerialSetup);
    destructor Destroy; override;
    procedure Write(const Data: TBytes);
    function Read(Count, TimeoutMs: Integer): TBytes;
    procedure ClearInput;
    procedure SendBreak;
  end;

{ TWindowsSerialPort }

constructor TWindowsSerialPort.Create(const Port: string; const Setup: TSerialSetup);
var
  D: TDCB;
begin
  inherited Create;
  FName := Port;
  FHandle := CreateFile(PChar('\\.\' + Port), GENERIC_READ or GENERIC_WRITE, 0, nil, OPEN_EXISTING, 0, 0);
  if FHandle = INVALID_HANDLE_VALUE then
    case GetLastError of
      ERROR_FILE_NOT_FOUND:
        raise EPCDError.CreateFmt(Tr('%s ist nicht vorhanden. Ist das Interface angeschlossen?'), [Port]);
      ERROR_ACCESS_DENIED:
        raise EPCDError.CreateFmt(Tr('%s wird schon von einem anderen Programm benutzt'), [Port]);
    else
      Fail(Tr('lässt sich nicht öffnen'));
    end;
  FillChar(D, SizeOf(D), 0);
  D.DCBlength := SizeOf(D);
  D.BaudRate := Setup.Baud;
  D.ByteSize := 8;
  D.Parity := NOPARITY;
  D.StopBits := ONESTOPBIT;
  if Setup.TwoStopBits then
    D.StopBits := TWOSTOPBITS;
  D.Flags := DcbBinary or DcbDtrEnable;
  if Setup.Rts then
    D.Flags := D.Flags or DcbRtsEnable;
  if not SetCommState(FHandle, D) then
    Fail(Tr('unterstützt die nötige Geschwindigkeit nicht'));
  SetReadTimeout(1);
  PurgeComm(FHandle, PURGE_TXABORT or PURGE_TXCLEAR or PURGE_RXABORT or PURGE_RXCLEAR);
end;

destructor TWindowsSerialPort.Destroy;
begin
  if (FHandle <> 0) and (FHandle <> INVALID_HANDLE_VALUE) then
    CloseHandle(FHandle);
  inherited;
end;

procedure TWindowsSerialPort.Fail(const What: string);
var
  Code: Cardinal;
begin
  Code := GetLastError;
  raise EPCDError.CreateFmt('%s %s (%s)', [FName, What, SysErrorMessage(Code)]);
end;

procedure TWindowsSerialPort.SetReadTimeout(Ms: Integer);
var
  T: TCommTimeouts;
begin
  FillChar(T, SizeOf(T), 0);
  T.ReadTotalTimeoutConstant := Max(1, Ms);
  T.WriteTotalTimeoutConstant := WriteTimeoutMs;
  if not SetCommTimeouts(FHandle, T) then
    Fail(Tr('ist kein serieller Anschluss'));
end;

procedure TWindowsSerialPort.Write(const Data: TBytes);
var
  N: Cardinal;
begin
  if Data = nil then
    Exit;
  N := 0;
  if not WriteFile(FHandle, Data[0], Length(Data), N, nil) then
    Fail(Tr('ist nicht mehr erreichbar'));
  if N <> Cardinal(Length(Data)) then
    raise EPCDError.CreateFmt(Tr('Das Interface an %s nimmt keine Daten an'), [FName]);
end;

function TWindowsSerialPort.Read(Count, TimeoutMs: Integer): TBytes;
var
  N: Cardinal;
begin
  SetLength(Result, Count);
  SetReadTimeout(TimeoutMs);
  N := 0;
  if not ReadFile(FHandle, Result[0], Count, N, nil) then
    Fail(Tr('ist nicht mehr erreichbar'));
  SetLength(Result, N);
end;

procedure TWindowsSerialPort.ClearInput;
begin
  PurgeComm(FHandle, PURGE_RXCLEAR);
end;

procedure TWindowsSerialPort.SendBreak;
begin
  if not SetCommBreak(FHandle) then
    Fail(Tr('ist nicht mehr erreichbar'));
  Sleep(1);
  ClearCommBreak(FHandle);
end;

{ Anschlüsse suchen }

procedure ReadTitles(const Bus: string; Titles: TDictionary<string, string>);
const
  Root = '\SYSTEM\CurrentControlSet\Enum\';
var
  R: TRegistry;
  Devices, Instances: TStringList;
  D, I, Port: string;
begin
  R := TRegistry.Create(KEY_READ);
  Devices := TStringList.Create;
  Instances := TStringList.Create;
  try
    R.RootKey := HKEY_LOCAL_MACHINE;
    if not R.OpenKeyReadOnly(Root + Bus) then
      Exit;
    R.GetKeyNames(Devices);
    R.CloseKey;
    for D in Devices do
    begin
      if not R.OpenKeyReadOnly(Root + Bus + '\' + D) then
        Continue;
      R.GetKeyNames(Instances);
      R.CloseKey;
      for I in Instances do
      begin
        Port := '';
        if R.OpenKeyReadOnly(Root + Bus + '\' + D + '\' + I + '\Device Parameters') then
        begin
          if R.ValueExists('PortName') then
            Port := R.ReadString('PortName');
          R.CloseKey;
        end;
        if (Port <> '') and R.OpenKeyReadOnly(Root + Bus + '\' + D + '\' + I) then
        begin
          if R.ValueExists('FriendlyName') then
            Titles.AddOrSetValue(Port.ToUpper,
              R.ReadString('FriendlyName').Replace('(' + Port + ')', '').Trim);
          R.CloseKey;
        end;
      end;
    end;
  finally
    Instances.Free;
    Devices.Free;
    R.Free;
  end;
end;

function ListSerialPorts: TArray<TSerialPortInfo>;
var
  R: TRegistry;
  Names: TStringList;
  Titles: TDictionary<string, string>;
  N: string;
  P: TSerialPortInfo;
begin
  Result := nil;
  R := TRegistry.Create(KEY_READ);
  Names := TStringList.Create;
  Titles := TDictionary<string, string>.Create;
  try
    R.RootKey := HKEY_LOCAL_MACHINE;
    // Hier stehen nur Anschlüsse, die es gerade gibt
    if not R.OpenKeyReadOnly('\HARDWARE\DEVICEMAP\SERIALCOMM') then
      Exit;
    R.GetValueNames(Names);
    ReadTitles('FTDIBUS', Titles);
    ReadTitles('USB', Titles);
    for N in Names do
    begin
      P.Port := R.ReadString(N).ToUpper;
      P.Usb := Titles.ContainsKey(P.Port) or N.ToUpper.Contains('VCP') or N.ToUpper.Contains('USBSER');
      if not Titles.TryGetValue(P.Port, P.Title) then
        P.Title := '';
      Result := Result + [P];
    end;
    TArray.Sort<TSerialPortInfo>(Result, TComparer<TSerialPortInfo>.Construct(
      function(const A, B: TSerialPortInfo): Integer
      begin
        Result := Length(A.Port) - Length(B.Port); // COM9 vor COM10
        if Result = 0 then
          Result := CompareText(A.Port, B.Port);
      end));
  finally
    Titles.Free;
    Names.Free;
    R.Free;
  end;
end;

function PickSerialPort(const Ports: TArray<TSerialPortInfo>): string;
var
  P: TSerialPortInfo;
  Found: string;
begin
  Result := '';
  Found := '';
  for P in Ports do
    if P.Usb then
    begin
      Result := P.Port;
      if Found <> '' then
        Found := Found + ', ';
      Found := Found + P.Port;
    end;
  if Result = '' then
    raise EPCDError.Create(Tr('Kein USB-Interface gefunden. Ist es angeschlossen und sein Treiber installiert?'));
  if Found <> Result then
    raise EPCDError.CreateFmt(Tr('Es gibt mehrere Anschlüsse (%s). Bitte wähle den richtigen aus.'), [Found]);
end;

{ Pakete }

function BuildProPacket(const Data: TDmxUniverse): TBytes;
begin
  SetLength(Result, 5 + UniverseSize + 1);
  Result[0] := $7E;
  Result[1] := 6; // DMX ausgeben
  Result[2] := Lo(UniverseSize + 1);
  Result[3] := Hi(UniverseSize + 1);
  Result[4] := 0; // DMX-Startcode
  Move(Data, Result[5], UniverseSize);
  Result[High(Result)] := $E7;
end;

function BuildDmx4AllPacket(const Data, Last: TDmxUniverse; HasLast: Boolean): TBytes;
var
  Half, I, First, Final, Count: Integer;
  Block: TBytes;

  procedure AddSingle(Channel: Integer);
  begin
    Result := Result + [Byte($E2 + Half), Byte(Channel), Data[Half * 256 + Channel]];
  end;

begin
  Result := nil;
  for Half := 0 to 1 do
  begin
    First := -1;
    Final := -1;
    Count := 0;
    for I := 0 to 255 do
      if not HasLast or (Data[Half * 256 + I] <> Last[Half * 256 + I]) then
      begin
        if First < 0 then
          First := I;
        Final := I;
        Inc(Count);
      end;
    if Count = 0 then
      Continue;
    if 3 * Count <= 4 + Final - First + 1 then
    begin
      for I := First to Final do
        if not HasLast or (Data[Half * 256 + I] <> Last[Half * 256 + I]) then
          AddSingle(I);
      Continue;
    end;
    // Ein Block fasst höchstens 255 Kanäle, der letzte kommt notfalls einzeln
    Count := Min(255, Final - First + 1);
    Block := [Byte($FF), Byte(First), Byte(Half), Byte(Count)];
    SetLength(Block, 4 + Count);
    Move(Data[Half * 256 + First], Block[4], Count);
    Result := Result + Block;
    if First + Count - 1 < Final then
      AddSingle(Final);
  end;
end;

function BuildMiniDmxPacket(const Data: TDmxUniverse): TBytes;
begin
  SetLength(Result, 2 + UniverseSize + 1);
  Result[0] := $5A;
  Result[1] := $A2; // 512 Kanäle
  Move(Data, Result[2], UniverseSize);
  Result[High(Result)] := $A5;
end;

{ TSerialDriver }

constructor TSerialDriver.Create(Config: TOutputConfig);
begin
  inherited Create(Config.Routes);
  FPortName := Config.Setting('port', '');
end;

function TSerialDriver.Setup: TSerialSetup;
begin
  Result.Baud := 115200;
  Result.TwoStopBits := False;
  Result.Rts := True;
end;

procedure TSerialDriver.Open;
var
  Name: string;
begin
  Name := FPortName;
  if Name = '' then
    Name := PickSerialPort(ListSerialPorts);
  FPort := OpenSerialPort(Name, Setup);
end;

procedure TSerialDriver.Close;
begin
  FPort := nil;
end;

{ TProDriver }

constructor TProDriver.Create(Config: TOutputConfig; Baud: Integer);
begin
  inherited Create(Config);
  FBaud := Baud;
end;

function TProDriver.Setup: TSerialSetup;
begin
  Result := inherited;
  Result.Baud := FBaud;
end;

procedure TProDriver.Send(Port: Integer; const Data: TDmxUniverse);
begin
  FPort.Write(BuildProPacket(Data));
end;

{ TOpenDmxDriver }

function TOpenDmxDriver.Setup: TSerialSetup;
begin
  Result.Baud := 250000;
  Result.TwoStopBits := True;
  Result.Rts := False; // schaltet den Leitungstreiber auf Senden
end;

function TOpenDmxDriver.RefreshIntervalMs: Integer;
begin
  // Ohne ständige Wiederholung gehen viele Scheinwerfer aus
  Result := 30;
end;

procedure TOpenDmxDriver.Send(Port: Integer; const Data: TDmxUniverse);
var
  B: TBytes;
  Elapsed: UInt64;
begin
  // Das vorige Paket muss die Leitung verlassen haben, sonst schneidet der Break es ab
  Elapsed := GetTickCount64 - FLastStart;
  if Elapsed < DmxFrameMs then
    Sleep(DmxFrameMs - Elapsed);
  FPort.SendBreak;
  SetLength(B, 1 + UniverseSize);
  B[0] := 0; // DMX-Startcode
  Move(Data, B[1], UniverseSize);
  FLastStart := GetTickCount64;
  FPort.Write(B);
end;

{ TDmx4AllDriver }

function TDmx4AllDriver.Setup: TSerialSetup;
begin
  Result := inherited;
  Result.Baud := 38400;
end;

function TDmx4AllDriver.RefreshIntervalMs: Integer;
begin
  // Alle Kanäle brauchen bei dieser Geschwindigkeit schon 0,14 s
  Result := 3000;
end;

procedure TDmx4AllDriver.Open;
var
  A: TBytes;
  I: Integer;
begin
  inherited;
  FHasLast := False;
  for I := 1 to 3 do
  begin
    FPort.ClearInput;
    FPort.Write(TEncoding.ASCII.GetBytes('C?'));
    A := FPort.Read(1, 300);
    if (Length(A) = 1) and (A[0] = Ord('G')) then
      Exit;
  end;
  raise EPCDError.Create(Tr('An diesem Anschluss antwortet kein DMX4ALL-Interface'));
end;

procedure TDmx4AllDriver.Send(Port: Integer; const Data: TDmxUniverse);
var
  B: TBytes;
begin
  B := BuildDmx4AllPacket(Data, FLast, FHasLast);
  if B = nil then
    B := BuildDmx4AllPacket(Data, FLast, False); // Wiederholung ohne Änderung
  FPort.ClearInput; // Bestätigungen des vorigen Pakets
  FPort.Write(B);
  FLast := Data;
  FHasLast := True;
end;

{ TMiniDmxDriver }

procedure TMiniDmxDriver.Send(Port: Integer; const Data: TDmxUniverse);
var
  A: TBytes;
begin
  FPort.ClearInput;
  FPort.Write(BuildMiniDmxPacket(Data));
  A := FPort.Read(3, 300);
  if Length(A) < 3 then
    raise EPCDError.Create(Tr('An diesem Anschluss antwortet kein MiniDMX-Interface'));
  if A[1] <> $C1 then
    raise EPCDError.Create(Tr('Das MiniDMX-Interface meldet einen Fehler'));
end;

initialization
  OpenSerialPort :=
    function(const Port: string; const Setup: TSerialSetup): ISerialPort
    begin
      Result := TWindowsSerialPort.Create(Port, Setup);
    end;
  TOutputManager.RegisterDriver('enttecpro',
    function(Config: TOutputConfig): TOutputDriver
    begin
      Result := TProDriver.Create(Config, 57600);
    end);
  TOutputManager.RegisterDriver('eurolitepro',
    function(Config: TOutputConfig): TOutputDriver
    begin
      Result := TProDriver.Create(Config, 115200);
    end);
  TOutputManager.RegisterDriver('eurolitepro2',
    function(Config: TOutputConfig): TOutputDriver
    begin
      Result := TProDriver.Create(Config, 250000);
    end);
  TOutputManager.RegisterDriver('enttecopen',
    function(Config: TOutputConfig): TOutputDriver
    begin
      Result := TOpenDmxDriver.Create(Config);
    end);
  TOutputManager.RegisterDriver('dmx4all',
    function(Config: TOutputConfig): TOutputDriver
    begin
      Result := TDmx4AllDriver.Create(Config);
    end);
  TOutputManager.RegisterDriver('minidmx',
    function(Config: TOutputConfig): TOutputDriver
    begin
      Result := TMiniDmxDriver.Create(Config);
    end);

end.
