unit App.Surface;

{ Bedienpult mit acht Reglerzügen: Behringer X-Touch über Netzwerk (Xctl) oder als
  Mackie Control über USB-MIDI, ebenso andere Pulte mit Mackie-Protokoll.

  Die Belegung folgt von selbst der Auswahl auf der Bühne. Betriebsarten (Tasten
  "Encoder Assign"):
    TRACK   Auswahl: je Zug eine Eigenschaft der ausgewählten Geräte
    PAN     Geräte: je Zug der Dimmer eines Geräts
    EQ      Gruppen: je Zug der Dimmer einer Gruppe
    SEND    Szenen und Abläufe: je Zug ein Element mit Helligkeit
    PLUG-IN Kontrollpanel: je Zug eine Taste oder ein Regler }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Generics.Collections, PCD.Types, PCD.Items, PCD.Project,
  PCD.FixtureType, App.Controller;

type
  TSurfaceMode = (umSelection, umFixtures, umGroups, umItems, umPanel);
  TSurfaceSend = reference to procedure(const Data: TBytes);
  TSurfaceNote = procedure(Note: Integer; Pressed: Boolean) of object;

  TControlSurface = class
  private type
    TStripKind = (stEmpty, stAttribute, stItem, stButton);
    TStrip = record
      Kind: TStripKind;
      Title: string;
      FixtureIds: TArray<string>;
      Control: TDeviceControl;
      ItemId, GroupId: string;
      Button: TPanelButton;
      Color: Byte; // 0 schwarz, 1 rot, 2 grün, 3 gelb, 4 blau, 5 pink, 6 cyan, 7 weiß
    end;
    THold = record
      Active, WasDirect: Boolean;
      Strip: TStrip;
      Value: Double;
    end;
  private
    FController: TController;
    FXctl: Boolean;
    FSend: TSurfaceSend;
    FMode: TSurfaceMode;
    FFirst: Integer;
    FStrips: TArray<TStrip>;
    FDirty: Boolean;
    FSent: TDictionary<string, TBytes>;
    FTouched: array [0 .. 8] of Boolean;
    FMovedAt: array [0 .. 8] of UInt64;
    FLastValue: array [0 .. 7] of Double;
    FLastValueAt: array [0 .. 7] of UInt64;
    FLastTile: array [0 .. 7] of Integer; // Platz nach dem letzten Drehschritt
    FLastTileAt: array [0 .. 7] of UInt64;
    FHolds: array [0 .. 31] of THold;
    FPressed: array [0 .. 127] of Boolean;
    FFunctionKeys: array [0 .. 7] of TPanelButton;
    FNextMeter, FNextRefresh: UInt64;
    FOnUnused: TSurfaceNote;
    procedure BuildStrips;
    function StripAt(Index: Integer): TStrip;
    function StripValue(const S: TStrip): Double;
    function StripText(const S: TStrip; Value: Double): string;
    procedure SetStrip(Index: Integer; Value: Double);
    procedure MoveStrip(const S: TStrip; Value: Double);
    procedure ReleaseStrip(const S: TStrip);
    procedure TurnStrip(Index, Steps: Integer);
    procedure Hold(Slot: Integer; const S: TStrip; Pressed: Boolean; Level: Double);
    procedure SelectStrip(Index: Integer; Pressed: Boolean);
    procedure Button(Note: Integer; Pressed: Boolean);
    procedure SelectNext(Steps: Integer);
    procedure SetMode(Value: TSurfaceMode);
    procedure SetFirst(Value: Integer);
    procedure SendChanged(const Key: string; const Data: TBytes);
    /// Tasten- und Reglerwerte als Paare; Xctl fasst sie zusammen
    procedure SendPairs(Status: Byte; const Pairs: TArray<Byte>);
    function PanelKeys: TArray<TPanelButton>;
  public
    constructor Create(AController: TController; Xctl: Boolean; const Send: TSurfaceSend);
    destructor Destroy; override;
    /// Eine Nachricht vom Pult (Hauptthread)
    procedure Receive(const Data: TBytes);
    /// Etwa alle 40 ms aufrufen: sendet, was sich geändert hat
    procedure Tick(Now: UInt64);
    /// Projekt oder Auswahl geändert
    procedure Changed;
    /// Alles neu übertragen, zum Beispiel nach dem Einschalten
    procedure Refresh;
    /// Lässt gehaltene Tasten los (Verbindung verloren)
    procedure ReleaseAll;
    function StripTitle(Index: Integer): string;
    property Mode: TSurfaceMode read FMode write SetMode;
    property First: Integer read FFirst write SetFirst;
    /// Tasten ohne feste Aufgabe
    property OnUnused: TSurfaceNote read FOnUnused write FOnUnused;
  end;

/// Cueliste für GO-Tasten: die laufende, sonst die erste
function MainCueList(Controller: TController): string;
/// Text ohne Umlaute, höchstens Len Zeichen; eine Nummer am Ende bleibt erhalten
function ShortText(const Text: string; Len: Integer): string;

implementation

uses
  PCD.Lang, System.Math, System.Character, PCD.Kernel, PCD.Color;

const
  SurfaceMax = 16383;
  NoteAssign: array [TSurfaceMode] of Integer = (40, 42, 44, 41, 43);
  ModeLetters: array [TSurfaceMode] of string = ('AU', 'GE', 'GR', 'AB', 'PA');
  NoteBankLeft = 46;
  NoteBankRight = 47;
  NoteLeft = 48;
  NoteRight = 49;
  NoteGlobal = 51;
  NoteF1 = 54;
  NoteCancel = 82;
  NoteUndo = 81;
  NoteClick = 89;
  NoteRewind = 91;
  NoteStop = 93;
  NotePlay = 94;
  HoldLevels: array [0 .. 3] of Double = (1, 0.66, 0.33, 0);

function MainCueList(Controller: TController): string;
var
  Item: TShowItem;
begin
  Result := '';
  for Item in Controller.Engine.Project.Flows do
    if Item.Kind = ikCueList then
    begin
      if Controller.Engine.CueIndex(Item.Id) >= 0 then
        Exit(Item.Id);
      if Result = '' then
        Result := Item.Id;
    end;
end;

function ShortText(const Text: string; Len: Integer): string;
const
  Accents = 'àâçèéêëîïôùûÀÂÇÈÉÊËÎÔÛ';
  PlainLetters = 'aaceeeeiiouuAACEEEEIOU';
var
  I: Integer;
  C: Char;
  Digits: string;
begin
  Result := Text.Replace('ä', 'ae').Replace('ö', 'oe').Replace('ü', 'ue').Replace('Ä', 'Ae')
    .Replace('Ö', 'Oe').Replace('Ü', 'Ue').Replace('ß', 'ss').Replace('œ', 'oe').Replace(#160, ' ');
  for I := 1 to Length(Accents) do
    Result := Result.Replace(Accents[I], PlainLetters[I]);
  for C in Result do
    if (C < ' ') or (C > '~') then
      Result := Result.Replace(C, '-');
  if Length(Result) <= Len then
    Exit;
  Result := Result.Replace(' ', '');
  if Length(Result) <= Len then
    Exit;
  Digits := '';
  while (Length(Digits) < Len - 2) and Result.Chars[Length(Result) - 1 - Length(Digits)].IsDigit do
    Digits := Result.Chars[Length(Result) - 1 - Length(Digits)] + Digits;
  Result := Result.Substring(0, Len - Length(Digits)) + Digits;
end;

function NearestColor(Color: Integer): Byte;
var
  C: TRGB;
  M: Single;
begin
  C := TRGB.FromInt(Color);
  M := Max(C.R, Max(C.G, C.B)) * 0.5;
  if M < 0.02 then
    Exit(7); // Schwarz wäre am Display unlesbar
  Result := Ord(C.R > M) + 2 * Ord(C.G > M) + 4 * Ord(C.B > M);
end;

constructor TControlSurface.Create(AController: TController; Xctl: Boolean; const Send: TSurfaceSend);
begin
  inherited Create;
  FController := AController;
  FXctl := Xctl;
  FSend := Send;
  FSent := TDictionary<string, TBytes>.Create;
  FDirty := True;
end;

destructor TControlSurface.Destroy;
begin
  FSent.Free;
  inherited;
end;

procedure TControlSurface.Changed;
begin
  FillChar(FLastValueAt, SizeOf(FLastValueAt), 0);
  FillChar(FLastTileAt, SizeOf(FLastTileAt), 0);
  FDirty := True;
end;

procedure TControlSurface.Refresh;
begin
  FSent.Clear;
end;

procedure TControlSurface.ReleaseAll;
var
  I: Integer;
begin
  for I := 0 to High(FPressed) do
    if FPressed[I] then
      Button(I, False);
  FillChar(FTouched, SizeOf(FTouched), 0);
end;

{ --- Belegung --- }

function TControlSurface.PanelKeys: TArray<TPanelButton>;
var
  P: TPanelPage;
  R, C, I: Integer;
begin
  Result := nil;
  if FController.Engine.Project.Panels.Count = 0 then
    Exit;
  P := FController.Engine.Project.Panels[0];
  for R := 0 to P.Rows - 1 do
    for C := 0 to P.Columns - 1 do
    begin
      I := P.ButtonAt(C, R);
      if I >= 0 then
        Result := Result + [P.Buttons[I]];
    end;
end;

procedure TControlSurface.BuildStrips;
var
  L: TArray<TStrip>;
  S: TStrip;

  procedure Clear(Kind: TStripKind; const Title: string; Color: Byte);
  begin
    S := Default(TStrip);
    S.Kind := Kind;
    S.Title := Title;
    S.Color := Color;
  end;

  function ColorOf(Kind: TChannelKind): Byte;
  begin
    case Kind of
      ckRed: Result := 1;
      ckGreen: Result := 2;
      ckAmber, ckYellow: Result := 3;
      ckBlue: Result := 4;
      ckUV, ckMagenta: Result := 5;
      ckCyan, ckPan, ckTilt: Result := 6;
    else
      Result := 7;
    end;
  end;

var
  F: TFixture;
  G: TFixtureGroup;
  D: TDeviceControl;
  Types: TList<TFixtureType>;
  I, K: Integer;
  Item: TShowItem;
  B: TPanelButton;
  Colors: TArray<TRGB>;
  Found: Boolean;
begin
  FDirty := False;
  L := nil;
  case FMode of
    umSelection:
      begin
        Types := TList<TFixtureType>.Create;
        try
          for F in FController.SelectedFixtures do
          begin
            // Jede Eigenschaft gilt für alle Geräte, die sie haben
            if not Types.Contains(F.FixtureType) then
            begin
              Types.Add(F.FixtureType);
              for D in TController.DeviceControls(F.FixtureType) do
              begin
                Found := False;
                for K := 0 to High(L) do
                  Found := Found or SameText(L[K].Control.Attribute, D.Attribute);
                if not Found then
                begin
                  Clear(stAttribute, D.Title, ColorOf(D.Kind));
                  S.Control := D;
                  L := L + [S];
                end;
              end;
            end;
            for I := 0 to High(L) do
              if FController.Engine.FindParams(F.Id, L[I].Control.Attribute) <> nil then
                L[I].FixtureIds := L[I].FixtureIds + [F.Id];
          end;
        finally
          Types.Free;
        end;
      end;
    umFixtures:
      for F in FController.Engine.Project.Fixtures do
      begin
        Clear(stAttribute, F.Name, 7);
        S.FixtureIds := [F.Id];
        S.Control.Attribute := 'dimmer';
        S.Control.Kind := ckDimmer;
        L := L + [S];
      end;
    umGroups:
      for G in FController.Engine.Project.Groups do
      begin
        Clear(stAttribute, G.Name, 6);
        S.GroupId := G.Id;
        S.FixtureIds := Copy(G.FixtureIds);
        S.Control.Attribute := 'dimmer';
        S.Control.Kind := ckDimmer;
        L := L + [S];
      end;
    umItems:
      for Item in FController.Engine.Project.AllItems do
      begin
        Clear(stItem, Item.Name, 7);
        Colors := FController.ItemColors(Item);
        if Colors <> nil then
          S.Color := NearestColor(Colors[0].ToInt);
        S.ItemId := Item.Id;
        L := L + [S];
      end;
    umPanel:
      for B in PanelKeys do
      begin
        Clear(stButton, FController.PanelState(B, nil).Title, 7);
        if B.Color >= 0 then
          S.Color := NearestColor(B.Color);
        S.Button := B;
        L := L + [S];
      end;
  end;
  FStrips := L;
  FFirst := EnsureRange(FFirst, 0, Max(0, Length(FStrips) - 1));
end;

function TControlSurface.StripAt(Index: Integer): TStrip;
begin
  if FDirty then
    BuildStrips;
  if InRange(FFirst + Index, 0, High(FStrips)) then
    Result := FStrips[FFirst + Index]
  else
    Result := Default(TStrip);
end;

function TControlSurface.StripTitle(Index: Integer): string;
begin
  Result := StripAt(Index).Title;
end;

procedure TControlSurface.SetMode(Value: TSurfaceMode);
begin
  ReleaseAll;
  FMode := Value;
  FFirst := 0;
  FDirty := True;
end;

procedure TControlSurface.SetFirst(Value: Integer);
begin
  if FDirty then
    BuildStrips;
  FFirst := EnsureRange(Value, 0, Max(0, Length(FStrips) - 1));
  FillChar(FLastValueAt, SizeOf(FLastValueAt), 0);
  FillChar(FLastTileAt, SizeOf(FLastTileAt), 0);
end;

{ --- Werte --- }

function TControlSurface.StripValue(const S: TStrip): Double;
var
  Id: string;
begin
  Result := 0;
  case S.Kind of
    stAttribute:
      for Id in S.FixtureIds do
      begin
        Result := FController.Engine.GetAttribute(Id, S.Control.Attribute);
        if Result >= 0 then
          Exit;
        Result := 0;
      end;
    stItem:
      if FController.Engine.IsActive(S.ItemId) then
        Result := FController.Engine.ItemLevel(S.ItemId);
    stButton:
      with FController.PanelState(S.Button, nil) do
        if S.Button.Action in FaderActions then
          Result := Value
        else
          Result := Ord(Active);
  end;
end;

/// Auswahlplätze liegen gleichmäßig auf dem Reglerweg
function TileIndex(const Tiles: TArray<TFixtureRange>; Value: Double): Integer;
var
  I: Integer;
begin
  for I := High(Tiles) downto 0 do
    if Tiles[I].Contains(Value) then
      Exit(I);
  Result := -1;
end;

function TControlSurface.StripText(const S: TStrip; Value: Double): string;
var
  I: Integer;
begin
  Result := Format('%d %%', [Round(Value * 100)]);
  case S.Kind of
    stEmpty: Result := '';
    stButton:
      if not(S.Button.Action in FaderActions) then
        if Value > 0 then
          Result := 'an'
        else
          Result := '';
    stItem:
      if not FController.Engine.IsActive(S.ItemId) then
        Result := Tr('aus');
    stAttribute:
      case S.Control.Style of
        fsTiles:
          begin
            I := TileIndex(S.Control.Tiles, Value);
            Result := '-';
            if I >= 0 then
              Result := ShortText(S.Control.Tiles[I].Title, 7);
          end;
        fsStrobe:
          if Value <= 0 then
            Result := Tr('aus');
        fsRotation:
          if Abs(Value - 0.5) <= 0.021 then
            Result := Tr('Stopp')
          else if Value < 0.5 then
            Result := Format(Tr('li %d'), [Round((0.5 - Value) * 200)])
          else
            Result := Format(Tr('re %d'), [Round((Value - 0.5) * 200)]);
      end;
  end;
end;

procedure TControlSurface.MoveStrip(const S: TStrip; Value: Double);
begin
  Value := EnsureRange(Value, 0, 1);
  case S.Kind of
    stAttribute:
      begin
        if S.Control.Style = fsTiles then
        begin
          if S.Control.Tiles = nil then
            Exit;
          Value := S.Control.Tiles[Min(High(S.Control.Tiles), Trunc(Value * Length(S.Control.Tiles)))].Middle;
        end
        else if (S.Control.Style = fsRotation) and (Abs(Value - 0.5) < 0.04) then
          Value := 0.5; // Stopp ist sonst kaum zu treffen
        FController.SetAttributeOf(FController.FixturesOf(S.FixtureIds), S.Control.Attribute, Value);
      end;
    stItem:
      if FController.Engine.Project.FindItem(S.ItemId) <> nil then
        FController.Engine.FadeItem(S.ItemId, Value);
    stButton: FController.PanelFader(S.Button, Value);
  end;
end;

procedure TControlSurface.SetStrip(Index: Integer; Value: Double);
begin
  FLastValue[Index] := Value;
  FLastValueAt[Index] := GetTickCount64;
  FLastTileAt[Index] := 0;
  MoveStrip(StripAt(Index), Value);
end;

procedure TControlSurface.ReleaseStrip(const S: TStrip);
begin
  case S.Kind of
    stAttribute:
      FController.ReleaseAttributeOf(FController.FixturesOf(S.FixtureIds), S.Control.Attribute);
    stItem: FController.Engine.StopItem(S.ItemId);
  end;
end;

procedure TControlSurface.TurnStrip(Index, Steps: Integer);
var
  S: TStrip;
  Value: Double;
  I: Integer;
begin
  S := StripAt(Index);
  if (S.Kind = stEmpty) or (Steps = 0) then
    Exit;
  if (S.Kind = stAttribute) and (S.Control.Style = fsTiles) then
  begin
    if S.Control.Tiles = nil then
      Exit;
    // Schnelles Drehen soll nicht über Plätze hinwegspringen
    I := TileIndex(S.Control.Tiles, StripValue(S));
    if GetTickCount64 - FLastTileAt[Index] < 150 then
      I := FLastTile[Index];
    I := EnsureRange(I + Sign(Steps), 0, High(S.Control.Tiles));
    MoveStrip(S, (I + 0.5) / Length(S.Control.Tiles));
    FLastTile[Index] := I;
    FLastTileAt[Index] := GetTickCount64;
    Exit;
  end;
  // Der Kern übernimmt Werte erst mit dem nächsten Takt
  Value := StripValue(S);
  if GetTickCount64 - FLastValueAt[Index] < 150 then
    Value := FLastValue[Index];
  if (S.Kind = stAttribute) and (S.Control.Kind in [ckPan, ckTilt]) then
    Value := Value + Steps / 1000
  else if (S.Kind = stAttribute) and (S.Control.Style = fsRotation) then
    // am Stopp vorbeikommen, obwohl er einrastet
    Value := IfThen(Abs(Value - 0.5) < 0.04, 0.5 + Sign(Steps) * 0.045, Value + Steps / 255)
  else
    Value := Value + Steps / 255;
  SetStrip(Index, EnsureRange(Value, 0, 1));
end;

/// Solange gedrückt gilt Level, danach wieder der alte Zustand
procedure TControlSurface.Hold(Slot: Integer; const S: TStrip; Pressed: Boolean; Level: Double);
begin
  if Pressed then
  begin
    if S.Kind in [stEmpty, stButton] then
      Exit;
    if FHolds[Slot].Active then
      Exit;
    FHolds[Slot].Active := True;
    FHolds[Slot].Strip := S;
    FHolds[Slot].Value := StripValue(S);
    if S.Kind = stItem then
      FHolds[Slot].WasDirect := FController.Engine.IsActive(S.ItemId)
    else
      FHolds[Slot].WasDirect := (S.FixtureIds <> nil) and
        FController.IsDirect(S.FixtureIds[0], S.Control.Attribute);
    MoveStrip(S, Level);
  end
  else if FHolds[Slot].Active then
  begin
    FHolds[Slot].Active := False;
    if not FHolds[Slot].WasDirect then
    begin
      if FHolds[Slot].Strip.Kind = stItem then
        FController.Engine.StopItem(FHolds[Slot].Strip.ItemId, 0)
      else
        ReleaseStrip(FHolds[Slot].Strip);
    end
    else if (FHolds[Slot].Strip.Kind = stAttribute) and (FHolds[Slot].Strip.Control.Style = fsTiles) then
      // hier ist der gemerkte Wert schon der Kanalwert
      with FHolds[Slot].Strip do
        FController.SetAttributeOf(FController.FixturesOf(FixtureIds), Control.Attribute, FHolds[Slot].Value)
    else
      MoveStrip(FHolds[Slot].Strip, FHolds[Slot].Value);
  end;
end;

procedure TControlSurface.SelectStrip(Index: Integer; Pressed: Boolean);
var
  S: TStrip;
  F: TFixture;
  Ids: TArray<string>;
  Had: Boolean;
begin
  S := StripAt(Index);
  case FMode of
    umSelection: Hold(24 + Index, S, Pressed, HoldLevels[3]);
    umFixtures:
      if Pressed and (S.FixtureIds <> nil) then
      begin
        Had := False;
        Ids := nil;
        for F in FController.SelectedFixtures do
          if F.Id = S.FixtureIds[0] then
            Had := True
          else
            Ids := Ids + [F.Id];
        if not Had then
          Ids := Ids + [S.FixtureIds[0]];
        FController.Select(Ids);
      end;
    umGroups:
      if Pressed and (S.Kind <> stEmpty) then
        FController.Select(S.FixtureIds);
    umItems:
      if Pressed and (FController.Engine.Project.FindItem(S.ItemId) <> nil) then
        FController.Engine.ToggleItem(S.ItemId);
    umPanel:
      if Pressed then
      begin
        if S.Kind = stEmpty then
          Exit;
        FHolds[24 + Index].Active := True;
        FHolds[24 + Index].Strip := S;
        FController.PanelPress(S.Button);
      end
      else if FHolds[24 + Index].Active then
      begin
        FHolds[24 + Index].Active := False;
        FController.PanelRelease(FHolds[24 + Index].Strip.Button);
      end;
  end;
end;

procedure TControlSurface.SelectNext(Steps: Integer);
var
  L: TArray<TFixture>;
  I, Count: Integer;
begin
  Count := FController.Engine.Project.Fixtures.Count;
  if (Count = 0) or (Steps = 0) then
    Exit;
  L := FController.SelectedFixtures;
  I := -1;
  if L <> nil then
    I := FController.Engine.Project.Fixtures.IndexOf(L[High(L)])
  else if Steps < 0 then
    I := Count;
  I := EnsureRange(I + Sign(Steps), 0, Count - 1);
  FController.Select([FController.Engine.Project.Fixtures[I].Id]);
end;

{ --- Empfang --- }

procedure TControlSurface.Button(Note: Integer; Pressed: Boolean);
var
  M: TSurfaceMode;
  Keys: TArray<TPanelButton>;
  Id: string;
begin
  if FPressed[Note] = Pressed then
    Exit;
  FPressed[Note] := Pressed;
  case Note of
    0 .. 23: Hold(Note, StripAt(Note mod 8), Pressed, HoldLevels[Note div 8]);
    24 .. 31: SelectStrip(Note - 24, Pressed);
    32 .. 39:
      if Pressed then
        ReleaseStrip(StripAt(Note - 32));
    NoteF1 .. NoteF1 + 7:
      if Pressed then
      begin
        Keys := PanelKeys;
        if Note - NoteF1 > High(Keys) then
        begin
          FPressed[Note] := False;
          Exit;
        end;
        FFunctionKeys[Note - NoteF1] := Keys[Note - NoteF1];
        FController.PanelPress(Keys[Note - NoteF1]);
      end
      else
        FController.PanelRelease(FFunctionKeys[Note - NoteF1]);
    NoteBankLeft: if Pressed then First := FFirst - 8;
    NoteBankRight: if Pressed and (FFirst + 8 < Length(FStrips)) then First := FFirst + 8;
    NoteLeft: if Pressed then First := FFirst - 1;
    NoteRight: if Pressed then First := FFirst + 1;
    NoteGlobal: if Pressed then FController.SelectAll;
    NoteUndo: if Pressed then FController.Undo;
    NoteCancel: if Pressed then FController.ClearDirect;
    NoteClick: if Pressed then FController.Engine.Tap;
    NoteStop: if Pressed then FController.Engine.StopAll(1000);
    NotePlay, NoteRewind:
      if Pressed then
      begin
        Id := MainCueList(FController);
        if Id <> '' then
          if Note = NotePlay then
            FController.Engine.CueGo(Id)
          else
            FController.Engine.CueBack(Id);
      end;
    104 .. 112: FTouched[Note - 104] := Pressed;
  else
    for M := Low(TSurfaceMode) to High(TSurfaceMode) do
      if Note = NoteAssign[M] then
      begin
        if Pressed then
          Mode := M;
        Exit;
      end;
    if Assigned(FOnUnused) then
      FOnUnused(Note, Pressed);
  end;
end;

procedure TControlSurface.Receive(const Data: TBytes);
var
  I, Steps: Integer;
  Value: Double;
begin
  if Length(Data) < 3 then
    Exit;
  I := 1;
  // Xctl kann mehrere Werte in einem Paket schicken
  while I + 1 <= High(Data) do
  begin
    if (Data[I] > 127) or (Data[I + 1] > 127) then
      Exit;
    case Data[0] of
      $90: Button(Data[I], Data[I + 1] <> 0);
      $80: Button(Data[I], False);
      $B0:
        begin
          Steps := Data[I + 1] and $3F;
          if Data[I + 1] and $40 <> 0 then
            Steps := -Steps;
          if InRange(Data[I], 16, 23) then
            TurnStrip(Data[I] - 16, Steps)
          else if Data[I] = 60 then
            SelectNext(Steps);
        end;
      $E0 .. $E8:
        begin
          // Die obersten Stufen erreichen manche Regler nicht
          Value := Min(1, (Data[I] + Data[I + 1] shl 7) / (SurfaceMax - 40));
          FMovedAt[Data[0] and $0F] := GetTickCount64;
          FSent.Remove('fader' + (Data[0] and $0F).ToString); // danach die Stellung bestätigen
          if Data[0] = $E8 then
            FController.Engine.Kernel.GrandMaster := Value
          else
            SetStrip(Data[0] and $0F, Value);
        end;
    end;
    Inc(I, 2);
  end;
end;

{ --- Anzeige --- }

procedure TControlSurface.SendChanged(const Key: string; const Data: TBytes);
var
  Old: TBytes;
begin
  if FSent.TryGetValue(Key, Old) and (Length(Old) = Length(Data)) and
    CompareMem(@Old[0], @Data[0], Length(Data)) then
    Exit;
  FSent.AddOrSetValue(Key, Data);
  FSend(Data);
end;

procedure TControlSurface.SendPairs(Status: Byte; const Pairs: TArray<Byte>);
var
  I: Integer;
  Data, Old: TBytes;
  Key: string;
begin
  Data := [Status];
  I := 0;
  while I < Length(Pairs) do
  begin
    Key := Format('%x.%d', [Status, Pairs[I]]);
    if not FSent.TryGetValue(Key, Old) or (Old[0] <> Pairs[I + 1]) then
    begin
      FSent.AddOrSetValue(Key, [Pairs[I + 1]]);
      if FXctl then
        Data := Data + [Pairs[I], Pairs[I + 1]]
      else
        FSend([Status, Pairs[I], Pairs[I + 1]]);
    end;
    Inc(I, 2);
  end;
  if Length(Data) > 1 then
    FSend(Data);
end;

function Segments(C: Char): Byte;
const
  Digits: array ['0' .. '9'] of Byte = ($3F, $06, $5B, $4F, $66, $6D, $7D, $07, $7F, $6F);
begin
  case C of
    '0' .. '9': Result := Digits[C];
    'A': Result := $77;
    'B': Result := $7C;
    'E': Result := $79;
    'G': Result := $3D;
    'P': Result := $73;
    'R': Result := $50;
    'U': Result := $3E;
    '-': Result := $40;
  else
    Result := 0;
  end;
end;

procedure TControlSurface.Tick(Now: UInt64);
var
  I, K, V, Bits: Integer;
  S: TStrip;
  Value, Shown: Double;
  Pairs, Rings, Meters, Colors: TArray<Byte>;
  M: TSurfaceMode;
  Text, Digits: string;
  Keys: TArray<TPanelButton>;
  Lit: Boolean;

  procedure Lamp(Note: Integer; IsOn: Boolean);
  begin
    Pairs := Pairs + [Byte(Note), Byte(IfThen(IsOn, IfThen(FXctl, 2, 127), 0))];
  end;

  function Pad(const T: string): TBytes;
  begin
    Result := TEncoding.ASCII.GetBytes(ShortText(T, 7).PadRight(7));
  end;

begin
  // Pakete über das Netz können verloren gehen
  if FXctl and (Now >= FNextRefresh) then
  begin
    FNextRefresh := Now + 3000;
    FSent.Clear;
  end;
  Pairs := nil;
  Rings := nil;
  Meters := nil;
  Colors := nil;
  for I := 0 to 7 do
  begin
    S := StripAt(I);
    Value := StripValue(S);
    if S.Kind = stEmpty then
      S.Color := IfThen(FXctl, 0, 7);
    Shown := Value;
    if (S.Kind = stAttribute) and (S.Control.Style = fsTiles) then
      Shown := (Max(0, TileIndex(S.Control.Tiles, Value)) + 0.5) / Max(1, Length(S.Control.Tiles));
    Colors := Colors + [S.Color];
    // Beschriftung
    if FXctl then
      SendChanged('pad' + I.ToString, [$F0, 0, 0, $66, $58, $20 + I, S.Color] + Pad(S.Title) +
        Pad(StripText(S, Value)) + [$F7])
    else
    begin
      SendChanged('top' + I.ToString, [$F0, 0, 0, $66, $14, $12, I * 7] + Pad(S.Title) + [$F7]);
      SendChanged('bottom' + I.ToString, [$F0, 0, 0, $66, $14, $12, 56 + I * 7] +
        Pad(StripText(S, Value)) + [$F7]);
    end;
    // Motorregler nie gegen den Finger bewegen
    if not FTouched[I] and (Now - FMovedAt[I] > 300) then
    begin
      V := Round(Shown * SurfaceMax);
      SendChanged('fader' + I.ToString, [$E0 + I, V and $7F, V shr 7]);
    end;
    // Leuchtkranz
    if FXctl then
    begin
      Bits := 0;
      if S.Kind <> stEmpty then
        for K := 0 to Round(Shown * 12) do
          Bits := Bits or (1 shl K);
      Rings := Rings + [$30 + I, Bits and $7F, $38 + I, (Bits shr 7) and $7F];
    end
    else
      Rings := Rings + [$30 + I, IfThen(S.Kind = stEmpty, 0, $20 or (1 + Round(Shown * 10)))];
    Meters := Meters + [(I shl 4) or Round(Value * 8)];

    Lit := False;
    case S.Kind of
      stAttribute:
        case FMode of
          umFixtures: Lit := FController.IsSelected(S.FixtureIds[0]);
          umGroups:
            begin
              Lit := S.FixtureIds <> nil;
              for Text in S.FixtureIds do
                Lit := Lit and FController.IsSelected(Text);
            end;
        end;
      stItem: Lit := FController.Engine.IsActive(S.ItemId);
      stButton: Lit := FController.PanelState(S.Button, nil).Active;
    end;
    for K := 0 to 2 do
      Lamp(K * 8 + I, FPressed[K * 8 + I]);
    Lamp(24 + I, Lit or FPressed[24 + I]);
  end;
  if not FXctl then
    SendChanged('colors', [$F0, 0, 0, $66, $14, $72] + TBytes(Colors) + [$F7]);

  if not FTouched[8] and (Now - FMovedAt[8] > 300) then
  begin
    V := Round(FController.Engine.Kernel.GrandMaster * SurfaceMax);
    SendChanged('fader8', [$E8, V and $7F, V shr 7]);
  end;
  for M := Low(TSurfaceMode) to High(TSurfaceMode) do
    Lamp(NoteAssign[M], M = FMode);
  Keys := PanelKeys;
  for I := 0 to 7 do
    Lamp(NoteF1 + I, (I <= High(Keys)) and FController.PanelState(Keys[I], nil).Active);
  Text := MainCueList(FController);
  Lamp(NotePlay, (Text <> '') and (FController.Engine.CueIndex(Text) >= 0));
  Lamp(NoteCancel, FController.DirectCount > 0);
  Lamp(NoteClick, Frac(FController.Engine.Kernel.Beat) < 0.25);
  SendPairs($90, Pairs);

  // Betriebsart, Uhrzeit, Gesamthelligkeit
  Digits := Tr(ModeLetters[FMode]) + ' ' + FormatDateTime('hhnnss', System.SysUtils.Now) +
    Format('%3d', [Round(FController.Engine.Kernel.GrandMaster * 100)]);
  if FXctl then
    for I := 0 to 11 do
      Rings := Rings + [$60 + I, Segments(Digits.Chars[I])]
  else
    for I := 0 to 11 do
      Rings := Rings + [$4B - I, Ord(Digits.Chars[I]) and $3F];
  SendPairs($B0, Rings);

  if Now >= FNextMeter then
  begin
    FNextMeter := Now + 150;
    if FXctl then
      FSend([$D0] + TBytes(Meters))
    else
      for I := 0 to 7 do
        if Meters[I] and $0F <> 0 then
          FSend([$D0, Meters[I]]);
  end;
end;

end.
