unit PCD.Output.Usb;

{ DE-Interface, FX5, Nodle U1 und Nodle R4S direkt über den HID-Treiber von Windows,
  ohne DLL des Herstellers.

  Alle verstehen Pakete mit 33 Bytes (Quelle: Firmware 1.10 des DE-Interfaces, code.asm).
  Das erste Byte bestimmt den Inhalt:
    0..15  32 DMX-Werte ab Kanal Block * 32
    16     Betriebsart, Bitmuster: 1 = DMX-Eingang -> DMX-Ausgang, 2 = PC -> DMX-Ausgang,
           4 = DMX-Eingang -> PC; 0 = kein Signal
    17     Zeiten des DMX-Signals (hier nicht benutzt)
    18     diese Zeiten dauerhaft speichern (hier nicht benutzt)
  Das Interface wiederholt das DMX-Signal selbst, geänderte Blöcke genügen.

  Einstellungen im Projekt:
    serial   Seriennummer des Interfaces (leer = Port entspricht der Reihenfolge)
  Port einer Route: laufende Nummer des Interfaces ab 0. }

interface

uses
  System.SysUtils, PCD.Types, PCD.Project, PCD.Output;

type
  THidInfo = record
    Path, Serial: string;
    Vendor, Product: Word;
  end;

  IHidPort = interface
    ['{5E0C3B52-7B0E-4C0B-9C53-6D1C2C6E7A41}']
    /// Kehrt zurück, wenn das Gerät das Paket angenommen hat, sonst Exception
    procedure Write(const Packet: TBytes);
  end;

  TUsbInterface = record
    Serial, Name: string;
  end;

  TUsbDmxDriver = class(TOutputDriver)
  private type
    TLink = record
      Port: IHidPort;
      Last: TDmxUniverse;
      Started: Boolean;
      LastFull: UInt64;
    end;
  private
    FDriver, FSerial: string;
    FPorts: TArray<Integer>;
    FLinks: TArray<TLink>; // je Port; bei fester Seriennummer nur einer
    procedure SendMode(const Port: IHidPort; Mode: Byte);
  protected
    procedure Open; override;
    procedure Close; override;
    procedure Send(Port: Integer; const Data: TDmxUniverse); override;
  public
    constructor Create(Config: TOutputConfig);
  end;

/// Angeschlossene Interfaces zum Treiber "fx5" oder "nodleu1"
function ListUsbInterfaces(const Driver: string): TArray<TUsbInterface>;

var
  /// Für Tests austauschbar
  ListHidDevices: function: TArray<THidInfo>;
  OpenHidPort: function(const Path: string): IHidPort;

implementation

uses
  PCD.Lang, Winapi.Windows, System.Math;

const
  MaxInterfaces = 8;
  WriteTimeoutMs = 500;
  FullRefreshMs = 1000;
  BlockSize = 32;
  BlockCount = SizeOf(TDmxUniverse) div BlockSize;
  PacketSize = 1 + BlockSize;
  CmdMode = 16;
  ModeOff = 0;
  ModePcToDmx = 2;

type
  TModel = record
    Vendor, Product: Word;
    Driver, Name: string;
  end;

const
  Models: array [0 .. 3] of TModel = (
    (Vendor: $04B4; Product: $0F1F; Driver: 'fx5'; Name: 'DE-Interface'),
    (Vendor: $16C0; Product: $088B; Driver: 'fx5'; Name: 'FX5'),
    (Vendor: $16D0; Product: $0830; Driver: 'nodleu1'; Name: 'Nodle U1'),
    (Vendor: $16D0; Product: $0833; Driver: 'nodleu1'; Name: 'Nodle R4S'));

function FindModel(const Info: THidInfo; out Model: TModel): Boolean;
var
  M: TModel;
begin
  for M in Models do
    if (M.Vendor = Info.Vendor) and (M.Product = Info.Product) then
    begin
      Model := M;
      Exit(True);
    end;
  Result := False;
end;

{ --- Zugriff über Windows --- }

const
  GUID_DEVINTERFACE_HID: TGUID = '{4D1E55B2-F16F-11CF-88CB-001111000030}';

function CM_Get_Device_Interface_List_Size(out Len: ULONG; const InterfaceClass: TGUID; DeviceId: PChar;
  Flags: ULONG): DWORD; stdcall; external 'cfgmgr32.dll' name 'CM_Get_Device_Interface_List_SizeW';
function CM_Get_Device_Interface_List(const InterfaceClass: TGUID; DeviceId: PChar; Buffer: PChar; Len: ULONG;
  Flags: ULONG): DWORD; stdcall; external 'cfgmgr32.dll' name 'CM_Get_Device_Interface_ListW';
function HidD_GetSerialNumberString(Device: THandle; Buffer: Pointer; Len: ULONG): ByteBool; stdcall;
  external 'hid.dll';

type
  TWindowsHidPort = class(TInterfacedObject, IHidPort)
  private
    FHandle, FDone: THandle;
  public
    constructor Create(const Path: string);
    destructor Destroy; override;
    procedure Write(const Packet: TBytes);
  end;

constructor TWindowsHidPort.Create(const Path: string);
begin
  inherited Create;
  // Schreiben nicht freigeben: Zwei Programme würden sich sonst gegenseitig die Werte überschreiben.
  // Lesen muss frei bleiben, sonst kommt auch ReadSerial nicht mehr an die Seriennummer.
  FHandle := CreateFile(PChar(Path), GENERIC_WRITE, FILE_SHARE_READ, nil, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, 0);
  if FHandle = INVALID_HANDLE_VALUE then
    case GetLastError of
      ERROR_SHARING_VIOLATION, ERROR_ACCESS_DENIED:
        raise EPCDError.Create(Tr('Das Interface wird schon von einem anderen Programm oder Ausgang benutzt'));
      ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND:
        raise EPCDError.Create(Tr('Die Verbindung zum Interface wurde getrennt'));
    else
      raise EPCDError.Create(Tr('Das Interface lässt sich nicht öffnen: ') + SysErrorMessage(GetLastError));
    end;
  FDone := CreateEvent(nil, True, False, nil);
end;

destructor TWindowsHidPort.Destroy;
begin
  if (FHandle <> 0) and (FHandle <> INVALID_HANDLE_VALUE) then
    CloseHandle(FHandle);
  if FDone <> 0 then
    CloseHandle(FDone);
  inherited;
end;

procedure TWindowsHidPort.Write(const Packet: TBytes);
var
  Report: array [0 .. PacketSize] of Byte; // davor die Berichtsnummer, hier immer 0
  Overlapped: TOverlapped;
  Written, Error: DWORD;
begin
  FillChar(Report, SizeOf(Report), 0);
  Move(Packet[0], Report[1], Min(Length(Packet), PacketSize));
  FillChar(Overlapped, SizeOf(Overlapped), 0);
  Overlapped.hEvent := FDone;
  if not WriteFile(FHandle, Report, SizeOf(Report), Written, @Overlapped) then
  begin
    Error := GetLastError;
    if Error = ERROR_IO_PENDING then
    begin
      if WaitForSingleObject(FDone, WriteTimeoutMs) <> WAIT_OBJECT_0 then
      begin
        // Windows benutzt Report und Overlapped, bis der Abbruch bestätigt ist
        CancelIoEx(FHandle, @Overlapped);
        GetOverlappedResult(FHandle, Overlapped, Written, True);
        raise EPCDError.Create(Tr('Das Interface antwortet nicht'));
      end;
      if GetOverlappedResult(FHandle, Overlapped, Written, False) then
        Exit;
      Error := GetLastError;
    end;
    raise EPCDError.Create(Tr('Die Verbindung zum Interface wurde getrennt: ') + SysErrorMessage(Error));
  end;
end;

/// "\\?\HID#VID_04B4&PID_0F1F#..." -> $04B4 beim Schlüssel "VID_"
function IdFromPath(const Path, Key: string): Word;
var
  P: Integer;
begin
  P := Pos(Key, Path.ToUpper);
  if P = 0 then
    Exit(0);
  Result := StrToIntDef('$' + Copy(Path, P + Length(Key), 4), 0);
end;

function ReadSerial(const Path: string): string;
var
  H: THandle;
  Buffer: array [0 .. 127] of Char;
begin
  Result := '';
  // Zugriff 0 genügt für die Eigenschaften und gelingt auch, wenn das Gerät benutzt wird
  H := CreateFile(PChar(Path), 0, FILE_SHARE_READ or FILE_SHARE_WRITE, nil, OPEN_EXISTING, 0, 0);
  if H = INVALID_HANDLE_VALUE then
    Exit;
  try
    FillChar(Buffer, SizeOf(Buffer), 0);
    if HidD_GetSerialNumberString(H, @Buffer, SizeOf(Buffer) - SizeOf(Char)) then
      Result := Trim(PChar(@Buffer));
  finally
    CloseHandle(H);
  end;
end;

function ListWindowsHid: TArray<THidInfo>;
var
  Len: ULONG;
  Buffer: TArray<Char>;
  P: PChar;
  Info: THidInfo;
  Model: TModel;
begin
  Result := nil;
  if (CM_Get_Device_Interface_List_Size(Len, GUID_DEVINTERFACE_HID, nil, 0) <> 0) or (Len < 2) then
    Exit;
  SetLength(Buffer, Len + 1);
  if CM_Get_Device_Interface_List(GUID_DEVINTERFACE_HID, nil, PChar(Buffer), Len, 0) <> 0 then
    Exit; // gerade geändert; der nächste Versuch folgt von selbst
  P := PChar(Buffer);
  while P^ <> #0 do
  begin
    Info.Path := P;
    Inc(P, Length(Info.Path) + 1);
    Info.Vendor := IdFromPath(Info.Path, 'VID_');
    Info.Product := IdFromPath(Info.Path, 'PID_');
    // Fremde Geräte (Tastatur, Maus …) gar nicht erst anfassen
    if FindModel(Info, Model) then
    begin
      Info.Serial := ReadSerial(Info.Path);
      Result := Result + [Info];
    end;
  end;
end;

function OpenWindowsHid(const Path: string): IHidPort;
begin
  Result := TWindowsHidPort.Create(Path);
end;

{ --- Treiber --- }

function DevicesFor(const Driver: string): TArray<THidInfo>;
var
  Info: THidInfo;
  Model: TModel;
begin
  Result := nil;
  for Info in ListHidDevices do
    if FindModel(Info, Model) and (Model.Driver = Driver) then
      Result := Result + [Info];
end;

function ListUsbInterfaces(const Driver: string): TArray<TUsbInterface>;
var
  Info: THidInfo;
  Model: TModel;
  Found: TUsbInterface;
begin
  Result := nil;
  for Info in DevicesFor(Driver) do
  begin
    FindModel(Info, Model);
    Found.Serial := Info.Serial;
    Found.Name := Model.Name;
    Result := Result + [Found];
  end;
end;

constructor TUsbDmxDriver.Create(Config: TOutputConfig);
var
  R: TOutputRoute;
begin
  for R in Config.Routes do
  begin
    if not InRange(R.Port, 0, MaxInterfaces - 1) then
      raise EPCDError.CreateFmt(Tr('Interface-Nummer %d ist ungültig'), [R.Port + 1]);
    FPorts := FPorts + [R.Port];
  end;
  inherited Create(Config.Routes);
  FDriver := Config.Driver.ToLower;
  FSerial := Config.Setting('serial', '');
end;

procedure TUsbDmxDriver.SendMode(const Port: IHidPort; Mode: Byte);
var
  Packet: TBytes;
begin
  SetLength(Packet, PacketSize);
  Packet[0] := CmdMode;
  Packet[1] := Mode;
  Port.Write(Packet);
end;

procedure TUsbDmxDriver.Open;
var
  Devices: TArray<THidInfo>;
  I, Port: Integer;
begin
  Devices := DevicesFor(FDriver);
  if Devices = nil then
    raise EPCDError.Create(Tr('Es ist kein Interface angeschlossen'));
  FLinks := nil;
  SetLength(FLinks, MaxInterfaces);
  if FSerial <> '' then
  begin
    for I := 0 to High(Devices) do
      if SameText(Devices[I].Serial, FSerial) then
      begin
        FLinks[0].Port := OpenHidPort(Devices[I].Path);
        Exit;
      end;
    for I := 0 to High(Devices) do
      if Devices[I].Serial = '' then
        raise EPCDError.CreateFmt(Tr('Das Interface %s wurde nicht gefunden. Vielleicht benutzt es ein anderes Programm.'),
          [FSerial]);
    raise EPCDError.CreateFmt(Tr('Das Interface %s ist nicht angeschlossen'), [FSerial]);
  end;
  for Port in FPorts do
  begin
    if Port > High(Devices) then
      raise EPCDError.CreateFmt(Tr('Interface %d ist nicht angeschlossen (gefunden: %d)'), [Port + 1, Length(Devices)]);
    if FLinks[Port].Port = nil then
      FLinks[Port].Port := OpenHidPort(Devices[Port].Path);
  end;
end;

procedure TUsbDmxDriver.Close;
var
  I: Integer;
begin
  for I := 0 to High(FLinks) do
    if FLinks[I].Port <> nil then
      try
        SendMode(FLinks[I].Port, ModeOff);
      except
        // Beim Abziehen ist das Gerät schon weg
      end;
  FLinks := nil;
end;

procedure TUsbDmxDriver.Send(Port: Integer; const Data: TDmxUniverse);
var
  Packet: TBytes;
  Block, Index: Integer;
  Full: Boolean;
begin
  Index := IfThen(FSerial <> '', 0, Port);
  // Regelmäßig alles senden. So fällt auch ohne Änderungen auf, wenn das Kabel gezogen wird.
  Full := not FLinks[Index].Started or (GetTickCount64 - FLinks[Index].LastFull >= FullRefreshMs) or
    CompareMem(@Data, @FLinks[Index].Last, SizeOf(Data));
  for Block := 0 to BlockCount - 1 do
    if Full or not CompareMem(@Data[Block * BlockSize], @FLinks[Index].Last[Block * BlockSize], BlockSize) then
    begin
      SetLength(Packet, PacketSize);
      Packet[0] := Block;
      Move(Data[Block * BlockSize], Packet[1], BlockSize);
      FLinks[Index].Port.Write(Packet);
    end;
  FLinks[Index].Last := Data;
  if Full then
  begin
    // Erst nach den Werten einschalten: Im Interface stehen noch die der letzten Verbindung
    SendMode(FLinks[Index].Port, ModePcToDmx);
    FLinks[Index].Started := True;
    FLinks[Index].LastFull := GetTickCount64;
  end;
end;

function CreateDriver(Config: TOutputConfig): TOutputDriver;
begin
  Result := TUsbDmxDriver.Create(Config);
end;

initialization
  ListHidDevices := ListWindowsHid;
  OpenHidPort := OpenWindowsHid;
  TOutputManager.RegisterDriver('fx5', CreateDriver);
  TOutputManager.RegisterDriver('nodleu1', CreateDriver);

end.
