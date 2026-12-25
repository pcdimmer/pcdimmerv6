program CleanDevices;

{ Entfernt aus alten Gerätedateien (.pcddevc) alles, was PC_DIMMER 6 nicht liest: Fensteraufbau,
  Skript und wirkungslose Angaben. Geschrieben wird nur, wenn danach genau dasselbe Gerät
  herauskommt.  Aufruf: CleanDevices <Ordner> [-write]   ohne -write nur prüfen }

{$APPTYPE CONSOLE}

uses
  System.SysUtils, System.Classes, System.IOUtils, PCD.Types, PCD.Json, PCD.Xml, PCD.FixtureType;

const
  Rotation = 'ChannelName LeftMinValue LeftMaxValue OffValue RightMinValue RightMaxValue';
  // Name des Elements und die Angaben, die Version 6 daraus liest
  Settings: array [0 .. 9, 0 .. 1] of string = (('matrix', 'xcount ycount ordertype'),
    ('shutter', 'ChannelName OpenValue CloseValue'), ('strobe', 'ChannelName OffValue MinValue MaxValue'),
    ('dimmer', 'OffValue MaxValue'), ('gobo1rot', Rotation), ('gobo2rot', Rotation), ('prismarot', Rotation),
    ('prisma', 'SingleValue TripleValue'), ('iris', 'OpenValue CloseValue'), ('', ''));
  Lists: array [0 .. 3] of string = ('colors', 'colors2', 'gobos', 'gobos2');

var
  FileName, Before: string;
  Good: Integer = 0;
  Bad: Integer = 0;
  OldSize, NewSize: Int64;

function Quote(const S: string): string;
begin
  Result := S.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;').Replace('"', '&quot;');
end;

function Attributes(N: TXmlNode; const Names: string): string;
var
  A: string;
begin
  Result := '';
  for A in Names.Split([' ']) do
    if N.HasAttr(A) then
      Result := Result + Format(' %s="%s"', [A, Quote(N.Attr(A))]);
end;

/// Bilder tragen keine Größe mehr im Namen. Einige Gobos hießen "x - Kopie.png",
/// mitgeliefert ist nur "x.png".
function Picture(const Name: string): string;
begin
  Result := ImageName(Name).Replace(' - Kopie.png', '.png', [rfIgnoreCase]);
end;

function Describe(const Data: TBytes; const Key: string): string;
var
  T: TFixtureType;
  C: TFixtureChannel;
  I: Integer;
begin
  T := TFixtureType.Create;
  try
    T.LoadFromPcddevc(Data, Key);
    for C in T.Channels do
      for I := 0 to High(C.Ranges) do
        C.Ranges[I].Image := Picture(C.Ranges[I].Image);
    with T.ToJson do
      try
        Result := ToString;
      finally
        Free;
      end;
  finally
    T.Free;
  end;
end;

function Join(const Parts: TArray<string>): TBytes;
begin
  Result := TEncoding.UTF8.GetBytes(string.Join(#13#10, Parts) + #13#10'</device>'#13#10);
end;

procedure Clean(const FileName: string);
var
  Data, Clean: TBytes;
  Root, N, Item: TXmlNode;
  Parts, Fewer: TArray<string>;
  Key, S, L, A: string;
  I, First: Integer;
begin
  Data := TFile.ReadAllBytes(FileName);
  Key := TPath.GetFileNameWithoutExtension(FileName);
  Before := Describe(Data, Key);
  Root := ParseXml(DecodeXmlBytes(Data), ['code']);
  try
    Parts := ['<?xml version="1.0" encoding="UTF-8"?>', Format('<device image="%s">', [Quote(ImageName(Root.Attr('image')))])];
    N := Root.Child('information');
    S := ' <information>';
    if N <> nil then
      for A in ['name', 'vendor', 'author', 'description'] do
        if N.ChildText(A) <> '' then
          S := S + Format(#13#10'  <%s>%s</%0:s>', [A, Quote(N.ChildText(A))]);
    Parts := Parts + [S + #13#10' </information>'];
    S := ' <channels>';
    for Item in Root.Child('channels').Children do
      if SameText(Item.Name, 'function') then
        S := S + #13#10'  <function' + Attributes(Item, 'channel type name minvalue maxvalue fade') + '/>';
    Parts := Parts + [S + #13#10' </channels>'];
    First := Length(Parts);

    // Ab hier fällt alles wieder weg, was am Gerät nichts ändert
    N := Root.Child('initvalues');
    if N <> nil then
    begin
      S := '';
      for I := 0 to UniverseSize - 1 do
        if N.AttrInt('ch' + I.ToString, N.AttrInt(I.ToString, -1)) >= 0 then
          S := S + Format(' ch%d="%d"', [I, N.AttrInt('ch' + I.ToString, N.AttrInt(I.ToString, -1))]);
      Parts := Parts + [' <initvalues' + S + '/>'];
    end;
    for I := 0 to High(Settings) do
    begin
      N := Root.Child(Settings[I, 0]);
      if N <> nil then
        Parts := Parts + [' <' + Settings[I, 0] + Attributes(N, Settings[I, 1]) + '/>'];
    end;
    for L in Lists do
    begin
      N := Root.Child(L);
      if N = nil then
        Continue;
      S := ' <' + L + '>';
      for Item in N.Children do
      begin
        S := S + #13#10'  <item' + Attributes(Item, 'name value valueend r g b');
        if Item.Attr('filename') <> '' then
          S := S + Format(' filename="%s"', [Quote(Picture(Item.Attr('filename')))]);
        S := S + '/>';
      end;
      Parts := Parts + [S + #13#10' </' + L + '>'];
    end;
  finally
    Root.Free;
  end;
  if Describe(Join(Parts), Key) <> Before then
    raise Exception.Create('Das Gerät wäre danach nicht mehr dasselbe');
  for I := High(Parts) downto First do
  begin
    Fewer := Copy(Parts);
    Delete(Fewer, I, 1);
    if Describe(Join(Fewer), Key) = Before then
      Parts := Fewer;
  end;
  Clean := Join(Parts);
  Inc(OldSize, Length(Data));
  Inc(NewSize, Length(Clean));
  if FindCmdLineSwitch('write') then
    TFile.WriteAllBytes(FileName, Clean);
end;

begin
  for FileName in TDirectory.GetFiles(ParamStr(1), '*.pcddevc') do
    try
      Clean(FileName);
      Inc(Good);
    except
      on E: Exception do
      begin
        Writeln(ExtractFileName(FileName), ': ', E.Message);
        Inc(Bad);
      end;
    end;
  Writeln(Good, ' Dateien in Ordnung, ', Bad, ' nicht möglich; ', OldSize div 1024, ' KB -> ', NewSize div 1024, ' KB');
  ExitCode := Ord(Bad > 0);
end.
