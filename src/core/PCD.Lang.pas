unit PCD.Lang;

{ Sprachen. Im Quelltext stehen die deutschen Texte, Tr übersetzt sie beim Anzeigen
  anhand von src\lang\Texte.txt. Die Sprache wird einmal beim Programmstart gewählt
  und danach nicht mehr verändert, deshalb darf jeder Thread Tr benutzen. }

interface

type
  TLanguage = record
    Code: string; // de, en, fr
    Name: string; // in der Sprache selbst
  end;

/// Übersetzt einen deutschen Text. Leerzeichen am Rand bleiben, Unbekanntes bleibt deutsch.
function Tr(const Text: string): string;

/// Liest die Texttabelle und stellt die Sprache ein; eine unbekannte Sprache bedeutet Deutsch
procedure SetLanguage(const Code, Table: string);
/// Die Texttabelle aus den Ressourcen des Programms
function LanguageTable: string;
function LanguagesIn(const Table: string): TArray<TLanguage>;
/// Sprache der Windows-Oberfläche, wenn es sie in der Tabelle gibt, sonst Englisch
function SystemLanguage(const Table: string): string;
/// Kürzel der eingestellten Sprache
function Language: string;

implementation

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Types, System.Generics.Collections;

const
  Separator = ' | ';

var
  Texts: TDictionary<string, string>; // nil = Deutsch
  Current: string = 'de';

function Language: string;
begin
  Result := Current;
end;

function Tr(const Text: string): string;
var
  First, Last: Integer;
begin
  Result := Text;
  if (Texts = nil) or (Text = '') or Texts.TryGetValue(Text, Result) then
    Exit;
  First := 1;
  Last := Length(Text);
  while (First <= Last) and (Text[First] = ' ') do
    Inc(First);
  while (Last > First) and (Text[Last] = ' ') do
    Dec(Last);
  if Texts.TryGetValue(Copy(Text, First, Last - First + 1), Result) then
    Result := Copy(Text, 1, First - 1) + Result + Copy(Text, Last + 1, MaxInt)
  else
    Result := Text;
end;

function Lines(const Table: string): TArray<TArray<string>>;
var
  Line: string;
begin
  Result := nil;
  for Line in Table.Replace(#13, '').Split([#10]) do
    if (Line <> '') and not Line.StartsWith('#') then
      Result := Result + [Line.Split([Separator])];
end;

function LanguagesIn(const Table: string): TArray<TLanguage>;
var
  L: TArray<TArray<string>>;
  I: Integer;
begin
  Result := nil;
  L := Lines(Table);
  if Length(L) < 2 then
    Exit;
  SetLength(Result, Length(L[0]));
  for I := 0 to High(Result) do
  begin
    Result[I].Code := L[0][I].Trim;
    if I < Length(L[1]) then
      Result[I].Name := L[1][I].Trim;
  end;
end;

procedure SetLanguage(const Code, Table: string);
var
  L: TArray<TArray<string>>;
  Column, I: Integer;
begin
  FreeAndNil(Texts);
  Current := 'de';
  L := Lines(Table);
  if L = nil then
    Exit;
  Column := High(L[0]);
  while (Column > 0) and not SameText(L[0][Column].Trim, Code) do
    Dec(Column);
  if Column <= 0 then
    Exit;
  Current := L[0][Column].Trim;
  Texts := TDictionary<string, string>.Create(Length(L));
  for I := 2 to High(L) do
    if (Column < Length(L[I])) and (L[I][Column] <> '') then
      Texts.AddOrSetValue(L[I][0], L[I][Column]);
end;

function LanguageTable: string;
var
  R: TResourceStream;
  S: TStringStream;
begin
  Result := '';
  if FindResource(HInstance, 'TEXTE', RT_RCDATA) = 0 then
    Exit;
  R := TResourceStream.Create(HInstance, 'TEXTE', RT_RCDATA);
  S := TStringStream.Create('', TEncoding.UTF8);
  try
    S.CopyFrom(R, 0);
    Result := S.DataString.TrimLeft([#$FEFF]);
  finally
    S.Free;
    R.Free;
  end;
end;

function SystemLanguage(const Table: string): string;
var
  Name: array [0 .. LOCALE_NAME_MAX_LENGTH] of Char;
  L: TLanguage;
begin
  Result := 'en';
  if LCIDToLocaleName(GetUserDefaultUILanguage, Name, Length(Name), 0) > 0 then
    for L in LanguagesIn(Table) do
      if string(Name).ToLower.StartsWith(L.Code) then
        Exit(L.Code);
end;

initialization

finalization
  Texts.Free;

end.
