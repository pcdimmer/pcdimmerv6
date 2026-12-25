unit PCD.DeviceLibrary;

{ Gerätebibliothek: findet Gerätedateien im Programmordner und im
  Benutzerordner. Eine Benutzerdatei gleichen Namens ersetzt die mitgelieferte. }

interface

uses
  System.SysUtils, System.Generics.Collections, PCD.Types, PCD.FixtureType;

type
  TFixtureLibrary = class
  private
    FTypes: TObjectList<TFixtureType>;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Load(const Folders: TArray<string>; Messages: TMessageList);
    procedure Sort;
    /// Alle Wörter müssen in Hersteller, Name oder Beschreibung vorkommen
    function Search(const Text: string): TArray<TFixtureType>;
    function Find(const Key: string): TFixtureType;
    /// Eigenständige Kopie für ein Projekt
    function CreateCopy(Source: TFixtureType): TFixtureType;
    property Types: TObjectList<TFixtureType> read FTypes;
  end;

implementation

uses
  PCD.Lang, System.IOUtils, System.Generics.Defaults;

constructor TFixtureLibrary.Create;
begin
  inherited;
  FTypes := TObjectList<TFixtureType>.Create(True);
end;

destructor TFixtureLibrary.Destroy;
begin
  FTypes.Free;
  inherited;
end;

procedure TFixtureLibrary.Load(const Folders: TArray<string>; Messages: TMessageList);
var
  Folder, FileName: string;
  T, Old: TFixtureType;
begin
  FTypes.Clear;
  for Folder in Folders do
  begin
    if not TDirectory.Exists(Folder) then
      Continue;
    for FileName in TDirectory.GetFiles(Folder, '*.pcddevc') + TDirectory.GetFiles(Folder, '*' + DeviceFileExt) do
      try
        T := TFixtureType.CreateFromFile(FileName);
        for Old in FTypes do
          if SameText(Old.Key, T.Key) then
          begin
            FTypes.Remove(Old);
            Break;
          end;
        FTypes.Add(T);
      except
        on E: Exception do
          Messages.Warning(Format(Tr('Gerätedatei "%s" übersprungen: %s'),
            [ExtractFileName(FileName), E.Message]));
      end;
  end;
  Sort;
end;

procedure TFixtureLibrary.Sort;
begin
  FTypes.Sort(TComparer<TFixtureType>.Construct(
    function(const A, B: TFixtureType): Integer
    begin
      Result := CompareText(A.Vendor, B.Vendor);
      if Result = 0 then
        Result := CompareText(A.Name, B.Name);
    end));
end;

function TFixtureLibrary.Search(const Text: string): TArray<TFixtureType>;
var
  T: TFixtureType;
  Word, All: string;
  Match: Boolean;
begin
  Result := nil;
  for T in FTypes do
  begin
    All := (T.Vendor + ' ' + T.Name + ' ' + T.Description + ' ' + T.Key).ToLower;
    Match := True;
    for Word in Text.ToLower.Split([' ']) do
      Match := Match and ((Word = '') or All.Contains(Word));
    if Match then
      Result := Result + [T];
  end;
end;

function TFixtureLibrary.CreateCopy(Source: TFixtureType): TFixtureType;
begin
  Result := Source.Clone;
end;

function TFixtureLibrary.Find(const Key: string): TFixtureType;
begin
  for Result in FTypes do
    if SameText(Result.Key, Key) then
      Exit;
  Result := nil;
end;

end.
