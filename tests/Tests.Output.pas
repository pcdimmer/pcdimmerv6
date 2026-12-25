unit Tests.Output;

interface

uses
  DUnitX.TestFramework, Winapi.Winsock2, System.SysUtils, System.Classes, PCD.Types, PCD.Project,
  PCD.Output, PCD.Output.ArtNet, PCD.Engine;

type
  [TestFixture]
  TOutputTests = class
  public
    [Test] procedure ArtDmxPaketAufbau;
    [Test] procedure ArtPollReplyAuswerten;
    [Test] procedure VomGeraetBisZumNetzwerkpaket;
    [Test] procedure BlockierteAusgabeBremstKernelNicht;
    [Test] procedure NachFehlerWirdNeuVerbunden;
    [Test] procedure UngueltigeAdresseWirdGemeldet;
  end;

implementation

uses
  System.Diagnostics, System.SyncObjs, PCD.FixtureType, PCD.Kernel, Tests.Files;

type
  /// Ausgabe, die beim Senden hängt oder Fehler wirft
  TFaultyDriver = class(TOutputDriver)
  protected
    procedure Open; override;
    procedure Close; override;
    procedure Send(Port: Integer; const Data: TDmxUniverse); override;
    function RetryDelayMs: Integer; override;
  public
    SendDelayMs: Integer;
    FailCount: Integer;
    Opened: Integer;
    LastValue: Byte;
  end;

procedure TFaultyDriver.Open;
begin
  Inc(Opened);
end;

procedure TFaultyDriver.Close;
begin
end;

function TFaultyDriver.RetryDelayMs: Integer;
begin
  Result := 50;
end;

procedure TFaultyDriver.Send(Port: Integer; const Data: TDmxUniverse);
begin
  Sleep(SendDelayMs);
  if FailCount > 0 then
  begin
    Dec(FailCount);
    raise Exception.Create('Kabel gezogen');
  end;
  LastValue := Data[0];
end;

function Route(Universe, Port: Integer): TOutputRoute;
begin
  Result.Universe := Universe;
  Result.Port := Port;
end;

procedure TOutputTests.ArtDmxPaketAufbau;
var
  D: TDmxUniverse;
  P: TArtDmxPacket;
begin
  FillChar(D, SizeOf(D), 0);
  D[0] := 11;
  D[511] := 22;
  P := BuildArtDmx($1234, 7, D);
  Assert.AreEqual(530, SizeOf(P));
  Assert.AreEqual('Art-Net', string(PAnsiChar(@P[0])));
  Assert.AreEqual($00, Integer(P[8]));
  Assert.AreEqual($50, Integer(P[9]));
  Assert.AreEqual(14, Integer(P[11]));
  Assert.AreEqual(7, Integer(P[12]));
  Assert.AreEqual($34, Integer(P[14]), 'SubUni');
  Assert.AreEqual($12, Integer(P[15]), 'Net');
  Assert.AreEqual(512, Integer(P[16] * 256 + P[17]));
  Assert.AreEqual(11, Integer(P[18]));
  Assert.AreEqual(22, Integer(P[529]));
end;

procedure TOutputTests.ArtPollReplyAuswerten;
var
  B: TBytes;
  N: TArtNetNode;
begin
  SetLength(B, 239);
  FillChar(B[0], Length(B), 0);
  Move(TEncoding.ASCII.GetBytes('Art-Net')[0], B[0], 7);
  B[9] := $21;
  B[10] := 192; B[11] := 168; B[12] := 1; B[13] := 50;
  B[18] := 1; B[19] := 2;
  Move(TEncoding.ASCII.GetBytes('Node')[0], B[26], 4);
  B[173] := 2;
  B[174] := $80; B[175] := $80;
  B[190] := 3; B[191] := 4;
  Assert.IsTrue(ParseArtPollReply(B, N));
  Assert.AreEqual('192.168.1.50', N.IP);
  Assert.AreEqual('Node', N.ShortName);
  Assert.AreEqual(2, Integer(Length(N.Outputs)));
  Assert.AreEqual($123, N.Outputs[0]);
  SetLength(B, 100);
  Assert.IsFalse(ParseArtPollReply(B, N));
  Assert.IsFalse(ParseArtPollReply(nil, N));
end;

procedure TOutputTests.VomGeraetBisZumNetzwerkpaket;
var
  S: TSocket;
  Addr: TSockAddrIn;
  Len, Timeout, Received, Packets: Integer;
  Buf: array [0 .. 1499] of Byte;
  E: TPCDEngine;
  F: TFixture;
  O: TOutputConfig;
  Scene: TScene;
  M: TMessageList;
  W: TStopwatch;
  First, Last, Previous, SeqErrors: Integer;
  LastSeq: Integer;
begin
  // Empfänger auf einem freien Port des eigenen Rechners
  S := socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  E := TPCDEngine.Create;
  M := TMessageList.Create;
  try
    FillChar(Addr, SizeOf(Addr), 0);
    Addr.sin_family := AF_INET;
    Addr.sin_addr.S_addr := htonl(INADDR_LOOPBACK);
    Assert.AreEqual(0, bind(S, TSockAddr(Pointer(@Addr)^), SizeOf(Addr)));
    Len := SizeOf(Addr);
    getsockname(S, TSockAddr(Pointer(@Addr)^), Len);
    Timeout := 500;
    setsockopt(S, SOL_SOCKET, SO_RCVTIMEO, @Timeout, SizeOf(Timeout));

    F := E.Project.AddFixture(E.Project.AddFixtureType(LoadType('Generic_RGBScheinwerfer')), 'PAR', 0, 9);
    Scene := TScene.Create;
    Scene.Name := 'Rot';
    Scene.FadeMs := 1000;
    Scene.SetValue(F.Id, 'r', 1);
    E.Project.Scenes.Add(Scene);
    O := TOutputConfig.Create;
    O.Driver := 'artnet';
    O.Settings.Add('host', '127.0.0.1');
    O.Settings.Add('port', ntohs(Addr.sin_port).ToString);
    O.Routes := [Route(0, 5)];
    E.Project.Outputs.Add(O);
    E.OutputsChanged(M);
    Assert.AreEqual('', M.AsText);
    E.Start;
    E.StartScene(Scene.Id);

    First := -1;
    Last := -1;
    Previous := -1;
    Packets := 0;
    SeqErrors := 0;
    LastSeq := -1;
    W := TStopwatch.StartNew;
    while W.ElapsedMilliseconds < 1300 do
    begin
      Received := recv(S, Buf, SizeOf(Buf), 0);
      if Received <= 0 then
        Continue;
      Assert.AreEqual(530, Received);
      Assert.AreEqual(5, Integer(Buf[14]));
      if (LastSeq >= 0) and (Buf[12] <> LastSeq + 1) and not((LastSeq = 255) and (Buf[12] = 1)) then
        Inc(SeqErrors);
      LastSeq := Buf[12];
      Last := Buf[18 + 9];
      if First < 0 then
        First := Last;
      Assert.IsTrue(Last >= Previous, 'Der Fade darf nicht zurückspringen');
      Previous := Last;
      Inc(Packets);
    end;
    System.Writeln(Format('%d Art-Net-Pakete während eines 1-s-Fades', [Packets]));
    Assert.IsTrue(First < 40, 'Beginn: ' + First.ToString);
    Assert.AreEqual(255, Last);
    Assert.IsTrue((Packets >= 36) and (Packets <= 46), Packets.ToString);
    Assert.AreEqual(0, SeqErrors);
    Assert.AreEqual(Ord(osRunning), Ord(E.Outputs.Status(O.Id).State));
    Assert.AreEqual(1.0, E.GetAttribute(F.Id, 'r'), 1E-6);
    Assert.AreEqual(-1.0, E.GetAttribute(F.Id, 'pan'), 0);
  finally
    M.Free;
    E.Free;
    closesocket(S);
  end;
end;

procedure TOutputTests.BlockierteAusgabeBremstKernelNicht;
var
  D: TFaultyDriver;
  Frame: TDmxFrame;
  W: TStopwatch;
  I: Integer;
begin
  D := TFaultyDriver.Create([Route(0, 0)]);
  try
    D.SendDelayMs := 300;
    D.Start;
    SetLength(Frame, 1);
    W := TStopwatch.StartNew;
    for I := 1 to 100 do
    begin
      Frame[0][0] := I;
      D.Submit(Frame);
      Sleep(1);
    end;
    Assert.IsTrue(W.ElapsedMilliseconds < 1700);
    Sleep(900);
    Assert.AreEqual(100, Integer(D.LastValue), 'Der neueste Wert muss ankommen');
  finally
    D.Free;
  end;
end;

procedure TOutputTests.NachFehlerWirdNeuVerbunden;
var
  D: TFaultyDriver;
  Frame: TDmxFrame;
begin
  D := TFaultyDriver.Create([Route(0, 0)]);
  try
    D.FailCount := 2;
    SetLength(Frame, 1);
    Frame[0][0] := 77;
    D.Submit(Frame);
    D.Start;
    Sleep(600);
    Assert.AreEqual(3, D.Opened);
    Assert.AreEqual(77, Integer(D.LastValue));
    Assert.AreEqual(Ord(osRunning), Ord(D.Status.State));
  finally
    D.Free;
  end;
end;

procedure TOutputTests.UngueltigeAdresseWirdGemeldet;
var
  E: TPCDEngine;
  O: TOutputConfig;
  M: TMessageList;
begin
  E := TPCDEngine.Create;
  M := TMessageList.Create;
  try
    O := TOutputConfig.Create;
    O.Driver := 'artnet';
    O.Settings.Add('host', '300.1.2');
    O.Routes := [Route(0, 0)];
    E.Project.Outputs.Add(O);
    E.OutputsChanged(M);
    Sleep(150);
    Assert.AreEqual(Ord(osError), Ord(E.Outputs.Status(O.Id).State));
    Assert.IsTrue(E.Outputs.Status(O.Id).Message.Contains('300.1.2'));
    O.Driver := 'gibtsnicht';
    E.OutputsChanged(M);
    Assert.AreEqual(1, M.CountOf(msError));
  finally
    M.Free;
    E.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TOutputTests);

end.
