unit Tests.Remote;

interface

uses
  Winapi.Windows, DUnitX.TestFramework, System.SysUtils, System.Classes, System.SyncObjs, System.JSON,
  System.Generics.Collections, PCD.Types, PCD.Items, PCD.FixtureType, PCD.Project, PCD.Kernel, PCD.Color,
  App.Controller, App.Midi, App.Surface, App.Xctl, App.StreamDeck, App.Web, App.Remote, App.QrCode;

type
  [TestFixture]
  TRemoteTests = class
  private
    C: TController;
    FTime: Double;
    FQueue: TList<TProc>;
    FLock: TCriticalSection;
    FSent: TList<TBytes>;
    FWeb: TWebServer;
    FToken: string;
    FCode: Integer;
    procedure Add(const Key: string; Count: Integer; const Name: string = '');
    procedure Run(Ms: Integer);
    procedure Post(const P: TProc);
    procedure Pump;
    procedure CaptureSend(const Data: TBytes);
    function Value(Fixture: Integer; const Attribute: string): Double;
    function Scene(const Name: string): string;
    function Panel(const Actions: array of TPanelAction; const ItemId: string): TPanelPage;
    function Http(const Method, Path: string; const Body: string = ''): string;
    procedure StartWeb;
    function Sent(const Prefix: TBytes): TBytes;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure ZuordnungSpeichernUndLaden;
    [Test] procedure ZuordnungOhneZielEntfaellt;
    [Test] procedure MidiNachrichten;
    [Test] procedure MidiReglerUndTasten;
    [Test] procedure MidiAuswahlZaehltBeimDruecken;
    [Test] procedure Endlosregler;
    [Test] procedure Anlernen;
    [Test] procedure EinstellungenBleibenErhalten;
    [Test] procedure QrFehlerkorrektur;
    [Test] procedure QrLesbar;
    [Test] procedure WebAnmeldung;
    [Test] procedure WebSperreNachFalscherPin;
    [Test] procedure WebZeigtUndBedient;
    [Test] procedure WebHaeltTasteUndLaesstLos;
    [Test] procedure WebGeraeteSteuern;
    [Test] procedure WebUngueltigeAnfragen;
    [Test] procedure WebNeustartGleicherPort;
    [Test] procedure PultFolgtDerAuswahl;
    [Test] procedure PultAuswahlplaetze;
    [Test] procedure PultTasteHaltenKehrtZurueck;
    [Test] procedure PultBetriebsarten;
    [Test] procedure PultMotorreglerNichtGegenFinger;
    [Test] procedure PultZufallsbedienung;
    [Test] procedure XTouchImNetz;
    [Test] procedure StreamDeckPakete;
    [Test] procedure StreamDeckBilddrehung;
    [Test] procedure StreamDeckSeiten;
    [Test] procedure StreamDeckRegler;
  end;

implementation

uses
  Winapi.Winsock2, System.IOUtils, System.Math, System.Types, System.Net.HttpClient, System.Net.URLClient,
  Vcl.Graphics, Tests.Files;

procedure TRemoteTests.Setup;
begin
  C := TController.Create;
  C.DeviceLibrary.Load([DevicesFolder], C.Messages);
  FQueue := TList<TProc>.Create;
  FLock := TCriticalSection.Create;
  FSent := TList<TBytes>.Create;
  FTime := 0;
  FToken := '';
  Run(0);
end;

procedure TRemoteTests.TearDown;
begin
  FreeAndNil(FWeb);
  Pump;
  FSent.Free;
  FLock.Free;
  FQueue.Free;
  C.Free;
end;

procedure TRemoteTests.Run(Ms: Integer);
var
  I: Integer;
begin
  C.Engine.Kernel.Tick(FTime);
  for I := 1 to Ms div 25 do
  begin
    FTime := FTime + 25;
    C.Engine.Kernel.Tick(FTime);
  end;
end;

procedure TRemoteTests.Add(const Key: string; Count: Integer; const Name: string);
var
  O: TAddFixtureOptions;
  T: TFixtureType;
begin
  O.Count := Count;
  O.Name := Name;
  if Name = '' then
    O.Name := Key;
  O.Universe := 0;
  O.Address := 0;
  O.CreateGroup := Count > 1;
  for T in C.DeviceLibrary.Types do
    if T.Key = Key then
    begin
      C.AddFixtures(T, O);
      Exit;
    end;
  Assert.Fail('Gerät fehlt: ' + Key);
end;

function TRemoteTests.Value(Fixture: Integer; const Attribute: string): Double;
begin
  Run(25);
  Result := C.Engine.GetAttribute(C.Engine.Project.Fixtures[Fixture].Id, Attribute);
end;

function TRemoteTests.Scene(const Name: string): string;
begin
  C.SelectAll;
  C.SetColor(TRGB.Create(1, 0, 0));
  Run(25);
  Result := C.CreateScene(Name, 0).Id;
  C.ClearDirect;
  Run(500);
end;

function TRemoteTests.Panel(const Actions: array of TPanelAction; const ItemId: string): TPanelPage;
var
  I: Integer;
  B: TPanelButton;
begin
  C.AddPanelPage('Seite');
  Result := C.Engine.Project.Panels.Last;
  Result.Buttons := nil;
  Result.Columns := 5;
  Result.Rows := 3;
  for I := 0 to High(Actions) do
  begin
    B := Default(TPanelButton);
    B.Column := I mod 5;
    B.Row := I div 5;
    B.Action := Actions[I];
    if B.Action in ItemActions then
      B.ItemId := ItemId;
    B.Color := -1;
    Result.SetButton(B);
  end;
end;

procedure TRemoteTests.Post(const P: TProc);
begin
  FLock.Enter;
  FQueue.Add(P);
  FLock.Leave;
end;

procedure TRemoteTests.Pump;
var
  L: TArray<TProc>;
  P: TProc;
begin
  FLock.Enter;
  L := FQueue.ToArray;
  FQueue.Clear;
  FLock.Leave;
  for P in L do
    P();
end;

procedure TRemoteTests.CaptureSend(const Data: TBytes);
begin
  FSent.Add(Data);
end;

/// Letzte gesendete Nachricht mit diesem Anfang
function TRemoteTests.Sent(const Prefix: TBytes): TBytes;
var
  I: Integer;
begin
  for I := FSent.Count - 1 downto 0 do
    if (Length(FSent[I]) >= Length(Prefix)) and CompareMem(@FSent[I][0], @Prefix[0], Length(Prefix)) then
      Exit(FSent[I]);
  Result := nil;
end;

{ --- Zuordnungen und MIDI --- }

function Binding(const Source: string; Action: TPanelAction; const Item: string = '';
  const Attribute: string = ''; const Group: string = ''; Relative: Boolean = False): TRemoteBinding;
begin
  Result.Source := Source;
  Result.Action := Action;
  Result.ItemId := Item;
  Result.Attribute := Attribute;
  Result.GroupId := Group;
  Result.Relative := Relative;
end;

procedure TRemoteTests.ZuordnungSpeichernUndLaden;
var
  FileName, Id, Group: string;
begin
  Add('Generic_RGBScheinwerfer', 2);
  Id := Scene('Rot');
  Group := C.Engine.Project.Groups[0].Id;
  C.Engine.Project.SetBinding(Binding('midi:note:1:60', paFlash, Id));
  C.Engine.Project.SetBinding(Binding('midi:cc:1:7', paFader, '', 'r', Group, True));
  C.Engine.Project.SetBinding(Binding('midi:cc:1:7', paFader, '', 'g', Group, True)); // ersetzt
  FileName := TPath.Combine(TPath.GetTempPath, NewId + '.pcd6');
  try
    C.Save(FileName);
    C.NewProject;
    Assert.AreEqual(0, Integer(Length(C.Engine.Project.Bindings)));
    C.Open(FileName);
    Assert.AreEqual(2, Integer(Length(C.Engine.Project.Bindings)));
    Assert.AreEqual(Id, C.Engine.Project.Bindings[0].ItemId);
    Assert.IsTrue(C.Engine.Project.Bindings[0].Action = paFlash);
    Assert.AreEqual('g', C.Engine.Project.Bindings[1].Attribute);
    Assert.AreEqual(Group, C.Engine.Project.Bindings[1].GroupId);
    Assert.IsTrue(C.Engine.Project.Bindings[1].Relative);
  finally
    TFile.Delete(FileName);
  end;
end;

procedure TRemoteTests.ZuordnungOhneZielEntfaellt;
var
  Id: string;
begin
  Add('Generic_RGBScheinwerfer', 2);
  Id := Scene('Rot');
  C.Engine.Project.SetBinding(Binding('a', paFlash, Id));
  C.Engine.Project.SetBinding(Binding('b', paFader, '', 'r', C.Engine.Project.Groups[0].Id));
  C.Engine.Project.SetBinding(Binding('c', paBlackout));
  C.DeleteScene(Id);
  Assert.AreEqual(2, Integer(Length(C.Engine.Project.Bindings)));
  C.DeleteGroup(C.Engine.Project.Groups[0].Id);
  Assert.AreEqual(1, Integer(Length(C.Engine.Project.Bindings)));
  C.Undo;
  C.Undo;
  Assert.AreEqual(3, Integer(Length(C.Engine.Project.Bindings)));
end;

procedure TRemoteTests.MidiNachrichten;
var
  S: string;
  V: Double;
  B: TBytes;
begin
  Assert.IsTrue(ParseMidi([$93, 60, 127], S, V));
  Assert.AreEqual('midi:note:4:60', S);
  Assert.AreEqual(1.0, V, 1E-6);
  ParseMidi([$93, 60, 0], S, V);
  Assert.AreEqual(0.0, V, 1E-6);
  ParseMidi([$83, 60, 90], S, V);
  Assert.AreEqual('midi:note:4:60', S);
  Assert.AreEqual(0.0, V, 1E-6);
  ParseMidi([$E1, $7F, $7F], S, V);
  Assert.AreEqual('midi:pitch:2:0', S);
  Assert.AreEqual(1.0, V, 1E-6);
  Assert.IsFalse(ParseMidi([$A0, 1, 1], S, V));
  B := BuildMidi('midi:cc:16:119', 0.5);
  Assert.AreEqual($BF, Integer(B[0]));
  Assert.AreEqual(119, Integer(B[1]));
  Assert.AreEqual(64, Integer(B[2]));
  Assert.AreEqual(0, Integer(Length(BuildMidi('pult:5', 1))));
  Assert.AreEqual(0, Integer(Length(BuildMidi('midi:cc:99:7', 1))));
  Assert.AreEqual(3, RelativeSteps(3 / 127));
  Assert.AreEqual(-1, RelativeSteps(127 / 127));
  Assert.AreEqual(-3, RelativeSteps(125 / 127));
  MidiDevices; // darf auch ohne Geräte nicht stolpern
end;

procedure TRemoteTests.MidiReglerUndTasten;
var
  H: TRemoteHub;
  Id: string;
begin
  Add('Generic_RGBScheinwerfer', 2);
  Id := Scene('Rot');
  H := TRemoteHub.Create(C);
  try
    C.Engine.Project.SetBinding(Binding('midi:note:1:1', paToggle, Id));
    C.Engine.Project.SetBinding(Binding('midi:note:1:2', paFlash, Id));
    C.Engine.Project.SetBinding(Binding('midi:cc:1:1', paFader, Id));
    C.Engine.Project.SetBinding(Binding('midi:cc:1:2', paMaster));
    C.Engine.Project.SetBinding(Binding('midi:cc:1:3', paBlackout));
    H.Input('midi:note:1:1', 0.2); // leiser Anschlag zählt auch
    H.Input('midi:note:1:1', 0);
    Assert.IsTrue(C.Engine.IsActive(Id));
    Assert.AreEqual(1.0, H.BindingState(C.Engine.Project.Bindings[0]), 1E-6);
    H.Input('midi:note:1:1', 1);
    H.Input('midi:note:1:1', 0);
    Assert.IsFalse(C.Engine.IsActive(Id));
    H.Input('midi:note:1:2', 1);
    Assert.IsTrue(C.Engine.IsActive(Id));
    H.Input('midi:note:1:2', 0);
    Assert.IsFalse(C.Engine.IsActive(Id));
    H.Input('midi:cc:1:1', 0.5);
    Assert.AreEqual(0.5, C.Engine.ItemLevel(Id), 1E-6);
    H.Input('midi:cc:1:2', 0.25);
    Assert.AreEqual(0.25, Double(C.Engine.Kernel.GrandMaster), 1E-6);
    // Regler über die Mitte schaltet genau einmal
    H.Input('midi:cc:1:3', 0.4);
    H.Input('midi:cc:1:3', 0.6);
    H.Input('midi:cc:1:3', 0.9);
    Assert.IsTrue(C.Engine.Kernel.Blackout);
    H.Input('midi:cc:1:3', 0.1);
    H.Input('midi:cc:1:3', 0.7);
    Assert.IsFalse(C.Engine.Kernel.Blackout);
    H.Input('midi:cc:1:99', 1); // nicht belegt
  finally
    H.Free;
  end;
end;

procedure TRemoteTests.MidiAuswahlZaehltBeimDruecken;
var
  H: TRemoteHub;
begin
  Add('Generic_RGBScheinwerfer', 2);
  H := TRemoteHub.Create(C);
  try
    C.Engine.Project.SetBinding(Binding('midi:note:1:1', paFader, '', 'r'));
    C.Select([C.Engine.Project.Fixtures[0].Id]);
    H.Input('midi:note:1:1', 1);
    Assert.AreEqual(1.0, Value(0, 'r'), 0.001);
    Assert.AreEqual(0.0, Value(1, 'r'), 0.001);
    C.Select([C.Engine.Project.Fixtures[1].Id]);
    H.Input('midi:note:1:1', 0);
    Run(500);
    Assert.AreEqual(0.0, Value(0, 'r'), 0.001);
    Assert.AreEqual(0, C.DirectCount);
  finally
    H.Free;
  end;
end;

procedure TRemoteTests.Endlosregler;
var
  H: TRemoteHub;
  I: Integer;
begin
  Add('Generic_RGBScheinwerfer', 1);
  H := TRemoteHub.Create(C);
  try
    C.SelectAll;
    C.Engine.Project.SetBinding(Binding('midi:cc:1:1', paFader, '', 'g', '', True));
    // Mehrere Schritte zwischen zwei Kerneltakten dürfen nicht verloren gehen
    for I := 1 to 10 do
      H.Input('midi:cc:1:1', 1 / 127);
    Assert.AreEqual(10 / 127, Value(0, 'g'), 0.001);
    for I := 1 to 20 do
      H.Input('midi:cc:1:1', 127 / 127);
    Assert.AreEqual(0.0, Value(0, 'g'), 0.001);
  finally
    H.Free;
  end;
end;

procedure TRemoteTests.Anlernen;
var
  H: TRemoteHub;
  Got: string;
begin
  H := TRemoteHub.Create(C);
  try
    C.Engine.Project.SetBinding(Binding('midi:note:1:5', paBlackout));
    Got := '';
    H.Learn(
      procedure(S: string)
      begin
        Got := S;
      end);
    H.Input('midi:note:1:5', 0);
    Assert.AreEqual('', Got);
    H.Input('midi:note:1:5', 1);
    Assert.AreEqual('midi:note:1:5', Got);
    Assert.IsFalse(C.Engine.Kernel.Blackout, 'Anlernen führt nichts aus');
    H.Input('midi:note:1:5', 0);
    H.Input('midi:note:1:5', 1);
    Assert.IsTrue(C.Engine.Kernel.Blackout);
  finally
    H.Free;
  end;
end;

procedure TRemoteTests.EinstellungenBleibenErhalten;
var
  H: TRemoteHub;
  FileName, Pin: string;
begin
  FileName := TPath.Combine(TPath.GetTempPath, NewId + '.ini');
  try
    H := TRemoteHub.Create(C);
    try
      H.Activate(FileName);
      Assert.IsFalse(H.Web.Running, 'nach der Installation ist alles aus');
      Assert.IsTrue(H.Xctl = nil);
      Assert.AreEqual(6, Length(H.Settings.WebPin));
      Pin := H.Settings.WebPin;
      H.Settings.WebPort := 8123;
      H.Settings.DeckEnabled := True;
      H.ApplyDecks;
      H.Tick(GetTickCount64);
      H.Save;
    finally
      H.Free;
    end;
    H := TRemoteHub.Create(C);
    try
      H.Activate(FileName);
      Assert.AreEqual(8123, H.Settings.WebPort);
      Assert.AreEqual(Pin, H.Settings.WebPin);
      Assert.IsTrue(H.Settings.DeckEnabled);
      H.ProjectChanged;
    finally
      H.Free;
    end;
  finally
    TFile.Delete(FileName);
  end;
end;

{ --- QR-Code --- }

procedure TRemoteTests.QrFehlerkorrektur;
const
  Expected: array [0 .. 9] of Byte = (196, 35, 39, 119, 235, 215, 231, 226, 93, 23);
var
  E: TBytes;
  I: Integer;
begin
  // Beispiel aus der Norm: HELLO WORLD, Version 1-M
  E := QrErrorCode([32, 91, 11, 120, 209, 114, 220, 77, 67, 64, 236, 17, 236, 17, 236, 17], 10);
  Assert.AreEqual(10, Integer(Length(E)));
  for I := 0 to 9 do
    Assert.AreEqual(Integer(Expected[I]), Integer(E[I]));
end;

/// Unabhängiger Leser für die Versionen 1 bis 5 (Fehlerstufe L, ein Block)
function ReadQr(const M: TQrMatrix): string;
var
  N, V, X, Y, Col, I, K, Mask, Bits, Len: Integer;
  Up, B: Boolean;
  Stream: TList<Boolean>;
  Bytes, Data, Ecc: TBytes;

  function Reserved(X, Y: Integer): Boolean;
  begin
    Result := ((X < 9) and (Y < 9)) or ((X >= N - 8) and (Y < 9)) or ((X < 9) and (Y >= N - 8)) or (X = 6) or
      (Y = 6) or ((V > 1) and (Abs(X - (N - 7)) <= 2) and (Abs(Y - (N - 7)) <= 2));
  end;

  function Masked(X, Y: Integer): Boolean;
  begin
    case Mask of
      0: Result := (X + Y) mod 2 = 0;
      1: Result := Y mod 2 = 0;
      2: Result := X mod 3 = 0;
      3: Result := (X + Y) mod 3 = 0;
      4: Result := (Y div 2 + X div 3) mod 2 = 0;
      5: Result := (X * Y) mod 2 + (X * Y) mod 3 = 0;
      6: Result := ((X * Y) mod 2 + (X * Y) mod 3) mod 2 = 0;
    else
      Result := ((X + Y) mod 2 + (X * Y) mod 3) mod 2 = 0;
    end;
  end;

const
  DataLen: array [1 .. 5] of Integer = (19, 34, 55, 80, 108);
  EccLen: array [1 .. 5] of Integer = (7, 10, 15, 20, 26);
begin
  N := Length(M);
  V := (N - 17) div 4;
  // Suchmuster und Taktlinien
  for I := 0 to 6 do
  begin
    Assert.IsTrue(M[0][I] and M[I][0] and M[6][I] and M[N - 7][I] and M[I][N - 1], 'Suchmuster');
    Assert.IsFalse(M[7][I] or M[I][7] or M[N - 8][I] or M[7][N - 1 - I], 'Trennlinie');
  end;
  for I := 8 to N - 9 do
    Assert.IsTrue((M[6][I] = (I mod 2 = 0)) and (M[I][6] = (I mod 2 = 0)), 'Taktlinie');
  Assert.IsTrue(M[N - 8][8], 'dunkles Modul');
  // Formatangabe links oben waagerecht: Bits 14..0
  Bits := 0;
  for I := 0 to 5 do
    Bits := Bits * 2 + Ord(M[8][I]);
  Bits := Bits * 2 + Ord(M[8][7]);
  Bits := Bits * 2 + Ord(M[8][8]);
  Bits := Bits * 2 + Ord(M[7][8]);
  for I := 5 downto 0 do
    Bits := Bits * 2 + Ord(M[I][8]);
  // zweite Kopie
  K := 0;
  for I := 0 to 6 do
    K := K * 2 + Ord(M[N - 1 - I][8]);
  for I := N - 8 to N - 1 do
    K := K * 2 + Ord(M[8][I]);
  Assert.AreEqual(Bits, K, 'beide Formatangaben gleich');
  Bits := Bits xor $5412;
  Assert.AreEqual(1, Bits shr 13, 'Fehlerstufe L');
  Mask := (Bits shr 10) and 7;
  // BCH-Prüfung
  K := Bits;
  for I := 14 downto 10 do
    if K and (1 shl I) <> 0 then
      K := K xor ($537 shl (I - 10));
  Assert.AreEqual(0, K, 'Formatangabe gültig');

  Stream := TList<Boolean>.Create;
  try
    Col := N - 1;
    Up := True;
    while Col > 0 do
    begin
      if Col = 6 then
        Dec(Col);
      for I := 0 to N - 1 do
      begin
        Y := I;
        if Up then
          Y := N - 1 - I;
        for X := Col downto Col - 1 do
          if not Reserved(X, Y) then
            Stream.Add(M[Y][X] xor Masked(X, Y));
      end;
      Up := not Up;
      Dec(Col, 2);
    end;
    SetLength(Bytes, Stream.Count div 8);
    for I := 0 to High(Bytes) do
      for K := 0 to 7 do
      begin
        B := Stream[I * 8 + K];
        Bytes[I] := Bytes[I] * 2 + Ord(B);
      end;
  finally
    Stream.Free;
  end;
  Assert.AreEqual(DataLen[V] + EccLen[V], Integer(Length(Bytes)), 'Anzahl der Codewörter');
  Data := Copy(Bytes, 0, DataLen[V]);
  Ecc := QrErrorCode(Data, EccLen[V]);
  for I := 0 to High(Ecc) do
    Assert.AreEqual(Integer(Ecc[I]), Integer(Bytes[DataLen[V] + I]), 'Fehlerkorrektur');
  Assert.AreEqual(4, Integer(Data[0] shr 4), 'Byte-Modus');
  Len := (Data[0] and 15) shl 4 or Data[1] shr 4;
  Result := '';
  for I := 0 to Len - 1 do
    Result := Result + Char((Data[1 + I] and 15) shl 4 or Data[2 + I] shr 4);
end;

procedure TRemoteTests.QrLesbar;
var
  S: string;
begin
  S := 'http://192.168.178.123:8080/#pin=482913';
  Assert.AreEqual(S, ReadQr(MakeQrCode(S)));
  S := 'x';
  while Length(S) <= 106 do
  begin
    Assert.AreEqual(S, ReadQr(MakeQrCode(S)));
    S := S + Chr(33 + Length(S) * 7 mod 90);
  end;
end;

{ --- Web --- }

procedure TRemoteTests.StartWeb;
begin
  FWeb := TWebServer.Create(C, Post);
  FWeb.Start('127.0.0.1', 0, '123456');
end;

function TRemoteTests.Http(const Method, Path, Body: string): string;
var
  T: TThread;
  Url, Token, Text: string;
  Code: Integer;
  Start: UInt64;
  Ready: Boolean;
begin
  Url := Format('http://127.0.0.1:%d%s', [FWeb.Port, Path]);
  Token := FToken;
  if Token = '' then
    Token := 'keins';
  Code := 0;
  Text := '';
  Ready := False;
  T := TThread.CreateAnonymousThread(
    procedure
    var
      H: THTTPClient;
      R: IHTTPResponse;
      S: TStringStream;
    begin
      try
        H := THTTPClient.Create;
        S := TStringStream.Create(Body, TEncoding.UTF8);
        try
          if Method = 'GET' then
            R := H.Get(Url, nil, [TNetHeader.Create('X-Token', Token)])
          else
            R := H.Post(Url, S, nil, [TNetHeader.Create('X-Token', Token)]);
          Code := R.StatusCode;
          Text := R.ContentAsString(TEncoding.UTF8);
        finally
          S.Free;
          H.Free;
        end;
      except
        on E: Exception do
          Text := E.Message;
      end;
      Ready := True;
    end);
  T.FreeOnTerminate := False;
  try
    T.Start;
    Start := GetTickCount64;
    while not Ready and (GetTickCount64 - Start < 15000) do
    begin
      Pump;
      FWeb.Tick(GetTickCount64);
      Sleep(1);
    end;
    T.WaitFor;
  finally
    T.Free;
  end;
  FCode := Code;
  Result := Text;
end;

procedure TRemoteTests.WebAnmeldung;
var
  V: TJSONValue;
begin
  StartWeb;
  Assert.IsTrue(Http('GET', '/').Contains('PC_DIMMER'));
  Assert.AreEqual(200, FCode);
  Http('GET', '/api/show');
  Assert.AreEqual(401, FCode);
  Http('POST', '/api/do', '{"do":"blackout","on":true}');
  Assert.AreEqual(401, FCode);
  Assert.IsFalse(C.Engine.Kernel.Blackout);
  Http('POST', '/api/login', '{"pin":"000000"}');
  Assert.AreEqual(403, FCode);
  V := TJSONObject.ParseJSONValue(Http('POST', '/api/login', '{"pin":"123456"}'));
  try
    Assert.AreEqual(200, FCode);
    FToken := V.GetValue<string>('token');
    Assert.AreEqual(64, Length(FToken));
  finally
    V.Free;
  end;
  Http('GET', '/api/show');
  Assert.AreEqual(200, FCode);
  Assert.AreEqual(1, FWeb.ClientCount);
  // Eine neue PIN meldet alle ab
  FWeb.Start('127.0.0.1', 0, '654321');
  Http('GET', '/api/show');
  Assert.AreEqual(401, FCode);
end;

procedure TRemoteTests.WebSperreNachFalscherPin;
var
  I: Integer;
begin
  StartWeb;
  for I := 1 to 5 do
    Http('POST', '/api/login', '{"pin":"1"}');
  Assert.AreEqual(403, FCode);
  Http('POST', '/api/login', '{"pin":"123456"}');
  Assert.AreEqual(429, FCode);
end;

function JsonText(const Json, Path: string): string;
var
  V, F: TJSONValue;
begin
  Result := '';
  V := TJSONObject.ParseJSONValue(Json);
  if V = nil then
    Exit('kein JSON: ' + Json);
  try
    F := V.FindValue(Path);
    if F <> nil then
      Result := F.Value;
  finally
    V.Free;
  end;
end;

procedure TRemoteTests.WebZeigtUndBedient;
var
  Id, List, S: string;
  L: TCueList;
  Cue: TCue;
begin
  Add('Generic_RGBScheinwerfer', 2, 'Spot "ä"');
  Id := Scene('Blut & <Rot>');
  L := TCueList.Create;
  L.Name := 'Stück';
  Cue := Default(TCue);
  Cue.Name := 'Anfang';
  Cue.ItemIds := [Id];
  L.Cues := [Cue, Cue];
  C.AddItem(L);
  List := L.Id;
  Panel([paToggle, paFader], Id);
  StartWeb;
  FToken := JsonText(Http('POST', '/api/login', '{"pin":"123456"}'), 'token');
  S := Http('GET', '/api/show');
  Assert.AreEqual('Blut & <Rot>', JsonText(S, 'items[0].name'));
  Assert.IsTrue(JsonText(S, 'fixtures[0].name').StartsWith('Spot "ä"'), S);
  Assert.AreEqual('Anfang', JsonText(S, 'items[1].cues[0]'));
  Assert.AreEqual('5', JsonText(S, 'panels[' + (C.Engine.Project.Panels.Count - 1).ToString + '].cols'));
  Http('POST', '/api/do', '{"do":"toggle","id":"' + Id + '"}');
  Assert.AreEqual(200, FCode);
  Assert.IsTrue(C.Engine.IsActive(Id));
  Run(100);
  FWeb.Tick(GetTickCount64 + 1000);
  S := Http('GET', '/api/live?v=-1');
  Assert.AreEqual('1000', JsonText(S, 'items.' + Id), S);
  Assert.AreEqual('#FF0000', JsonText(S, 'colors[0]'));
  Http('POST', '/api/do', '{"do":"fade","id":"' + Id + '","v":0.25}');
  Assert.AreEqual(0.25, C.Engine.ItemLevel(Id), 1E-6);
  Http('POST', '/api/do', '{"do":"master","v":0.5}');
  Assert.AreEqual(0.5, Double(C.Engine.Kernel.GrandMaster), 1E-6);
  Http('POST', '/api/do', '{"do":"blackout","on":true}');
  Assert.IsTrue(C.Engine.Kernel.Blackout);
  Http('POST', '/api/do', '{"do":"go","id":"' + List + '"}');
  Http('POST', '/api/do', '{"do":"jump","n":1,"id":"' + List + '"}');
  Assert.AreEqual(1, C.Engine.CueIndex(List));
  Http('POST', '/api/do', '{"do":"back","id":"' + List + '"}');
  Assert.AreEqual(0, C.Engine.CueIndex(List));
  Http('POST', '/api/do', '{"do":"stopall"}');
  Assert.AreEqual(-1, C.Engine.CueIndex(List));
end;

procedure TRemoteTests.WebHaeltTasteUndLaesstLos;
var
  Id, Page, At: string;
begin
  Add('Generic_RGBScheinwerfer', 1);
  Id := Scene('Rot');
  Page := Panel([paFlash, paFader], Id).Id;
  StartWeb;
  FToken := JsonText(Http('POST', '/api/login', '{"pin":"123456"}'), 'token');
  At := '"page":"' + Page + '","c":0,"r":0}';
  Http('POST', '/api/do', '{"do":"press",' + At);
  Assert.IsTrue(C.Engine.IsActive(Id));
  Http('POST', '/api/do', '{"do":"release",' + At);
  Assert.IsFalse(C.Engine.IsActive(Id));
  // Handy verliert das WLAN bei gedrückter Taste
  Http('POST', '/api/do', '{"do":"press",' + At);
  FWeb.Tick(GetTickCount64 + 5000);
  Assert.IsTrue(C.Engine.IsActive(Id));
  FWeb.Tick(GetTickCount64 + 9000);
  Assert.IsFalse(C.Engine.IsActive(Id));
  // Ausschalten lässt ebenfalls los
  Http('POST', '/api/do', '{"do":"press",' + At);
  Assert.IsTrue(C.Engine.IsActive(Id));
  FWeb.Stop;
  Assert.IsFalse(C.Engine.IsActive(Id));
end;

procedure TRemoteTests.WebGeraeteSteuern;
var
  A, B, S: string;
begin
  Add('Generic_RGBScheinwerfer', 2);
  Add('Ignition_Parsifal500', 1);
  A := C.Engine.Project.Fixtures[0].Id;
  B := C.Engine.Project.Fixtures[2].Id;
  C.Select([C.Engine.Project.Fixtures[1].Id]);
  StartWeb;
  FToken := JsonText(Http('POST', '/api/login', '{"pin":"123456"}'), 'token');
  Http('POST', '/api/do', '{"do":"color","ids":["' + A + '","gibtsnicht"],"c":"#00ff00"}');
  Assert.AreEqual(1.0, Value(0, 'g'), 0.001);
  Assert.AreEqual(0.0, Value(1, 'g'), 0.001, 'Auswahl am PC bleibt unberührt');
  Http('POST', '/api/do', '{"do":"attr","ids":["' + B + '"],"a":"pan","v":0.75}');
  Assert.AreEqual(0.75, Value(2, 'pan'), 0.001);
  S := Http('POST', '/api/values', '{"ids":["' + B + '"]}');
  Assert.AreEqual(Round(0.75 * 65535).ToString, JsonText(S, 'pan'));
  Http('POST', '/api/do', '{"do":"free","ids":["' + B + '"],"a":"pan"}');
  Assert.IsFalse(C.IsDirect(B, 'pan'));
  // Gobobilder ohne Anmeldung, aber nichts außerhalb des Bilderordners
  FToken := '';
  Http('GET', '/gobo?name=..%5C..%5CDevices%5Cx.png');
  Assert.AreEqual(404, FCode);
  Http('GET', '/gobo?name=C:%5CWindows%5Cwin.ini');
  Assert.AreEqual(404, FCode);
end;

procedure TRemoteTests.WebUngueltigeAnfragen;
var
  S: string;
begin
  StartWeb;
  FToken := JsonText(Http('POST', '/api/login', '{"pin":"123456"}'), 'token');
  for S in ['', '[]', '{', '{"do":"gibtsnicht"}', '{"do":"go"}', '{"do":"toggle","id":"x"}'] do
  begin
    Http('POST', '/api/do', S);
    Assert.AreEqual(400, FCode, S);
  end;
  for S in ['{"do":"press"}', '{"do":"attr"}', '{"do":"color","c":5,"ids":7}', '{"do":"master","v":"abc"}'] do
  begin
    Http('POST', '/api/do', S);
    Assert.IsTrue((FCode = 200) or (FCode = 400), S);
  end;
  Http('GET', '/gibtsnicht');
  Assert.AreEqual(404, FCode);
  Http('GET', '/api/show');
  Assert.AreEqual(200, FCode, 'Server lebt noch');
end;

procedure TRemoteTests.WebNeustartGleicherPort;
var
  Port: Word;
  I: Integer;
begin
  StartWeb;
  Port := FWeb.Port;
  for I := 1 to 3 do
  begin
    Http('GET', '/');
    Assert.AreEqual(200, FCode);
    FWeb.Start('127.0.0.1', Port, '123456');
    Assert.AreEqual(Integer(Port), Integer(FWeb.Port));
  end;
end;

{ --- Bedienpult --- }

procedure TRemoteTests.PultFolgtDerAuswahl;
var
  S: TControlSurface;
  Now: UInt64;
  B: TBytes;
begin
  Add('Generic_RGBScheinwerfer', 2);
  Add('Ignition_Parsifal500', 1);
  S := TControlSurface.Create(C, False, CaptureSend);
  try
    C.Select([C.Engine.Project.Fixtures[0].Id, C.Engine.Project.Fixtures[1].Id]);
    S.Changed;
    Assert.AreEqual('Dimmer', S.StripTitle(0));
    Assert.AreEqual('Rot', S.StripTitle(1));
    S.Receive([$E1, $7F, $7F]);
    Assert.AreEqual(1.0, Value(0, 'r'), 0.001);
    Assert.AreEqual(1.0, Value(1, 'r'), 0.001);
    Now := GetTickCount64 + 1000;
    S.Tick(Now);
    B := Sent([$E1]);
    Assert.AreEqual(3, Integer(Length(B)));
    Assert.AreEqual(16383, Integer(B[1] + B[2] shl 7), 'Motorregler zeigt den Wert');
    B := Sent([$F0, 0, 0, $66, $14, $12, 7]);
    Assert.AreEqual('Rot    ', TEncoding.ASCII.GetString(Copy(B, 7, 7)));
    B := Sent([$F0, 0, 0, $66, $14, $12, 63]);
    Assert.AreEqual('100 %  ', TEncoding.ASCII.GetString(Copy(B, 7, 7)));
    // Nur Änderungen werden gesendet
    FSent.Clear;
    S.Tick(Now + 1);
    Assert.IsTrue(FSent.Count < 5);
    // Feineinstellung und Loslassen am Drehknopf
    S.Receive([$B0, 17, $41]);
    Assert.AreEqual(254 / 255, Value(0, 'r'), 0.001);
    S.Receive([$90, 33, 127]);
    Assert.IsFalse(C.IsDirect(C.Engine.Project.Fixtures[0].Id, 'r'));
    // Andere Auswahl, andere Regler
    C.Select([C.Engine.Project.Fixtures[2].Id]);
    S.Changed;
    Assert.AreEqual('Pan', S.StripTitle(1));
    S.Receive([$B0, 60, 1]); // Jogwheel: schon beim letzten Gerät
    Assert.IsTrue(C.IsSelected(C.Engine.Project.Fixtures[2].Id));
    S.Receive([$B0, 60, $41]);
    Assert.IsTrue(C.IsSelected(C.Engine.Project.Fixtures[1].Id));
    S.Receive([$E8, 0, 64]);
    Assert.AreEqual(0.5, Double(C.Engine.Kernel.GrandMaster), 0.01);
    Assert.AreEqual('Aeusser', ShortText('Äußere', 7));
    Assert.AreEqual('Schei12', ShortText('Scheinwerfer 12', 7));
  finally
    S.Free;
  end;
end;

procedure TRemoteTests.PultAuswahlplaetze;
var
  S: TControlSurface;
  D: TDeviceControl;
  I, Index, K: Integer;
  V: Double;
begin
  Add('Ignition_Parsifal500', 1);
  C.SelectAll;
  S := TControlSurface.Create(C, True, CaptureSend);
  try
    Index := -1;
    I := 0;
    for D in TController.DeviceControls(C.Engine.Project.Fixtures[0].FixtureType) do
    begin
      if (Index < 0) and (Length(D.Tiles) > 3) then
      begin
        Index := I;
        S.First := I;
        // Jeder Platz ist mit dem Regler erreichbar
        for K := 0 to High(D.Tiles) do
        begin
          V := (K + 0.5) / Length(D.Tiles) * 16343;
          S.Receive([$E0, Round(V) and 127, Round(V) shr 7]);
          Assert.IsTrue(D.Tiles[K].Contains(Value(0, D.Attribute)), D.Tiles[K].Title);
        end;
        // Der Drehknopf geht Platz für Platz zurück
        for K := High(D.Tiles) - 1 downto 0 do
        begin
          S.Receive([$B0, 16, $45]);
          Assert.IsTrue(D.Tiles[K].Contains(Value(0, D.Attribute)), 'Drehknopf ' + D.Tiles[K].Title);
        end;
      end;
      Inc(I);
    end;
    Assert.IsTrue(Index >= 0, 'Farb- oder Goborad vorhanden');
  finally
    S.Free;
  end;
end;

procedure TRemoteTests.PultTasteHaltenKehrtZurueck;
var
  S: TControlSurface;
begin
  Add('Generic_RGBScheinwerfer', 1);
  C.SelectAll;
  S := TControlSurface.Create(C, True, CaptureSend);
  try
    S.Receive([$90, 1, 127]); // REC im zweiten Zug: Rot 100 %
    Assert.AreEqual(1.0, Value(0, 'r'), 0.001);
    S.Receive([$90, 1, 0]);
    Assert.IsFalse(C.IsDirect(C.Engine.Project.Fixtures[0].Id, 'r'));
    C.SetAttribute('r', 0.4);
    Run(25);
    S.Receive([$90, 17, 127]); // MUTE: 33 %
    Assert.AreEqual(0.33, Value(0, 'r'), 0.001);
    S.Receive([$90, 17, 0]);
    Assert.AreEqual(0.4, Value(0, 'r'), 0.001);
    // Verbindungsabbruch bei gedrückter Taste
    S.Receive([$90, 1, 127]);
    Assert.AreEqual(1.0, Value(0, 'r'), 0.001);
    S.ReleaseAll;
    Assert.AreEqual(0.4, Value(0, 'r'), 0.001);
  finally
    S.Free;
  end;
end;

procedure TRemoteTests.PultBetriebsarten;
var
  S: TControlSurface;
  Id: string;
  Unused: Integer;
begin
  Add('Generic_RGBScheinwerfer', 10);
  Id := Scene('Rot');
  C.Select([]);
  Panel([paFlash, paFader], Id);
  if C.Engine.Project.Panels.Count > 1 then
    C.DeletePanelPage(C.Engine.Project.Panels[0].Id);
  S := TControlSurface.Create(C, True, CaptureSend);
  try
    S.Receive([$90, 42, 127, 42, 0]); // Geräte
    Assert.IsTrue(S.Mode = umFixtures);
    S.Receive([$90, 26, 127, 26, 0]);
    Assert.IsTrue(C.IsSelected(C.Engine.Project.Fixtures[2].Id));
    S.Receive([$90, 47, 127, 47, 0]); // acht weiter
    Assert.AreEqual(8, S.First);
    S.Receive([$E1, $7F, $7F]);
    Assert.AreEqual(1.0, Value(9, 'dimmer'), 0.001);
    S.Receive([$90, 47, 127, 47, 0]);
    Assert.AreEqual(8, S.First, 'nicht über das Ende hinaus');
    S.Receive([$90, 44, 127, 44, 0]); // Gruppen
    S.Receive([$90, 24, 127, 24, 0]);
    Assert.AreEqual(10, Integer(Length(C.SelectedFixtures)));
    S.Receive([$90, 41, 127, 41, 0]); // Szenen
    S.Receive([$90, 24, 127, 24, 0]);
    Assert.IsTrue(C.Engine.IsActive(Id));
    S.Receive([$E0, 0, 0]);
    Assert.IsFalse(C.Engine.IsActive(Id));
    S.Receive([$90, 43, 127, 43, 0]); // Kontrollpanel
    S.Receive([$90, 24, 127]);
    Assert.IsTrue(C.Engine.IsActive(Id));
    S.Receive([$90, 24, 0]);
    Assert.IsFalse(C.Engine.IsActive(Id));
    S.Receive([$90, 54, 127]); // F1
    Assert.IsTrue(C.Engine.IsActive(Id));
    S.Receive([$90, 54, 0]);
    Assert.IsFalse(C.Engine.IsActive(Id));
    S.Tick(GetTickCount64);
    Unused := 0;
    if Sent([$F0, 0, 0, $66, $58, $20]) = nil then
      Unused := 1;
    Assert.AreEqual(0, Unused, 'Beschriftung gesendet');
    Assert.AreEqual(22, Integer(Length(Sent([$F0, 0, 0, $66, $58, $20]))));
  finally
    S.Free;
  end;
end;

procedure TRemoteTests.PultMotorreglerNichtGegenFinger;
var
  S: TControlSurface;
begin
  Add('Generic_RGBScheinwerfer', 1);
  C.SelectAll;
  S := TControlSurface.Create(C, False, CaptureSend);
  try
    S.Tick(GetTickCount64 + 1000);
    FSent.Clear;
    S.Receive([$90, 104, 127]); // Finger auf Regler 1
    S.Receive([$E0, 0, 64]);
    Run(50);
    S.Tick(GetTickCount64 + 2000);
    Assert.IsNull(Pointer(Sent([$E0])));
    S.Receive([$90, 104, 0]);
    S.Tick(GetTickCount64 + 2000);
    Assert.IsNotNull(Pointer(Sent([$E0])), 'nach dem Loslassen bestätigt');
  finally
    S.Free;
  end;
end;

procedure TRemoteTests.PultZufallsbedienung;
var
  S: TControlSurface;
  I: Integer;
  Id: string;
  Now: UInt64;
begin
  RandSeed := 5;
  Add('Generic_RGBScheinwerfer', 5);
  Add('Ignition_Parsifal500', 2);
  Id := Scene('Rot');
  Panel([paToggle, paFlash, paSolo, paFader, paBlackout, paTap, paMaster], Id);
  S := TControlSurface.Create(C, True, CaptureSend);
  try
    Now := GetTickCount64;
    for I := 1 to 6000 do
    begin
      case Random(8) of
        0 .. 3: S.Receive([$90, Random(128), Random(2) * 127]);
        4: S.Receive([$B0, 16 + Random(8), Random(128)]);
        5: S.Receive([$E0 + Random(9), Random(128), Random(128)]);
        6: S.Receive([$B0, 60, Random(128)]);
      else
        S.Receive([Random(256), Random(256), Random(256)]);
      end;
      if I mod 50 = 0 then
      begin
        if Random(4) = 0 then
          S.Changed;
        Run(25);
        Inc(Now, 45);
        S.Tick(Now);
        FSent.Clear;
      end;
      if (I mod 1500 = 0) and (C.Engine.Project.Fixtures.Count > 2) then
      begin
        C.Select([C.Engine.Project.Fixtures[0].Id]);
        C.DeleteSelected; // Pult weiß davon erst nach Changed
        S.Receive([$90, 1, 127]);
        S.Changed;
      end;
    end;
    S.ReleaseAll;
    Assert.Pass;
  finally
    S.Free;
  end;
end;

procedure TRemoteTests.XTouchImNetz;
var
  X: TXctlServer;
  Sock: TSocket;
  Addr, Dest: TSockAddrIn;
  Got: TList<TBytes>;

  procedure Send(const B: TBytes);
  begin
    Winapi.Winsock2.sendto(Sock, B[0], Length(B), 0, PSockAddr(@Dest), SizeOf(Dest));
  end;

  procedure Turn(Ms: Integer);
  var
    B: TBytes;
    N: Integer;
    Start: UInt64;
    Wait: DWORD;
  begin
    Wait := 1;
    setsockopt(Sock, SOL_SOCKET, SO_RCVTIMEO, PAnsiChar(@Wait), SizeOf(Wait));
    Start := GetTickCount64;
    repeat
      Pump;
      X.Tick(GetTickCount64);
      repeat
        SetLength(B, 2048);
        N := recv(Sock, B[0], Length(B), 0);
        if N > 0 then
        begin
          SetLength(B, N);
          Got.Add(B);
        end;
      until N <= 0;
    until GetTickCount64 - Start >= UInt64(Ms);
  end;

  function Received(const Prefix: TBytes): Boolean;
  var
    B: TBytes;
  begin
    Result := False;
    for B in Got do
      Result := Result or (Length(B) >= Length(Prefix)) and CompareMem(@B[0], @Prefix[0], Length(Prefix));
  end;

begin
  Add('Generic_RGBScheinwerfer', 1);
  C.SelectAll;
  Got := TList<TBytes>.Create;
  X := TXctlServer.Create(C, Post, nil, '127.0.0.1');
  Sock := socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  try
    FillChar(Addr, SizeOf(Addr), 0);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(XctlPort);
    Dest := Addr;
    Addr.sin_addr.S_addr := inet_addr('127.0.0.2');
    Dest.sin_addr.S_addr := inet_addr('127.0.0.1');
    Assert.AreEqual(0, bind(Sock, TSockAddr(Pointer(@Addr)^), SizeOf(Addr)));
    Send([$90, 1, 127]); // ohne Vorstellung wird nichts angenommen
    Turn(50);
    Assert.AreEqual(0, X.Devices.Count);
    Send([$F0, $00, $20, $32, $58, $54, $00, $F7]);
    Turn(120);
    Assert.AreEqual(1, X.Devices.Count);
    Assert.IsTrue(X.Devices[0].Online);
    Assert.IsTrue(Received([$F0, $00, $20, $32, $58, $54, $01, $F7]), 'Antwort auf die Anfrage');
    Assert.IsTrue(Received([$F0, $00, $00, $66, $14, $00, $F7]), 'Lebenszeichen');
    Assert.IsTrue(Received([$F0, $00, $00, $66, $58, $21]), 'Beschriftung');
    Send([$E1, $7F, $7F]);
    Turn(50);
    Assert.AreEqual(1.0, Value(0, 'r'), 0.001);
    Send([$90, 2, 127]);
    Turn(50);
    Assert.AreEqual(1.0, Value(0, 'g'), 0.001);
    // Verbindung verloren: gehaltene Taste wird losgelassen
    X.Tick(GetTickCount64 + 11000);
    Assert.IsFalse(X.Devices[0].Online);
    Assert.IsFalse(C.IsDirect(C.Engine.Project.Fixtures[0].Id, 'g'));
  finally
    closesocket(Sock);
    X.Free;
    Got.Free;
  end;
end;

{ --- Stream Deck --- }

procedure TRemoteTests.StreamDeckPakete;
var
  M: TDeckModel;
  Image, All: TBytes;
  R: TArray<TBytes>;
  B: TBytes;
  I: Integer;
begin
  Assert.IsFalse(FindDeckModel($1234, M));
  SetLength(Image, 2500);
  for I := 0 to High(Image) do
    Image[I] := I mod 251;
  Assert.IsTrue(FindDeckModel($0080, M));
  R := DeckImageReports(M, 7, Image);
  Assert.AreEqual(3, Integer(Length(R)));
  All := nil;
  for I := 0 to High(R) do
  begin
    B := R[I];
    Assert.AreEqual(1024, Integer(Length(B)));
    Assert.AreEqual(2, Integer(B[0]));
    Assert.AreEqual(7, Integer(B[1]));
    Assert.AreEqual(7, Integer(B[2]));
    Assert.IsTrue((B[3] = 1) = (I = 2), 'letzter Teil');
    Assert.AreEqual(I, Integer(B[6]));
    All := All + Copy(B, 8, B[4] + B[5] shl 8);
  end;
  Assert.AreEqual(2500, Integer(Length(All)));
  Assert.IsTrue(CompareMem(@All[0], @Image[0], 2500));
  // Erstes Modell: zwei Teile, Tasten von rechts gezählt
  Assert.IsTrue(FindDeckModel($0060, M));
  R := DeckImageReports(M, 5, Image);
  Assert.AreEqual(2, Integer(Length(R)));
  Assert.AreEqual(8191, Integer(Length(R[0])));
  Assert.AreEqual(1, Integer(R[0][2]));
  Assert.AreEqual(2, Integer(R[1][2]));
  Assert.AreEqual(10, Integer(R[0][5]), 'linke Taste der zweiten Reihe');
  Assert.AreEqual(1, Integer(R[1][4]));
  FindDecks; // darf auch ohne Gerät nicht stolpern
end;

procedure TRemoteTests.StreamDeckBilddrehung;
var
  M: TDeckModel;
  Src, Dst: TBitmap;
  S: TBytesStream;
begin
  Src := TBitmap.Create;
  Dst := TBitmap.Create;
  try
    // roter Punkt oben links, grüner oben rechts
    FindDeckModel($0060, M);
    Src.PixelFormat := pf24bit;
    Src.SetSize(72, 72);
    Src.Canvas.Brush.Color := clBlack;
    Src.Canvas.FillRect(Rect(0, 0, 72, 72));
    Src.Canvas.Pixels[0, 0] := clRed;
    Src.Canvas.Pixels[71, 0] := clLime;
    S := TBytesStream.Create(EncodeDeckImage(M, Src));
    try
      Assert.AreEqual(54 + 72 * 72 * 3, Integer(S.Size), 'Größe wie vom Gerät erwartet');
      Dst.LoadFromStream(S);
    finally
      S.Free;
    end;
    Assert.AreEqual(Integer(clRed), Integer(Dst.Canvas.Pixels[71, 71]));
    Assert.AreEqual(Integer(clLime), Integer(Dst.Canvas.Pixels[0, 71]));
    FindDeckModel($0063, M);
    Src.SetSize(80, 80);
    S := TBytesStream.Create(EncodeDeckImage(M, Src));
    try
      Dst.LoadFromStream(S);
    finally
      S.Free;
    end;
    Assert.AreEqual(Integer(clRed), Integer(Dst.Canvas.Pixels[0, 0]));
    Assert.AreEqual(Integer(clLime), Integer(Dst.Canvas.Pixels[0, 71]));
  finally
    Dst.Free;
    Src.Free;
  end;
end;

procedure TRemoteTests.StreamDeckSeiten;
var
  M: TDeckModel;
  V: TDeckView;
  Id: string;
  Images: TDictionary<Integer, Integer>;
  B: TBitmap;
  I: Integer;
begin
  Add('Generic_RGBScheinwerfer', 1);
  Id := Scene('Rot');
  while C.Engine.Project.Panels.Count > 0 do
    C.DeletePanelPage(C.Engine.Project.Panels[0].Id);
  Panel([paToggle, paFlash], Id);
  FindDeckModel($0080, M);
  Images := TDictionary<Integer, Integer>.Create;
  V := TDeckView.Create(C, M);
  B := TBitmap.Create;
  try
    V.OnImage :=
      procedure(Key: Integer; Image: TBytes)
      begin
        Images.AddOrSetValue(Key, Length(Image));
      end;
    Assert.AreEqual(1, V.PageCount);
    V.Tick(1000);
    Assert.AreEqual(15, Images.Count);
    Images.Clear;
    V.Tick(1100);
    Assert.AreEqual(0, Images.Count, 'unverändert wird nichts gesendet');
    V.KeyDown(0);
    V.KeyUp(0);
    Assert.IsTrue(C.Engine.IsActive(Id));
    V.Tick(1200);
    Assert.AreEqual(2, Images.Count, 'beide Tasten zeigen den Zustand');
    V.KeyDown(0);
    V.KeyUp(0);
    V.KeyDown(1);
    Assert.IsTrue(C.Engine.IsActive(Id));
    V.ReleaseAll;
    Assert.IsFalse(C.Engine.IsActive(Id));
    V.DrawKey(0, B);
    Assert.AreEqual(72, B.Width);
    // Zweite Seite: Blättertaste unten rechts
    Panel([paBlackout], '');
    V.Changed;
    Assert.AreEqual(2, V.PageCount);
    V.KeyDown(14);
    V.KeyUp(14);
    Assert.AreEqual(1, V.Page);
    V.KeyDown(0);
    V.KeyUp(0);
    Assert.IsTrue(C.Engine.Kernel.Blackout);
    V.KeyDown(14);
    Assert.AreEqual(0, V.Page);
  finally
    B.Free;
    V.Free;
    Images.Free;
  end;
  // 15 Tasten auf einem Gerät mit sechs: je fünf und eine zum Blättern
  Panel([paTap, paTap, paTap, paTap, paTap, paTap, paTap, paTap, paTap, paTap, paTap, paTap, paTap, paTap,
    paStopAll], '');
  C.DeletePanelPage(C.Engine.Project.Panels[0].Id);
  C.DeletePanelPage(C.Engine.Project.Panels[0].Id);
  FindDeckModel($0063, M);
  V := TDeckView.Create(C, M);
  try
    Assert.AreEqual(3, V.PageCount);
    for I := 0 to 5 do
      V.KeyDown(I);
  finally
    V.Free;
  end;
end;

procedure TRemoteTests.StreamDeckRegler;
var
  M: TDeckModel;
  V: TDeckView;
  Id: string;
  T: UInt64;
  I: Integer;
begin
  Add('Generic_RGBScheinwerfer', 1);
  Id := Scene('Rot');
  while C.Engine.Project.Panels.Count > 0 do
    C.DeletePanelPage(C.Engine.Project.Panels[0].Id);
  Panel([paFader], Id);
  FindDeckModel($0080, M);
  V := TDeckView.Create(C, M);
  try
    V.KeyDown(0);
    V.KeyUp(0);
    Assert.AreEqual(1.0, C.Engine.ItemLevel(Id), 1E-6, 'kurz: an');
    V.KeyDown(0);
    T := GetTickCount64 + 1000;
    for I := 0 to 12 do
      V.Tick(T + UInt64(I) * 100); // etwa die Hälfte der Dimmzeit
    V.KeyUp(0);
    Assert.IsTrue(InRange(C.Engine.ItemLevel(Id), 0.4, 0.6), 'gehalten: gedimmt');
    V.KeyDown(0);
    V.KeyUp(0);
    Assert.IsFalse(C.Engine.IsActive(Id), 'kurz: aus');
  finally
    V.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TRemoteTests);
end.
