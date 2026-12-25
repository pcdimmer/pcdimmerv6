unit PCD.Xml;

{ Kleiner, fehlertoleranter XML-Leser für die alten Gerätedateien (.pcddevc).
  Viele dieser Dateien sind formal ungültig (fehlende Leerzeichen zwischen
  Attributen, "<" im Skriptteil) und werden von Standard-Parsern abgelehnt. }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections;

type
  TXmlNode = class
  private
    FName: string;
    FText: string;
    FAttributes: TDictionary<string, string>;
    FChildren: TObjectList<TXmlNode>;
  public
    constructor Create(const AName: string);
    destructor Destroy; override;
    /// Erstes Kind mit diesem Namen oder nil
    function Child(const AName: string): TXmlNode;
    function HasAttr(const AName: string): Boolean;
    function Attr(const AName: string; const Default: string = ''): string;
    function AttrInt(const AName: string; Default: Integer): Integer;
    function ChildText(const AName: string): string;
    property Name: string read FName;
    property Text: string read FText write FText;
    property Children: TObjectList<TXmlNode> read FChildren;
  end;

/// Der Aufrufer gibt den Wurzelknoten frei. Elemente aus RawElements werden bis
/// zum schließenden Tag als reiner Text gelesen.
function ParseXml(const Source: string; const RawElements: array of string): TXmlNode;

/// Dekodiert nach BOM bzw. encoding-Angabe; ohne Angabe UTF-8, falls gültig
function DecodeXmlBytes(const Bytes: TBytes): string;

implementation

uses
  PCD.Lang, PCD.Types;

{ TXmlNode }

constructor TXmlNode.Create(const AName: string);
begin
  inherited Create;
  FName := AName;
  FAttributes := TDictionary<string, string>.Create;
  FChildren := TObjectList<TXmlNode>.Create(True);
end;

destructor TXmlNode.Destroy;
begin
  FChildren.Free;
  FAttributes.Free;
  inherited;
end;

function TXmlNode.Child(const AName: string): TXmlNode;
begin
  for Result in FChildren do
    if SameText(Result.Name, AName) then
      Exit;
  Result := nil;
end;

function TXmlNode.HasAttr(const AName: string): Boolean;
begin
  Result := FAttributes.ContainsKey(AName.ToLower);
end;

function TXmlNode.Attr(const AName, Default: string): string;
begin
  if not FAttributes.TryGetValue(AName.ToLower, Result) then
    Result := Default;
end;

function TXmlNode.AttrInt(const AName: string; Default: Integer): Integer;
begin
  Result := StrToIntDef(Attr(AName).Trim, Default);
end;

function TXmlNode.ChildText(const AName: string): string;
var
  N: TXmlNode;
begin
  N := Child(AName);
  if N = nil then
    Result := ''
  else
    Result := N.Text.Trim;
end;

function DecodeEntities(const S: string): string;
var
  P, E, Code: Integer;
  Name, Value: string;
begin
  if Pos('&', S) = 0 then
    Exit(S);
  Result := '';
  P := 1;
  while P <= Length(S) do
  begin
    if S[P] = '&' then
    begin
      E := Pos(';', S, P);
      if (E > P) and (E - P <= 8) then
      begin
        Name := Copy(S, P + 1, E - P - 1);
        Value := '';
        if Name = 'amp' then Value := '&'
        else if Name = 'lt' then Value := '<'
        else if Name = 'gt' then Value := '>'
        else if Name = 'quot' then Value := '"'
        else if Name = 'apos' then Value := ''''
        else if Name.StartsWith('#') then
        begin
          if Name.StartsWith('#x', True) then
            Code := StrToIntDef('$' + Name.Substring(2), 0)
          else
            Code := StrToIntDef(Name.Substring(1), 0);
          if (Code > 0) and (Code <= $FFFF) then
            Value := Char(Code);
        end;
        if Value <> '' then
        begin
          Result := Result + Value;
          P := E + 1;
          Continue;
        end;
      end;
    end;
    Result := Result + S[P];
    Inc(P);
  end;
end;

function ParseXml(const Source: string; const RawElements: array of string): TXmlNode;
var
  P, L: Integer;
  Stack: TList<TXmlNode>;
  Root, Node: TXmlNode;

  function IsSpace(C: Char): Boolean;
  begin
    Result := C <= ' ';
  end;

  procedure SkipSpaces;
  begin
    while (P <= L) and IsSpace(Source[P]) do
      Inc(P);
  end;

  function ReadName: string;
  var
    S: Integer;
  begin
    S := P;
    while (P <= L) and not IsSpace(Source[P]) and
      not CharInSet(Source[P], ['=', '/', '>', '<', '"', '''']) do
      Inc(P);
    Result := Copy(Source, S, P - S);
  end;

  procedure SkipPast(const Mark: string);
  var
    E: Integer;
  begin
    E := Pos(Mark, Source, P);
    if E = 0 then
      P := L + 1
    else
      P := E + Length(Mark);
  end;

  function IsRaw(const AName: string): Boolean;
  var
    R: string;
  begin
    for R in RawElements do
      if SameText(R, AName) then
        Exit(True);
    Result := False;
  end;

  procedure ReadAttributes(N: TXmlNode; out SelfClosed: Boolean);
  var
    AName, AValue: string;
    Quote: Char;
    S: Integer;
  begin
    SelfClosed := False;
    while P <= L do
    begin
      SkipSpaces;
      if P > L then
        Exit;
      if Source[P] = '>' then
      begin
        Inc(P);
        Exit;
      end;
      if Source[P] = '/' then
      begin
        Inc(P);
        SelfClosed := (P <= L) and (Source[P] = '>');
        Continue;
      end;
      AName := ReadName;
      if AName = '' then
      begin
        Inc(P); // unerwartetes Zeichen überspringen
        Continue;
      end;
      SkipSpaces;
      AValue := '';
      if (P <= L) and (Source[P] = '=') then
      begin
        Inc(P);
        SkipSpaces;
        if (P <= L) and CharInSet(Source[P], ['"', '''']) then
        begin
          Quote := Source[P];
          Inc(P);
          S := P;
          while (P <= L) and (Source[P] <> Quote) do
            Inc(P);
          AValue := Copy(Source, S, P - S);
          Inc(P);
        end
        else
          AValue := ReadName;
      end;
      N.FAttributes.AddOrSetValue(AName.ToLower, DecodeEntities(AValue));
    end;
  end;

  procedure CloseElement(const AName: string);
  var
    I: Integer;
  begin
    for I := Stack.Count - 1 downto 0 do
      if SameText(Stack[I].Name, AName) then
      begin
        Stack.DeleteRange(I, Stack.Count - I);
        Exit;
      end;
  end;

var
  S: Integer;
  AName: string;
  SelfClosed: Boolean;
begin
  Root := nil;
  P := 1;
  L := Length(Source);
  Stack := TList<TXmlNode>.Create;
  try
    try
      while P <= L do
      begin
        if Source[P] <> '<' then
        begin
          S := P;
          while (P <= L) and (Source[P] <> '<') do
            Inc(P);
          if Stack.Count > 0 then
            Stack.Last.FText := Stack.Last.FText + DecodeEntities(Copy(Source, S, P - S));
          Continue;
        end;
        if Copy(Source, P, 4) = '<!--' then
          SkipPast('-->')
        else if Copy(Source, P, 9) = '<![CDATA[' then
        begin
          S := P + 9;
          SkipPast(']]>');
          if Stack.Count > 0 then
            Stack.Last.FText := Stack.Last.FText + Copy(Source, S, P - S - 3);
        end
        else if (Copy(Source, P, 2) = '<?') or (Copy(Source, P, 2) = '<!') then
          SkipPast('>')
        else if Copy(Source, P, 2) = '</' then
        begin
          Inc(P, 2);
          AName := ReadName;
          SkipPast('>');
          CloseElement(AName);
        end
        else
        begin
          Inc(P);
          AName := ReadName;
          if AName = '' then
            Continue;
          if (Root <> nil) and (Stack.Count = 0) then
            Break; // Inhalt hinter dem Wurzelelement ignorieren
          Node := TXmlNode.Create(AName);
          if Root = nil then
            Root := Node
          else
            Stack.Last.FChildren.Add(Node);
          ReadAttributes(Node, SelfClosed);
          if SelfClosed then
          begin
            if Node = Root then
              Break;
          end
          else if IsRaw(AName) then
          begin
            S := P;
            P := Pos('</' + AName.ToLower, Source.ToLower, S);
            if P = 0 then
              P := L + 1;
            Node.FText := Copy(Source, S, P - S);
            if P <= L then
              SkipPast('>');
          end
          else
            Stack.Add(Node);
        end;
      end;
    finally
      Stack.Free;
    end;
    if Root = nil then
      raise EPCDError.Create(Tr('Die Datei enthält kein XML.'));
  except
    Root.Free;
    raise;
  end;
  Result := Root;
end;

function DecodeXmlBytes(const Bytes: TBytes): string;
var
  Head: string;
  Enc: TEncoding;
  I: Integer;
begin
  if (Length(Bytes) >= 3) and (Bytes[0] = $EF) and (Bytes[1] = $BB) and (Bytes[2] = $BF) then
    Exit(TEncoding.UTF8.GetString(Bytes, 3, Length(Bytes) - 3));
  if (Length(Bytes) >= 2) and (Bytes[0] = $FF) and (Bytes[1] = $FE) then
    Exit(TEncoding.Unicode.GetString(Bytes, 2, Length(Bytes) - 2));

  Head := '';
  for I := 0 to High(Bytes) do
  begin
    if I >= 120 then
      Break;
    Head := Head + Char(Bytes[I]);
  end;
  Head := Head.ToLower;
  Enc := TEncoding.GetEncoding(1252);
  try
    if (Pos('iso-8859', Head) > 0) or (Pos('windows-125', Head) > 0) then
      Exit(Enc.GetString(Bytes));
    try
      Result := TEncoding.UTF8.GetString(Bytes);
      if (Result = '') and (Length(Bytes) > 0) then
        Result := Enc.GetString(Bytes);
    except
      on EEncodingError do
        Result := Enc.GetString(Bytes);
    end;
  finally
    Enc.Free;
  end;
end;

end.
