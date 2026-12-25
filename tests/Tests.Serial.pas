unit Tests.Serial;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.SyncObjs, PCD.Types, PCD.Project, PCD.Output,
  PCD.Output.Serial;

type
  /// Nachgebildeter Anschluss: merkt sich alles, was gesendet wird
  TFakePort = class(TInterfacedObject, ISerialPort)
  private
    FLock: TCriticalSection;
    FAnswer: TBytes;
  public
    Setup: TSerialSetup;
    Name, Device: string;
    Sent: TArray<TBytes>;
    Breaks: Integer;
    Broken: Boolean;
    constructor Create;
    destructor Destroy; override;
    procedure Write(const Data: TBytes);
    function Read(Count, TimeoutMs: Integer): TBytes;
    procedure ClearInput;
    procedure SendBreak;
    function Count: Integer;
    function Last: TBytes;
  end;

  [TestFixture]
  TSerialTests = class
  private
    FPort: TFakePort;
    FHold: ISerialPort;
    FOpened: Integer;
    FOldOpen: TOpenSerialPort;
    FConfig: TOutputConfig;
    FDriver: TOutputDriver;
    procedure Start(const Driver: string);
    procedure WaitFor(const Condition: TFunc<Boolean>; const Text: string);
    procedure Submit(Channel, Value: Integer);
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure ProPaket;
    [Test] procedure Dmx4AllPaketeErgebenDieselbenWerte;
    [Test] procedure MiniDmxPaket;
    [Test] procedure AnschlussAutomatischWaehlen;
    [Test] procedure ProInterfaces;
    [Test] procedure OpenDmxWiederholtStaendig;
    [Test] procedure Dmx4AllSendetNurAenderungen;
    [Test] procedure FremdesGeraetWirdErkannt;
    [Test] procedure AbgezogenesKabelVerbindetNeu;
    [Test] procedure EchteAnschluesseAuflisten;
  end;

implementation

uses
  System.Classes, System.Diagnostics;

{ TFakePort }

constructor TFakePort.Create;
begin
  inherited;
  FLock := TCriticalSection.Create;
end;

destructor TFakePort.Destroy;
begin
  FLock.Free;
  inherited;
end;

procedure TFakePort.Write(const Data: TBytes);
begin
  if Broken then
    raise EPCDError.Create('Kabel gezogen');
  FLock.Enter;
  try
    if (Device = 'dmx4all') and (TEncoding.ANSI.GetString(Data) = 'C?') then
      FAnswer := [Ord('G')]
    else
    begin
      Sent := Sent + [Copy(Data)];
      if Device = 'minidmx' then
        FAnswer := [$5A, $C1, $A5];
    end;
  finally
    FLock.Leave;
  end;
end;

function TFakePort.Read(Count, TimeoutMs: Integer): TBytes;
begin
  Result := Copy(FAnswer, 0, Count);
  FAnswer := nil;
end;

procedure TFakePort.ClearInput;
begin
  FAnswer := nil;
end;

procedure TFakePort.SendBreak;
begin
  Inc(Breaks);
end;

function TFakePort.Count: Integer;
begin
  FLock.Enter;
  Result := Length(Sent);
  FLock.Leave;
end;

function TFakePort.Last: TBytes;
begin
  FLock.Enter;
  Result := Sent[High(Sent)];
  FLock.Leave;
end;

{ TSerialTests }

procedure TSerialTests.Setup;
var
  R: TOutputRoute;
begin
  FOldOpen := OpenSerialPort;
  FPort := TFakePort.Create;
  FHold := FPort;
  FOpened := 0;
  OpenSerialPort :=
    function(const Port: string; const ASetup: TSerialSetup): ISerialPort
    begin
      Inc(FOpened);
      FPort.Name := Port;
      FPort.Setup := ASetup;
      Result := FPort;
    end;
  FConfig := TOutputConfig.Create;
  FConfig.Settings.Add('port', 'COM7');
  R.Universe := 0;
  R.Port := 0;
  FConfig.Routes := [R];
  FDriver := nil;
end;

procedure TSerialTests.TearDown;
begin
  FreeAndNil(FDriver);
  FConfig.Free;
  OpenSerialPort := FOldOpen;
  FHold := nil;
end;

procedure TSerialTests.Start(const Driver: string);
begin
  FPort.Device := Driver;
  if Driver = 'enttecpro' then
    FDriver := TProDriver.Create(FConfig, 57600)
  else if Driver = 'enttecopen' then
    FDriver := TOpenDmxDriver.Create(FConfig)
  else if Driver = 'minidmx' then
    FDriver := TMiniDmxDriver.Create(FConfig)
  else
    FDriver := TDmx4AllDriver.Create(FConfig);
  FDriver.Start;
end;

procedure TSerialTests.WaitFor(const Condition: TFunc<Boolean>; const Text: string);
var
  W: TStopwatch;
begin
  W := TStopwatch.StartNew;
  while not Condition do
  begin
    Assert.IsTrue(W.ElapsedMilliseconds < 5000, Text);
    Sleep(2);
  end;
end;

procedure TSerialTests.Submit(Channel, Value: Integer);
var
  F: TDmxFrame;
begin
  SetLength(F, 1);
  F[0][Channel - 1] := Value;
  FDriver.Submit(F);
end;

procedure TSerialTests.ProPaket;
var
  D: TDmxUniverse;
  P: TBytes;
begin
  FillChar(D, SizeOf(D), 0);
  D[0] := 11;
  D[511] := 22;
  P := BuildProPacket(D);
  Assert.AreEqual(518, Integer(Length(P)));
  Assert.AreEqual($7E, Integer(P[0]));
  Assert.AreEqual(6, Integer(P[1]));
  Assert.AreEqual(513, Integer(P[2] + 256 * P[3]));
  Assert.AreEqual(0, Integer(P[4]));
  Assert.AreEqual(11, Integer(P[5]));
  Assert.AreEqual(22, Integer(P[516]));
  Assert.AreEqual($E7, Integer(P[517]));
end;

/// Verhält sich wie das Interface laut Befehlsliste des Herstellers
procedure Decode(const P: TBytes; var D: TDmxUniverse);
var
  I, First, Count: Integer;
begin
  I := 0;
  while I < Length(P) do
    case P[I] of
      $E2, $E3:
        begin
          D[(P[I] - $E2) * 256 + P[I + 1]] := P[I + 2];
          Inc(I, 3);
        end;
      $FF:
        begin
          First := P[I + 1] + 256 * P[I + 2];
          Count := P[I + 3];
          Assert.IsTrue(First mod 256 + Count <= 256, 'Block reicht nicht über die Hälfte hinaus');
          Move(P[I + 4], D[First], Count);
          Inc(I, 4 + Count);
        end;
    else
      Assert.Fail('unbekannter Befehl');
    end;
end;

procedure TSerialTests.Dmx4AllPaketeErgebenDieselbenWerte;
var
  Last, Now, Device: TDmxUniverse;
  Round_, I: Integer;
  P: TBytes;
begin
  RandSeed := 3;
  FillChar(Device, SizeOf(Device), 77); // unbekannter Anfangszustand
  FillChar(Last, SizeOf(Last), 0);
  FillChar(Now, SizeOf(Now), 0);
  for Round_ := 0 to 200 do
  begin
    P := BuildDmx4AllPacket(Now, Last, Round_ > 0);
    Decode(P, Device);
    Assert.IsTrue(CompareMem(@Now, @Device, SizeOf(Now)), 'Durchgang ' + Round_.ToString);
    Assert.IsTrue(Length(P) <= 526);
    Last := Now;
    for I := 1 to Random(Random(500) + 1) do
      Now[Random(512)] := Random(256);
  end;
  Now := Last;
  Now[300] := Now[300] xor 1;
  Assert.AreEqual(3, Integer(Length(BuildDmx4AllPacket(Now, Last, True))), 'ein Kanal, drei Bytes');
  Assert.AreEqual(0, Integer(Length(BuildDmx4AllPacket(Last, Last, True))));
end;

procedure TSerialTests.MiniDmxPaket;
var
  D: TDmxUniverse;
  P: TBytes;
begin
  FillChar(D, SizeOf(D), 5);
  P := BuildMiniDmxPacket(D);
  Assert.AreEqual(515, Integer(Length(P)));
  Assert.AreEqual($5A, Integer(P[0]));
  Assert.AreEqual($A2, Integer(P[1]));
  Assert.AreEqual($A5, Integer(P[514]));
end;

procedure TSerialTests.AnschlussAutomatischWaehlen;
var
  None, Two: TArray<TSerialPortInfo>;

  function Port(const Name: string; Usb: Boolean): TSerialPortInfo;
  begin
    Result.Port := Name;
    Result.Title := '';
    Result.Usb := Usb;
  end;

begin
  None := [Port('COM1', False)];
  Two := [Port('COM5', True), Port('COM6', True)];
  Assert.AreEqual('COM5', PickSerialPort([Port('COM1', False), Port('COM5', True)]));
  Assert.WillRaise(
    procedure
    begin
      PickSerialPort(None);
    end, EPCDError);
  Assert.WillRaise(
    procedure
    begin
      PickSerialPort(Two);
    end, EPCDError);
end;

procedure TSerialTests.ProInterfaces;
begin
  Start('enttecpro');
  Submit(5, 200);
  WaitFor(
    function: Boolean
    begin
      Result := (FPort.Count > 0) and (FPort.Last[9] = 200);
    end, 'Kanal 5 kommt an');
  Assert.AreEqual('COM7', FPort.Name);
  Assert.AreEqual(57600, FPort.Setup.Baud);
  Assert.IsTrue(FDriver.Status.State = osRunning);
end;

procedure TSerialTests.OpenDmxWiederholtStaendig;
var
  N: Integer;
begin
  Start('enttecopen');
  Submit(512, 99);
  WaitFor(
    function: Boolean
    begin
      Result := (FPort.Count > 0) and (FPort.Last[512] = 99);
    end, 'Kanal 512 kommt an');
  Assert.AreEqual(513, Integer(Length(FPort.Last)));
  Assert.AreEqual(250000, FPort.Setup.Baud);
  Assert.IsTrue(FPort.Setup.TwoStopBits);
  N := FPort.Count;
  Sleep(1000);
  N := FPort.Count - N;
  Assert.IsTrue((N >= 12) and (N <= 41), 'Pakete je Sekunde: ' + N.ToString);
  Assert.IsTrue(FPort.Breaks >= FPort.Count, 'vor jedem Paket ein Break');
end;

procedure TSerialTests.Dmx4AllSendetNurAenderungen;
begin
  Start('dmx4all');
  WaitFor(
    function: Boolean
    begin
      Result := FPort.Count = 1;
    end, 'erstes Paket');
  Assert.IsTrue(Length(FPort.Last) > 512, 'zuerst alle Kanäle');
  Submit(3, 50);
  WaitFor(
    function: Boolean
    begin
      Result := FPort.Count = 2;
    end, 'zweites Paket');
  Assert.AreEqual(3, Integer(Length(FPort.Last)));
  Assert.AreEqual($E2, Integer(FPort.Last[0]));
  Assert.AreEqual(2, Integer(FPort.Last[1]));
  Assert.AreEqual(50, Integer(FPort.Last[2]));
end;

procedure TSerialTests.FremdesGeraetWirdErkannt;
begin
  FDriver := TDmx4AllDriver.Create(FConfig);
  FPort.Device := 'etwas anderes';
  FDriver.Start;
  WaitFor(
    function: Boolean
    begin
      Result := FDriver.Status.State = osError;
    end, 'Fehler wird gemeldet');
  Assert.IsTrue(FDriver.Status.Message.Contains('DMX4ALL'));
end;

procedure TSerialTests.AbgezogenesKabelVerbindetNeu;
begin
  Start('minidmx');
  WaitFor(
    function: Boolean
    begin
      Result := FPort.Count > 0;
    end, 'läuft');
  FPort.Broken := True;
  Submit(1, 10);
  WaitFor(
    function: Boolean
    begin
      Result := FDriver.Status.State = osError;
    end, 'Störung');
  FPort.Broken := False;
  WaitFor(
    function: Boolean
    begin
      Result := (FOpened > 1) and (FDriver.Status.State = osRunning) and (FPort.Last[2] = 10);
    end, 'verbindet sich von selbst neu');
end;

procedure TSerialTests.EchteAnschluesseAuflisten;
var
  P: TSerialPortInfo;
begin
  for P in ListSerialPorts do
    Assert.IsTrue(P.Port <> '');
  // Ein fehlender Anschluss ergibt eine verständliche Meldung
  try
    FOldOpen('COM250', FPort.Setup);
    Assert.Fail('COM250 gibt es nicht');
  except
    on E: EPCDError do
      Assert.IsTrue(E.Message.Contains('COM250'), E.Message);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TSerialTests);

end.
