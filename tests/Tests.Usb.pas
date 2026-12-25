unit Tests.Usb;

{ DE-Interface, FX5 und Nodle mit nachgebildeter Firmware: Das Gerät im Test wertet die
  Pakete so aus wie code.asm. }

interface

uses
  DUnitX.TestFramework, System.SysUtils, PCD.Types, PCD.Project, PCD.Output, PCD.Output.Usb;

type
  [TestFixture]
  TUsbTests = class
  private
    FConfig: TOutputConfig;
    D: TOutputDriver;
    procedure Start(const Driver: string; const Ports: TArray<Integer>; const Serial: string = '');
    procedure Values(const Pairs: TArray<Integer>);
    function WaitFor(State: TOutputState): Boolean;
    function WaitForValue(Device, Channel, Value: Integer): Boolean;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure WerteKommenAnBevorDasSignalStartet;
    [Test] procedure NurGeaenderteBloecke;
    [Test] procedure AuswahlPerNummerUndSeriennummer;
    [Test] procedure JedesGeraetNurBeimPassendenTreiber;
    [Test] procedure BeimBeendenKeinSignal;
    [Test] procedure AbziehenUndWiederEinstecken;
    [Test] procedure BelegtesInterface;
    [Test] procedure KlareMeldungOhneInterface;
  end;

implementation

uses
  Winapi.Windows, System.SyncObjs;

type
  TFakeDevice = record
    Info: THidInfo;
    Plugged, Busy: Boolean;
    Memory: TDmxUniverse;
    Mode: Integer;
    Packets: TBytes;     // erstes Byte jedes Pakets
    FirstAtStart: Integer; // Wert von Kanal 1, als das Signal eingeschaltet wurde
  end;

  TFakePort = class(TInterfacedObject, IHidPort)
    Index: Integer;
    destructor Destroy; override;
    procedure Write(const Packet: TBytes);
  end;

var
  Fakes: array [0 .. 4] of TFakeDevice;
  Lock: TCriticalSection;

destructor TFakePort.Destroy;
begin
  Fakes[Index].Busy := False;
  inherited;
end;

procedure TFakePort.Write(const Packet: TBytes);
begin
  Lock.Enter;
  try
    if not Fakes[Index].Plugged then
      raise EPCDError.Create('Die Verbindung zum Interface wurde getrennt');
    if Length(Packet) <> 33 then
      raise EPCDError.Create('falsche Paketgröße');
    Fakes[Index].Packets := Fakes[Index].Packets + [Packet[0]];
    if Packet[0] < 16 then
      Move(Packet[1], Fakes[Index].Memory[Packet[0] * 32], 32)
    else if Packet[0] = 16 then
    begin
      if (Fakes[Index].Mode = 0) and (Packet[1] <> 0) then
        Fakes[Index].FirstAtStart := Fakes[Index].Memory[0];
      Fakes[Index].Mode := Packet[1];
    end
    else
      raise EPCDError.Create('Zeiten des Interfaces dürfen nicht verstellt werden');
  finally
    Lock.Leave;
  end;
end;

function FakeList: TArray<THidInfo>;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to High(Fakes) do
    if Fakes[I].Plugged then
      Result := Result + [Fakes[I].Info];
end;

function FakeOpen(const Path: string): IHidPort;
var
  P: TFakePort;
begin
  if Fakes[Path.ToInteger].Busy then
    raise EPCDError.Create('Das Interface wird schon von einem anderen Programm oder Ausgang benutzt');
  P := TFakePort.Create;
  P.Index := Path.ToInteger;
  Fakes[P.Index].Busy := True;
  Result := P;
end;

procedure TUsbTests.Setup;

  procedure Add(Index: Integer; Vendor, Product: Word; const Serial: string);
  begin
    Fakes[Index] := Default(TFakeDevice);
    Fakes[Index].Info.Path := Index.ToString;
    Fakes[Index].Info.Vendor := Vendor;
    Fakes[Index].Info.Product := Product;
    Fakes[Index].Info.Serial := Serial;
    Fakes[Index].Plugged := True;
    Fakes[Index].Memory[0] := 200; // Rest einer früheren Verbindung
  end;

begin
  FConfig := TOutputConfig.Create;
  Add(0, $16D0, $0833, '0000000000000R4S');
  Add(1, $04B4, $0F1F, '0000000000000811');
  Add(2, $16D0, $0830, '00000000000000U1');
  Add(3, $16C0, $088B, '00000000000000F5');
  Add(4, $046D, $C52B, 'Maus');
  ListHidDevices := FakeList;
  OpenHidPort := FakeOpen;
end;

procedure TUsbTests.TearDown;
begin
  FreeAndNil(D);
  FreeAndNil(FConfig);
end;

procedure TUsbTests.Start(const Driver: string; const Ports: TArray<Integer>; const Serial: string);
var
  I: Integer;
begin
  FConfig.Driver := Driver;
  SetLength(FConfig.Routes, Length(Ports));
  for I := 0 to High(Ports) do
  begin
    FConfig.Routes[I].Universe := I;
    FConfig.Routes[I].Port := Ports[I];
  end;
  if Serial <> '' then
    FConfig.Settings.AddOrSetValue('serial', Serial);
  D := TUsbDmxDriver.Create(FConfig);
end;

/// Kanal (ab 0) und Wert abwechselnd, in jedem Universum gleich
procedure TUsbTests.Values(const Pairs: TArray<Integer>);
var
  F: TDmxFrame;
  I, U: Integer;
begin
  SetLength(F, Length(FConfig.Routes));
  for U := 0 to High(F) do
  begin
    FillChar(F[U], SizeOf(F[U]), 0);
    for I := 0 to Length(Pairs) div 2 - 1 do
      F[U][Pairs[I * 2]] := Pairs[I * 2 + 1];
  end;
  D.Submit(F);
end;

function TUsbTests.WaitFor(State: TOutputState): Boolean;
var
  T: UInt64;
begin
  T := GetTickCount64;
  while (D.Status.State <> State) and (GetTickCount64 - T < 5000) do
    Sleep(2);
  Result := D.Status.State = State;
end;

function TUsbTests.WaitForValue(Device, Channel, Value: Integer): Boolean;
var
  T: UInt64;
begin
  T := GetTickCount64;
  repeat
    Lock.Enter;
    Result := (Fakes[Device].Mode = 2) and (Fakes[Device].Memory[Channel] = Value);
    Lock.Leave;
    if Result then
      Exit;
    Sleep(2);
  until GetTickCount64 - T > 5000;
end;

procedure TUsbTests.WerteKommenAnBevorDasSignalStartet;
begin
  Start('fx5', [0]);
  Values([0, 7, 31, 8, 32, 9, 511, 10]);
  D.Start;
  Assert.IsTrue(WaitForValue(1, 0, 7), D.Status.Message);
  Assert.IsTrue(WaitForValue(1, 31, 8));
  Assert.IsTrue(WaitForValue(1, 32, 9));
  Assert.IsTrue(WaitForValue(1, 511, 10));
  Assert.AreEqual(7, Fakes[1].FirstAtStart, 'Reste der letzten Verbindung dürfen nicht aufblitzen');
end;

procedure TUsbTests.NurGeaenderteBloecke;
var
  I, N: Integer;
begin
  Start('fx5', [0]);
  Values([]);
  D.Start;
  Assert.IsTrue(WaitForValue(1, 0, 0));
  Sleep(20);
  Lock.Enter;
  Assert.AreEqual(17, Integer(Length(Fakes[1].Packets)), 'am Anfang alles und die Betriebsart');
  Fakes[1].Packets := nil;
  Lock.Leave;
  for I := 1 to 10 do
  begin
    Values([100, I]);
    Assert.IsTrue(WaitForValue(1, 100, I));
  end;
  Sleep(20);
  N := Length(Fakes[1].Packets);
  // Dazwischen darf einmal die regelmäßige Wiederholung liegen
  Assert.IsTrue((N = 10) or (N = 26) or (N = 27), N.ToString);
  Assert.AreEqual(3, Integer(Fakes[1].Packets[0]), 'Kanal 101 steht im vierten Block');
end;

procedure TUsbTests.AuswahlPerNummerUndSeriennummer;
begin
  Start('fx5', [1, 0]);
  Values([5, 50]);
  D.Start;
  Assert.IsTrue(WaitForValue(3, 5, 50), 'Interface 2 ist das FX5');
  Assert.IsTrue(WaitForValue(1, 5, 50));
  FreeAndNil(D);
  Start('fx5', [0], '00000000000000f5');
  Values([5, 60]);
  D.Start;
  Assert.IsTrue(WaitForValue(3, 5, 60));
  Assert.AreEqual(50, Integer(Fakes[1].Memory[5]), 'das andere bleibt unberührt');
end;

procedure TUsbTests.JedesGeraetNurBeimPassendenTreiber;
var
  L: TArray<TUsbInterface>;
begin
  L := ListUsbInterfaces('fx5');
  Assert.AreEqual(2, Integer(Length(L)));
  Assert.AreEqual('DE-Interface', L[0].Name);
  Assert.AreEqual('FX5', L[1].Name);
  L := ListUsbInterfaces('nodleu1');
  Assert.AreEqual(2, Integer(Length(L)));
  Assert.AreEqual('Nodle R4S', L[0].Name);
  Assert.AreEqual('00000000000000U1', L[1].Serial);
  Start('nodleu1', [1]);
  Values([0, 1]);
  D.Start;
  Assert.IsTrue(WaitForValue(2, 0, 1), D.Status.Message);
  Assert.AreEqual(0, Integer(Length(Fakes[1].Packets)));
end;

procedure TUsbTests.BeimBeendenKeinSignal;
begin
  Start('fx5', [0]);
  Values([0, 1]);
  D.Start;
  Assert.IsTrue(WaitForValue(1, 0, 1));
  FreeAndNil(D);
  Assert.AreEqual(0, Fakes[1].Mode);
  Assert.IsFalse(Fakes[1].Busy, 'wieder frei für andere Programme');
end;

procedure TUsbTests.AbziehenUndWiederEinstecken;
begin
  Start('fx5', [0], '0000000000000811');
  Values([0, 1]);
  D.Start;
  Assert.IsTrue(WaitForValue(1, 0, 1));
  Lock.Enter;
  Fakes[1].Plugged := False;
  Fakes[1].Mode := 0;
  FillChar(Fakes[1].Memory, SizeOf(TDmxUniverse), 0);
  Lock.Leave;
  // Ohne neue Werte: Die regelmäßige Wiederholung bemerkt es
  Assert.IsTrue(WaitFor(osError));
  Assert.Contains(D.Status.Message, 'getrennt');
  Fakes[1].Plugged := True;
  Assert.IsTrue(WaitForValue(1, 0, 1), 'verbindet sich von selbst neu');
end;

procedure TUsbTests.BelegtesInterface;
begin
  Fakes[1].Busy := True;
  Start('fx5', [0]);
  D.Start;
  Assert.IsTrue(WaitFor(osError));
  Assert.Contains(D.Status.Message, 'anderen Programm');
  Fakes[1].Busy := False;
  Assert.IsTrue(WaitFor(osRunning));
end;

procedure TUsbTests.KlareMeldungOhneInterface;
begin
  Start('fx5', [2]);
  D.Start;
  Assert.IsTrue(WaitFor(osError));
  Assert.Contains(D.Status.Message, 'Interface 3 ist nicht angeschlossen (gefunden: 2)');
  FreeAndNil(D);
  Start('fx5', [0], 'GIBTESNICHT');
  D.Start;
  Assert.IsTrue(WaitFor(osError));
  Assert.Contains(D.Status.Message, 'GIBTESNICHT ist nicht angeschlossen');
  FreeAndNil(D);
  FConfig.Settings.Clear;
  Fakes[1].Plugged := False;
  Fakes[3].Plugged := False;
  Start('fx5', [0]);
  D.Start;
  Assert.IsTrue(WaitFor(osError));
  Assert.Contains(D.Status.Message, 'kein Interface');
end;

initialization
  Lock := TCriticalSection.Create;
  TDUnitX.RegisterTestFixture(TUsbTests);

finalization
  Lock.Free;

end.
