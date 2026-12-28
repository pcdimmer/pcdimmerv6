program PCDimmerMcp;

{ Brücke zwischen KI-Programmen wie Claude Desktop und PC_DIMMER 6. Das KI-Programm
  startet sie und spricht MCP über Standardein- und -ausgabe. Port und Schlüssel liest
  sie selbst aus den Einstellungen von PC_DIMMER; der Nutzer muss nichts eintragen.

    PCDimmerMcp.exe                      Brücke
    PCDimmerMcp.exe --manifest 6.0.0     manifest.json der Erweiterung ausgeben }

{$APPTYPE CONSOLE}

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.IniFiles,
  System.IOUtils,
  System.Net.HttpClient,
  System.Net.URLClient,
  PCD.Types,
  PCD.Json,
  PCD.Tools,
  PCD.Mcp;

function CallTool(const Tool: string; Args: TJSONObject): string;
const
  Hint = 'PC_DIMMER ist nicht erreichbar. Bitte den Nutzer, PC_DIMMER 6 zu starten und dort unter ' +
    'Fernbedienung > KI den Zugang einzuschalten.';
var
  Folder, Key: string;
  Port: Integer;
  Ini: TIniFile;
  H: THTTPClient;
  R: IHTTPResponse;
  S: TBytesStream;
  V: TJSONValue;
begin
  Folder := GetEnvironmentVariable('PC_DIMMER_DATA');
  if Folder = '' then
    Folder := TPath.Combine(TPath.GetHomePath, 'PC_DIMMER6');
  // Bei jedem Aufruf neu: Der Nutzer kann den Zugang zwischendurch umstellen
  Ini := TIniFile.Create(TPath.Combine(Folder, 'settings.ini'));
  try
    Port := Ini.ReadInteger('KI', 'Port', 0);
    Key := Ini.ReadString('KI', 'Schluessel', '');
    if not Ini.ReadBool('KI', 'Ein', False) or (Key = '') then
      raise EPCDError.Create(Hint);
  finally
    Ini.Free;
  end;
  S := nil;
  H := THTTPClient.Create;
  try
    H.ConnectionTimeout := 2000;
    H.ResponseTimeout := 20000;
    S := TBytesStream.Create(TEncoding.UTF8.GetBytes(Args.ToJSON));
    try
      R := H.Post(Format('http://127.0.0.1:%d/api/v1/%s', [Port, Tool]), S, nil,
        [TNetHeader.Create('Authorization', 'Bearer ' + Key), TNetHeader.Create('Content-Type', 'application/json')]);
    except
      on E: ENetException do
        raise EPCDError.Create(Hint);
    end;
    Result := R.ContentAsString(TEncoding.UTF8);
    if R.StatusCode = 200 then
      Exit;
    V := TJSONObject.ParseJSONValue(Result);
    try
      if V is TJSONObject then
        Result := TJSONObject(V).Str('error');
    finally
      V.Free;
    end;
    if Result = '' then
      Result := Hint;
    raise EPCDError.Create(Result);
  finally
    H.Free;
    S.Free;
  end;
end;

procedure WriteText(const Text: string);
var
  B: TBytes;
  Done, N: DWORD;
begin
  B := TEncoding.UTF8.GetBytes(Text);
  Done := 0;
  while Done < DWORD(Length(B)) do
  begin
    if not WriteFile(GetStdHandle(STD_OUTPUT_HANDLE), B[Done], DWORD(Length(B)) - Done, N, nil) then
      Halt(1);
    Inc(Done, N);
  end;
end;

procedure Run;
var
  Buffer, Line: TBytes;
  Part: array [0 .. 8191] of Byte;
  N: DWORD;
  Old, P, Code: Integer;
  Answer: string;
begin
  // Eine Nachricht je Zeile, bis das KI-Programm die Eingabe schließt
  while ReadFile(GetStdHandle(STD_INPUT_HANDLE), Part, SizeOf(Part), N, nil) and (N > 0) do
  begin
    Old := Length(Buffer);
    SetLength(Buffer, Old + Integer(N));
    Move(Part, Buffer[Old], N);
    P := Old;
    while P < Length(Buffer) do
    begin
      if Buffer[P] <> 10 then
      begin
        Inc(P);
        Continue;
      end;
      Line := Copy(Buffer, 0, P);
      Buffer := Copy(Buffer, P + 1, MaxInt);
      P := 0;
      if Trim(TEncoding.ANSI.GetString(Line)) = '' then
        Continue;
      Answer := McpAnswer(Line, CallTool, nil, Code);
      if Answer <> '' then
        WriteText(Answer + #10);
    end;
  end;
end;

begin
  try
    if ParamStr(1) = '--manifest' then
      WriteText(McpManifest(ParamStr(2)))
    else
      Run;
  except
    on E: Exception do
    begin
      Writeln(ErrOutput, E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
