unit PCD.Mcp;

{ Model Context Protocol (MCP): Darüber benutzen KI-Programme die Befehle aus PCD.Tools.
  Unabhängig vom Transportweg; benutzt vom Netzwerkzugang (App.Api) und von der Brücke
  für Claude Desktop (PCDimmerMcp.exe).

  Umgesetzt ist die Fassung 2026-07-28, die ohne Verbindungsaufbau auskommt. Dazu kommt
  der frühere Verbindungsaufbau (initialize): Claude Desktop spricht mit Erweiterungen,
  die ein eigenes Programm mitbringen, noch die Fassung 2025-11-25. }

interface

uses
  System.SysUtils, System.JSON;

const
  McpVersion = '2026-07-28';
  McpLegacyVersion = '2025-11-25';

type
  /// Führt einen Befehl aus und liefert JSON; bei Bedienfehlern EPCDError
  TMcpCall = reference to function(const Tool: string; Args: TJSONObject): string;
  /// Kopfzeile einer HTTP-Anfrage; nil = kein HTTP
  TMcpHeader = reference to function(const Name: string): string;

/// Beantwortet eine Nachricht. Leerer Text = keine Antwort (HTTP 202).
function McpAnswer(const Message: TBytes; const Call: TMcpCall; const Header: TMcpHeader; out HttpCode: Integer): string;
/// manifest.json der Erweiterung für Claude Desktop
function McpManifest(const Version: string): string;

implementation

uses
  System.StrUtils, System.NetEncoding, PCD.Types, PCD.Json, PCD.Tools;

const
  MetaPrefix = 'io.modelcontextprotocol/';
  LegacyVersions: array [0 .. 3] of string = (McpLegacyVersion, '2025-06-18', '2025-03-26', '2024-11-05');
  ToolsTtlMs = 3600000;

type
  EMcpError = class(Exception)
  public
    Code, Http: Integer;
    Data: TJSONObject;
    constructor Create(ACode, AHttp: Integer; const Text: string; AData: TJSONObject = nil);
  end;

constructor EMcpError.Create(ACode, AHttp: Integer; const Text: string; AData: TJSONObject);
begin
  inherited Create(Text);
  Code := ACode;
  Http := AHttp;
  Data := AData;
end;

function ServerInfo: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.PutStr('name', 'pc-dimmer');
  Result.PutStr('title', 'PC_DIMMER');
  Result.PutStr('version', '6.0.0');
end;

function ToolList: TJSONArray;
var
  T: TToolInfo;
  O, A: TJSONObject;
begin
  Result := TJSONArray.Create;
  for T in Tools do
  begin
    O := TJSONObject.Create;
    Result.AddElement(O);
    O.PutStr('name', T.Name);
    O.PutStr('title', T.Title);
    O.PutStr('description', T.Description);
    O.AddPair('inputSchema', T.InputSchema);
    A := TJSONObject.Create;
    O.AddPair('annotations', A);
    A.PutStr('title', T.Title);
    A.PutBool('readOnlyHint', T.Level = alRead);
    A.PutBool('destructiveHint', T.Destructive);
    A.PutBool('openWorldHint', False);
  end;
end;

/// Kopfzeilen dürfen Sonderzeichen als =?base64?…?= enthalten
function HeaderText(const Value: string): string;
begin
  Result := Value;
  if Value.StartsWith('=?base64?', True) and Value.EndsWith('?=') then
    try
      Result := TNetEncoding.Base64.Decode(Copy(Value, 10, Length(Value) - 11));
    except
      Result := '';
    end;
end;

function Answer(Root: TJSONObject; const Call: TMcpCall; const Header: TMcpHeader): TJSONObject;
var
  Method, Version, Text: string;
  Params, Meta, Data, C: TJSONObject;
  List: TJSONArray;
  Modern, Failed: Boolean;
  T: TToolInfo;
  Args, Empty: TJSONObject;

  procedure CheckHeader(const Name, Expected: string);
  begin
    if HeaderText(Header(Name)) <> Expected then
      raise EMcpError.Create(-32020, 400, 'Header ' + Name + ' does not match the request');
  end;

begin
  Method := Root.Str('method');
  Params := Root.Obj('params');
  Meta := nil;
  if Params <> nil then
    Meta := Params.Obj('_meta');
  Version := '';
  if Meta <> nil then
    Version := Meta.Str(MetaPrefix + 'protocolVersion');
  Modern := Version <> '';

  if not Modern and ((Method = 'server/discover') or (Assigned(Header) and (Header('MCP-Protocol-Version') = McpVersion))) then
    raise EMcpError.Create(-32602, 400, 'Missing _meta field ' + MetaPrefix + 'protocolVersion');
  if Modern then
  begin
    if Assigned(Header) then
    begin
      CheckHeader('MCP-Protocol-Version', Version);
      CheckHeader('Mcp-Method', Method);
      if Method = 'tools/call' then
        CheckHeader('Mcp-Name', Params.Str('name'));
    end;
    if Version <> McpVersion then
    begin
      Data := TJSONObject.Create;
      List := TJSONArray.Create;
      List.Add(McpVersion);
      Data.AddPair('supported', List);
      Data.PutStr('requested', Version);
      raise EMcpError.Create(-32022, 400, 'Unsupported protocol version', Data);
    end;
    if Meta.Obj(MetaPrefix + 'clientCapabilities') = nil then
      raise EMcpError.Create(-32602, 400, 'Missing _meta field ' + MetaPrefix + 'clientCapabilities');
  end;

  Result := TJSONObject.Create;
  try
    if Modern then
    begin
      Result.PutStr('resultType', 'complete');
      Data := TJSONObject.Create;
      Result.AddPair('_meta', Data);
      Data.AddPair(MetaPrefix + 'serverInfo', ServerInfo);
    end;
    if Modern and (Method = 'server/discover') then
    begin
      List := TJSONArray.Create;
      List.Add(McpVersion);
      Result.AddPair('supportedVersions', List);
      C := TJSONObject.Create;
      Result.AddPair('capabilities', C);
      C.AddPair('tools', TJSONObject.Create);
      Result.PutStr('instructions', ToolInstructions);
      Result.PutInt('ttlMs', ToolsTtlMs);
      Result.PutStr('cacheScope', 'private');
    end
    else if not Modern and (Method = 'initialize') then
    begin
      Version := '';
      if Params <> nil then
        Version := Params.Str('protocolVersion');
      Result.PutStr('protocolVersion', IfThen(MatchStr(Version, LegacyVersions), Version, McpLegacyVersion));
      C := TJSONObject.Create;
      Result.AddPair('capabilities', C);
      C.AddPair('tools', TJSONObject.Create);
      Result.AddPair('serverInfo', ServerInfo);
      Result.PutStr('instructions', ToolInstructions);
    end
    else if not Modern and (Method = 'ping') then
      // leeres Ergebnis
    else if Method = 'tools/list' then
    begin
      Result.AddPair('tools', ToolList);
      if Modern then
      begin
        Result.PutInt('ttlMs', ToolsTtlMs);
        Result.PutStr('cacheScope', 'private');
      end;
    end
    else if Method = 'tools/call' then
    begin
      if (Params = nil) or not FindTool(Params.Str('name'), T) then
        raise EMcpError.Create(-32602, 400, 'Unknown tool');
      Empty := TJSONObject.Create;
      try
        Args := Params.Obj('arguments');
        if Args = nil then
          Args := Empty;
        Failed := False;
        try
          Text := Call(T.Name, Args);
        except
          on E: Exception do
          begin
            // Bedienfehler liest die KI und kann es besser machen
            Text := E.Message;
            Failed := True;
          end;
        end;
      finally
        Empty.Free;
      end;
      List := TJSONArray.Create;
      Result.AddPair('content', List);
      C := TJSONObject.Create;
      List.AddElement(C);
      C.PutStr('type', 'text');
      C.PutStr('text', Text);
      Result.PutBool('isError', Failed);
    end
    else
      raise EMcpError.Create(-32601, 404, 'Method not found: ' + Method);
  except
    Result.Free;
    raise;
  end;
end;

function McpAnswer(const Message: TBytes; const Call: TMcpCall; const Header: TMcpHeader; out HttpCode: Integer): string;
var
  Root: TJSONValue;
  Reply, Error: TJSONObject;
  Id: TJSONValue;
begin
  HttpCode := 200;
  Root := nil;
  Reply := TJSONObject.Create;
  try
    Reply.PutStr('jsonrpc', '2.0');
    try
      try
        Root := ParseJson(Message);
      except
        on E: Exception do
          raise EMcpError.Create(-32700, 400, 'Parse error');
      end;
      if not(Root is TJSONObject) or (TJSONObject(Root).Str('jsonrpc') <> '2.0') then
        raise EMcpError.Create(-32600, 400, 'Invalid request');
      Id := TJSONObject(Root).GetValue('id');
      if (Id = nil) or (TJSONObject(Root).Str('method') = '') then
      begin
        HttpCode := 202; // Benachrichtigung oder Antwort: nichts zu tun
        Exit('');
      end;
      Reply.AddPair('id', Id.Clone as TJSONValue);
      Reply.AddPair('result', Answer(TJSONObject(Root), Call, Header));
    except
      on E: EMcpError do
      begin
        HttpCode := E.Http;
        if Reply.GetValue('id') = nil then
          Reply.AddPair('id', TJSONNull.Create);
        Error := TJSONObject.Create;
        Reply.AddPair('error', Error);
        Error.PutInt('code', E.Code);
        Error.PutStr('message', E.Message);
        if E.Data <> nil then
          Error.AddPair('data', E.Data);
      end;
    end;
    Result := Reply.ToJSON;
  finally
    Reply.Free;
    Root.Free;
  end;
end;

function McpManifest(const Version: string): string;
var
  O, S, C: TJSONObject;
  A: TJSONArray;
  T: TToolInfo;
begin
  O := TJSONObject.Create;
  try
    O.PutStr('manifest_version', '0.3');
    O.PutStr('name', 'pc-dimmer');
    O.PutStr('display_name', 'PC_DIMMER');
    O.PutStr('version', Version);
    O.PutStr('description', 'Bühnenlicht mit eigenen Worten beschreiben: Szenen, Effekte und Abläufe in PC_DIMMER 6 anlegen und bedienen.');
    S := TJSONObject.Create;
    O.AddPair('author', S);
    S.PutStr('name', 'PC_DIMMER');
    O.PutStr('icon', 'icon.png');
    O.PutStr('license', 'GPL');
    S := TJSONObject.Create;
    O.AddPair('server', S);
    S.PutStr('type', 'binary');
    S.PutStr('entry_point', 'server/PCDimmerMcp.exe');
    C := TJSONObject.Create;
    S.AddPair('mcp_config', C);
    C.PutStr('command', '${__dirname}/server/PCDimmerMcp.exe');
    C.AddPair('args', TJSONArray.Create);
    A := TJSONArray.Create;
    O.AddPair('tools', A);
    for T in Tools do
    begin
      C := TJSONObject.Create;
      A.AddElement(C);
      C.PutStr('name', T.Name);
      C.PutStr('description', T.Title);
    end;
    S := TJSONObject.Create;
    O.AddPair('compatibility', S);
    A := TJSONArray.Create;
    A.Add('win32');
    S.AddPair('platforms', A);
    Result := TEncoding.UTF8.GetString(JsonToBytes(O));
  finally
    O.Free;
  end;
end;

end.
