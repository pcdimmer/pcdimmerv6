unit App.ControlPanel;

{ Bedienfeld für die ausgewählten Geräte. Die Bedienelemente ergeben sich aus den
  Kanälen der Geräte, unterschiedliche Geräte lassen sich gemeinsam bedienen. }

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Types,
  System.Generics.Collections, Vcl.Controls, Vcl.Graphics, Vcl.Forms, PCD.Types, PCD.Color, PCD.FixtureType,
  PCD.Project, PCD.Kernel, App.Controls, App.Controller;

type
  /// Trägt die Bedienelemente und füllt die Lücken dazwischen
  TPanelContent = class(TPcdControl)
  protected
    procedure Paint; override;
  end;

  TControlPanel = class(TPcdControl)
  private type
    TBinding = record
      Control: TPcdControl;
      Attribute: string;
    end;
  private
    FController: TController;
    FContent: TPcdControl;
    FBindings: TList<TBinding>;
    FPicker: TPcdColorPicker;
    FPad: TPcdXYPad;
    FPixels: TPcdPixelMap;
    FPixelDevice: string; // liefert Anordnung und Farben der Pixel
    FCellStamp: Integer;
    FWhite, FSingle: TPcdButton;
    FOnMood: TNotifyEvent;
    FMood: TPcdButton;
    FRemove: TPcdButton; // steht fest unter den Bedienelementen
    FShowSingle: Boolean;
    FScroll: Integer;
    FLayoutHeight: Integer;
    FTitle, FSub, FEmptyText: string;
    procedure Clear;
    procedure Add(C: TPcdControl; Height: Integer);
    procedure AddSlider(const Attribute, Title: string);
    procedure AddFunction(const F: TFixtureFunction);
    procedure SliderChange(Sender: TObject; Value: Double);
    procedure SliderRelease(Sender: TObject);
    procedure PickerColor(Sender: TObject; const Color: TRGB);
    procedure PadMove(Sender: TObject; X, Y: Double);
    procedure AddPixels(F: TFixture);
    procedure PixelsChosen(Sender: TObject);
    procedure ShowPixels(const Values: TArray<Single>);
    function FirstCell(F: TFixture): Integer;
    procedure ShowArea(First: TFixture; const Fixtures: TArray<TFixture>);
    procedure RemoveClick(Sender: TObject);
    procedure ShowRemove;
    procedure WhiteClick(Sender: TObject);
    procedure SingleClick(Sender: TObject);
    procedure WMRebuild(var Msg: TMessage); message WM_APP + 1;
    procedure Arrange;
    procedure MoodClick(Sender: TObject);
    procedure SetScroll(Value: Integer);
    function HeaderHeight: Integer;
  protected
    procedure Paint; override;
    procedure Resize; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    /// Nach geänderter Auswahl oder geänderten Geräten
    procedure Rebuild;
    /// Zeigt die aktuellen Werte an
    procedure UpdateLive;
    procedure WheelScroll(Delta: Integer);
    property EmptyText: string read FEmptyText write FEmptyText;
    property OnMood: TNotifyEvent read FOnMood write FOnMood;
    property Controller: TController read FController write FController;
  end;

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, PCD.Aim, App.Theme;

procedure TPanelContent.Paint;
begin
  Canvas.Brush.Color := BackColor;
  Canvas.FillRect(ClientRect);
end;

constructor TControlPanel.Create(AOwner: TComponent);
begin
  inherited;
  ControlStyle := ControlStyle + [csAcceptsControls];
  FBindings := TList<TBinding>.Create;
  FEmptyText := Tr('Wähle in der Bühnenansicht oder in den Gruppen Geräte aus, um sie hier zu bedienen.');
  FContent := TPanelContent.Create(Self);
  FContent.ControlStyle := FContent.ControlStyle + [csAcceptsControls];
  FContent.Parent := Self;
  FRemove := TPcdButton.Create(Self);
  FRemove.Icon := IcDelete;
  FRemove.Height := 34;
  FRemove.ShowHint := True;
  FRemove.OnClick := RemoveClick;
  FRemove.Parent := Self;
  FMood := TPcdButton.Create(Self);
  FMood.Icon := IcFlash;
  FMood.Caption := Tr('Fertiger Effekt …');
  FMood.Hint := Tr('Feuer, Kerze, Gewitter und mehr für die ausgewählten Geräte');
  FMood.ShowHint := True;
  FMood.Height := 34;
  FMood.OnClick := MoodClick;
  FMood.Parent := Self;
end;

procedure TControlPanel.MoodClick(Sender: TObject);
begin
  if Assigned(FOnMood) then
    FOnMood(Self);
end;

procedure TControlPanel.RemoveClick(Sender: TObject);
begin
  FController.RemoveSelectedFromScene;
  UpdateLive;
end;

procedure TControlPanel.ShowRemove;
var
  S: TScene;
begin
  S := FController.Engine.Project.FindScene(FController.EditingSceneId);
  if S <> nil then
  begin
    FRemove.Caption := Tr('Aus Szene entfernen');
    FRemove.Hint := Format(Tr('Nimmt die ausgewählten Geräte ganz aus der Szene "%s"'), [S.Name]);
  end
  else
  begin
    FRemove.Caption := Tr('Geräte loslassen');
    FRemove.Hint := Tr('Verwirft die Einstellungen der ausgewählten Geräte. Sie kommen dann nicht mit in die Szene.');
  end;
  FRemove.Enabled := FController.CanRemoveFromScene;
end;

destructor TControlPanel.Destroy;
begin
  FBindings.Free;
  inherited;
end;

function TControlPanel.HeaderHeight: Integer;
begin
  Result := S(56);
end;

procedure TControlPanel.Paint;
var
  R: TRect;
begin
  Canvas.Brush.Color := BackColor;
  Canvas.FillRect(ClientRect);
  if FBindings.Count = 0 then
  begin
    R := Rect(S(16), S(20), Width - S(16), Height);
    Text(R, FEmptyText,
      14, ColDim, DT_WORDBREAK);
    Exit;
  end;
  Text(Rect(S(12), S(8), Width - S(12), S(30)), FTitle, 16, ColText, 0, True);
  Text(Rect(S(12), S(30), Width - S(12), S(50)), FSub, 12, ColDim);
end;

procedure TControlPanel.Clear;
begin
  FBindings.Clear;
  FPicker := nil;
  FPad := nil;
  FPixels := nil;
  FWhite := nil;
  FSingle := nil;
  while FContent.ControlCount > 0 do
    FContent.Controls[0].Free;
end;

procedure TControlPanel.Add(C: TPcdControl; Height: Integer);
begin
  C.Height := Height;
  C.Parent := FContent;
  C.ScaleForPPI(FCurrentPPI); // nachträglich erzeugt, deshalb hier skalieren
end;

procedure TControlPanel.AddSlider(const Attribute, Title: string);
var
  Slider: TPcdSlider;
  B: TBinding;
begin
  Slider := TPcdSlider.Create(FContent);
  Slider.Caption := Title;
  Slider.OnChange := SliderChange;
  Slider.OnRelease := SliderRelease;
  Add(Slider, 46);
  B.Control := Slider;
  B.Attribute := Attribute;
  FBindings.Add(B);
end;

function StrobeText(Value: Double): string;
begin
  if Value <= 0 then
    Result := Tr('aus')
  else
    Result := Format('%d %%', [Round(Value * 100)]);
end;

function RotationText(Value: Double): string;
begin
  if Abs(Value - 0.5) <= 0.021 then
    Result := Tr('Stopp')
  else if Value < 0.5 then
    Result := Format(Tr('links %d %%'), [Round((0.5 - Value) * 200)])
  else
    Result := Format(Tr('rechts %d %%'), [Round((Value - 0.5) * 200)]);
end;

procedure TControlPanel.AddFunction(const F: TFixtureFunction);
var
  Grid: TPcdSlotGrid;
  Slider: TPcdSlider;
  B: TBinding;
begin
  if F.Style = fsTiles then
  begin
    Grid := TPcdSlotGrid.Create(FContent);
    Grid.Caption := F.Title;
    Grid.SetSlots(F.Tiles);
    Grid.OnChange := SliderChange;
    Add(Grid, 60);
    B.Control := Grid;
    B.Attribute := F.Id;
    FBindings.Add(B);
    Exit;
  end;
  AddSlider(F.Id, F.Title);
  Slider := TPcdSlider(FBindings.Last.Control);
  case F.Style of
    fsRotation:
      begin
        Slider.Centered := True;
        Slider.OnFormat := RotationText;
      end;
    fsStrobe:
      Slider.OnFormat := StrobeText;
  end;
end;

/// Bei mehreren Geräten gilt die Auswahl für alle: Pixel 3 heißt Pixel 3 jeder Leiste
procedure TControlPanel.AddPixels(F: TFixture);
var
  T: TFixtureType;
  Cells: TArray<Integer>;
  I, X, Y: Integer;
begin
  T := F.FixtureType;
  FPixelDevice := F.Id;
  SetLength(Cells, T.CellCount);
  for I := 0 to High(Cells) do
  begin
    CellPosition(T, I, X, Y);
    Cells[EnsureRange(Y * T.CellsX + X, 0, High(Cells))] := I;
  end;
  FPixels := TPcdPixelMap.Create(FContent);
  FPixels.SetLayout(IfThen(Min(T.CellsX, T.CellsY) > 1, T.CellsX, 0), Cells);
  FPixels.OnChoose := PixelsChosen;
  FPixels.Hint := Tr('Klick wählt einen Pixel, Ziehen mehrere, mit Strg kommen weitere dazu.') + sLineBreak +
    Tr('In der Bühnenansicht: Alt gedrückt halten und klicken oder ziehen.');
  FPixels.ShowHint := True;
  Add(FPixels, 60);
end;

procedure TControlPanel.PixelsChosen(Sender: TObject);
var
  F: TFixture;
  Cells: TArray<Integer>;
  I: Integer;
begin
  for F in FController.SelectedFixtures do
    if F.FixtureType.CellCount > 1 then
    begin
      Cells := nil;
      for I in FPixels.Selection do
        if I < F.FixtureType.CellCount then
          Cells := Cells + [I];
      FController.SelectCells(F.Id, Cells);
    end;
  UpdateLive;
end;

function TControlPanel.FirstCell(F: TFixture): Integer;
var
  Cells: TArray<Integer>;
begin
  Result := -1;
  Cells := FController.CellsOf(F);
  if Cells <> nil then
    Result := Cells[0];
end;

procedure TControlPanel.ShowPixels(const Values: TArray<Single>);
var
  F: TFixture;
  Chosen: TArray<Integer>;
  I: Integer;
  B: TBinding;
begin
  F := FController.Engine.Project.FindFixture(FPixelDevice);
  if F = nil then
    Exit;
  Chosen := FController.CellsOf(F);
  FPixels.ShowCells(ComputeVisual(F, FController.Engine.Patch, Values, 1).Cells, Chosen);
  if FCellStamp = FController.CellStamp then
    Exit;
  FCellStamp := FController.CellStamp;
  // Viele Leisten haben nur einen Dimmer für alle Pixel; das soll man sehen
  for B in FBindings do
    if B.Attribute = 'dimmer' then
    begin
      I := FirstCell(F);
      if (I >= 0) and (FController.CellAttribute(F, 'dimmer', I) = 'dimmer') then
        TPcdSlider(B.Control).Caption := Tr('Dimmer (ganzes Gerät)')
      else
        TPcdSlider(B.Control).Caption := Tr('Dimmer');
    end;
end;

procedure TControlPanel.Rebuild;
var
  Fixtures: TArray<TFixture>;
  F: TFixture;
  C: TFixtureChannel;
  Channels: TList<TFixtureChannel>;
  Keys: TDictionary<string, Boolean>;
  Kind: TChannelKind;
  Fn: TFixtureFunction;
  HasRanges: Boolean;
  AnyColor, AnyWhite, AnyMix, AnyPan, AnyDimmer: Boolean;
begin
  if FController = nil then
    Exit;
  SendMessage(Handle, WM_SETREDRAW, 0, 0);
  Channels := TList<TFixtureChannel>.Create;
  Keys := TDictionary<string, Boolean>.Create;
  try
    Clear;
    Fixtures := FController.SelectedFixtures;
    AnyColor := False;
    AnyWhite := False;
    AnyMix := False;
    AnyPan := False;
    AnyDimmer := False;
    for F in Fixtures do
    begin
      AnyColor := AnyColor or CanSetColor(F.FixtureType);
      AnyMix := AnyMix or F.FixtureType.Has(ckRed) or F.FixtureType.Has(ckCyan);
      AnyWhite := AnyWhite or (F.FixtureType.Has(ckWhite) and F.FixtureType.Has(ckRed));
      AnyPan := AnyPan or (F.FixtureType.Has(ckPan) and F.FixtureType.Has(ckTilt));
      AnyDimmer := AnyDimmer or F.FixtureType.Has(ckDimmer) or F.FixtureType.NeedsVirtualDimmer;
      for C in F.FixtureType.Channels do
        if not Keys.ContainsKey(C.Key) then
        begin
          Keys.Add(C.Key, True);
          Channels.Add(C);
        end;
    end;
    if Length(Fixtures) = 1 then
    begin
      FTitle := Fixtures[0].Name;
      FSub := Fixtures[0].FixtureType.Vendor + ' ' + Fixtures[0].FixtureType.Name;
    end
    else
    begin
      FTitle := Format(Tr('%d Geräte'), [Length(Fixtures)]);
      FSub := Tr('Änderungen wirken auf alle ausgewählten Geräte');
    end;

    FCellStamp := -1;
    for F in Fixtures do
      if (F.FixtureType.CellCount > 1) and (FPixels = nil) then
        AddPixels(F);
    if AnyDimmer then
      AddSlider('dimmer', Tr('Dimmer'));
    if AnyColor then
    begin
      FPicker := TPcdColorPicker.Create(FContent);
      FPicker.OnColor := PickerColor;
      Add(FPicker, 250);
    end;
    if AnyWhite then
    begin
      FWhite := TPcdButton.Create(FContent);
      FWhite.Caption := Tr('Weiß-LED mitmischen');
      FWhite.Down := FController.MixWhite;
      FWhite.OnClick := WhiteClick;
      Add(FWhite, 32);
    end;
    if AnyPan then
    begin
      FPad := TPcdXYPad.Create(FContent);
      FPad.OnMoveXY := PadMove;
      Add(FPad, 210);
      FPad.Hint := Tr('Doppelklick: Mitte. Pfeiltasten: fein, mit Umschalt sehr fein.');
      FPad.ShowHint := True;
    end;
    // Reihenfolge nach Bedeutung statt nach DMX-Kanal
    for Kind in [ckColorWheel1, ckColorWheel2, ckGobo1, ckGobo1Rot, ckGobo2, ckGobo2Rot, ckShutter, ckDimmer,
      ckWhite, ckAmber, ckUV, ckRed, ckGreen, ckBlue, ckCyan, ckMagenta, ckYellow, ckPrism, ckPrismRot, ckIris,
      ckFocus, ckZoom, ckFrost, ckSpeed, ckFog, ckGeneric] do
      for F in Fixtures do
        for C in F.FixtureType.Channels do
          if C.Kind = Kind then
          begin
            if (Kind in [ckWhite, ckAmber, ckUV]) and not Keys.ContainsKey('#' + C.Key) then
            begin
              Keys.Add('#' + C.Key, True);
              AddSlider(C.Key, Tr(ChannelKindNames[Kind]));
            end;
            for Fn in F.FixtureType.ChannelFunctions(C) do
              if not Keys.ContainsKey('#' + Fn.Id) then
              begin
                Keys.Add('#' + Fn.Id, True);
                AddFunction(Fn);
              end;
          end;
    HasRanges := False;
    for C in Channels do
      HasRanges := HasRanges or (C.Ranges <> nil);
    if AnyMix or AnyPan or HasRanges then
    begin
      FSingle := TPcdButton.Create(FContent);
      FSingle.Caption := Tr('Einzelne Kanäle zeigen');
      FSingle.Down := FShowSingle;
      FSingle.OnClick := SingleClick;
      Add(FSingle, 32);
      if FShowSingle then
        for C in Channels do
          if (C.Kind in [ckRed, ckGreen, ckBlue, ckCyan, ckMagenta, ckYellow, ckPan, ckTilt]) or
            ((C.Ranges <> nil) and not(C.Kind in ScaledKinds)) then
            AddSlider(C.Key, C.Title + IfThen(C.Ranges <> nil, Tr(' (Kanalwert)'), ''));
    end;
    FContent.Visible := FBindings.Count > 0;
    FRemove.Visible := FContent.Visible;
    FMood.Visible := FContent.Visible and (FController.MoodFixtures <> nil);
    FScroll := 0;
    Arrange;
    UpdateLive;
  finally
    Keys.Free;
    Channels.Free;
    SendMessage(Handle, WM_SETREDRAW, 1, 0);
    RedrawWindow(Handle, nil, 0, RDW_INVALIDATE or RDW_ALLCHILDREN);
  end;
end;

procedure TControlPanel.Arrange;
var
  I, Y, W: Integer;
  C: TControl;
begin
  W := Width - S(24);
  Y := HeaderHeight - FScroll;
  FContent.SetBounds(S(12), HeaderHeight, W, Max(1, Height - HeaderHeight - S(90)));
  FMood.SetBounds(S(12), Height - S(82), W, S(34));
  FRemove.SetBounds(S(12), Height - S(42), W, S(34));
  Y := Y - HeaderHeight;
  for I := 0 to FContent.ControlCount - 1 do
  begin
    C := FContent.Controls[I];
    if C is TPcdSlotGrid then
    begin
      C.Width := W;
      C.Height := TPcdSlotGrid(C).NeededHeight;
    end;
    if C is TPcdPixelMap then
    begin
      C.Width := W;
      C.Height := TPcdPixelMap(C).NeededHeight;
    end;
    C.SetBounds(0, Y, W, C.Height);
    Inc(Y, C.Height + S(8));
  end;
  FLayoutHeight := Y + FScroll;
end;

procedure TControlPanel.SetScroll(Value: Integer);
begin
  Value := EnsureRange(Value, 0, Max(0, FLayoutHeight - FContent.Height + S(8)));
  if Value <> FScroll then
  begin
    FScroll := Value;
    // Erst alles verschieben, dann einmal neu zeichnen: Windows würde sonst für jedes
    // Bedienelement alte Bildteile kopieren
    if FContent.Visible then
      SendMessage(FContent.Handle, WM_SETREDRAW, 0, 0);
    Arrange;
    if FContent.Visible then
    begin
      SendMessage(FContent.Handle, WM_SETREDRAW, 1, 0);
      RedrawWindow(FContent.Handle, nil, 0, RDW_INVALIDATE or RDW_ALLCHILDREN or RDW_UPDATENOW);
    end;
  end;
end;

procedure TControlPanel.WheelScroll(Delta: Integer);
begin
  SetScroll(FScroll - MulDiv(Delta, S(60), WHEEL_DELTA));
end;

procedure TControlPanel.Resize;
begin
  inherited;
  if FMood <> nil then
  begin
    Arrange;
    SetScroll(FScroll);
    Invalidate;
  end;
end;

/// Die Fläche entspricht dem kalibrierten Bereich; das soll man auch sehen
procedure TControlPanel.ShowArea(First: TFixture; const Fixtures: TArray<TFixture>);
var
  F: TFixture;
  Heads, Without: Integer;
  Note: string;
  Area: TCalibration;
  Areas: TArray<TCalibration>;
  Has: Boolean;
begin
  Areas := nil;
  Heads := 0;
  Without := 0;
  for F in Fixtures do
    if F.CanCalibrate then
    begin
      Inc(Heads);
      if not CurrentArea(FController.Engine.Project, F, Area) then
        Inc(Without);
      Areas := Areas + [Area];
    end;
  Note := '';
  Has := CurrentArea(FController.Engine.Project, First, Area);
  if Has then
    Note := Area.Name;
  if (Without > 0) and (Without < Heads) then
  begin
    if Note <> '' then
      Note := Note + '  ·  ';
    Note := Note + Format(Tr('%d von %d ohne Bereich'), [Without, Heads]);
  end;
  FPad.ShowArea(Has, Area, Note);
  FPad.ShowReach(Areas);
end;

procedure TControlPanel.UpdateLive;
var
  B: TBinding;
  Fixtures: TArray<TFixture>;
  F: TFixture;
  Value: Double;
  Direct: TDictionary<Integer, Boolean>;
  Target: TArray<Integer>;
  T: TKernelTarget;
  V: TFixtureVisual;
  Values: TArray<Single>;
  Fn: TFixtureFunction;
  M: Single;
begin
  if (FController = nil) or (FBindings.Count = 0) or not Visible then
    Exit;
  Fixtures := FController.SelectedFixtures;
  Values := FController.Engine.Kernel.GetValues;
  Direct := TDictionary<Integer, Boolean>.Create;
  try
    for T in FController.Engine.Kernel.GetDirect do
      Direct.AddOrSetValue(T.Param, True);
    for B in FBindings do
      for F in Fixtures do
      begin
        // Angezeigt wird der Wert des ersten Geräts (oder Pixels) mit dieser Eigenschaft
        Target := FController.Engine.FindParams(F.Id, FController.CellAttribute(F, B.Attribute, FirstCell(F)));
        if (Target = nil) or (Target[0] > High(Values)) then
          Continue;
        Value := Values[Target[0]];
        if F.FixtureType.FindFunction(B.Attribute, Fn) then
          Value := Fn.FromParam(Value);
        if B.Control is TPcdSlider then
        begin
          TPcdSlider(B.Control).Value := Value;
          TPcdSlider(B.Control).Active := Direct.ContainsKey(Target[0]);
        end
        else
          TPcdSlotGrid(B.Control).Value := Value;
        Break;
      end;
  finally
    Direct.Free;
  end;
  ShowRemove;
  if FPixels <> nil then
    ShowPixels(Values);
  if FPad <> nil then
    for F in Fixtures do
      if FController.Engine.FindParams(F.Id, 'pan') <> nil then
      begin
        FPad.ShowPosition(FController.Engine.GetAttribute(F.Id, 'pan'),
          FController.Engine.GetAttribute(F.Id, 'tilt'));
        ShowArea(F, Fixtures);
        Break;
      end;
  if FPicker <> nil then
    for F in Fixtures do
      if CanSetColor(F.FixtureType) then
      begin
        // Farbe ohne Dimmer: Helligkeit der Mischung zeigen
        V := ComputeVisual(F, FController.Engine.Patch, Values, 1);
        M := FController.Engine.GetAttribute(F.Id, FController.CellAttribute(F, 'dimmer', FirstCell(F)));
        if M > 0.01 then
          with V.Cells[Max(0, FirstCell(F))] do
            FPicker.ShowColor(TRGB.Create(Min(1, R / M), Min(1, G / M), Min(1, B / M)));
        Break;
      end;
end;

procedure TControlPanel.SliderChange(Sender: TObject; Value: Double);
var
  B: TBinding;
begin
  for B in FBindings do
    if B.Control = Sender then
    begin
      FController.SetAttribute(B.Attribute, Value);
      Break;
    end;
end;

procedure TControlPanel.SliderRelease(Sender: TObject);
var
  B: TBinding;
begin
  for B in FBindings do
    if B.Control = Sender then
    begin
      FController.ReleaseAttribute(B.Attribute);
      Break;
    end;
end;

procedure TControlPanel.PickerColor(Sender: TObject; const Color: TRGB);
begin
  FController.SetColor(Color);
end;

procedure TControlPanel.PadMove(Sender: TObject; X, Y: Double);
begin
  FController.SetAttribute('pan', X);
  FController.SetAttribute('tilt', Y);
end;

procedure TControlPanel.WhiteClick(Sender: TObject);
begin
  FController.MixWhite := not FController.MixWhite;
  FWhite.Down := FController.MixWhite;
end;

procedure TControlPanel.SingleClick(Sender: TObject);
begin
  FShowSingle := not FShowSingle;
  PostMessage(Handle, WM_APP + 1, 0, 0); // der Knopf darf sich nicht selbst freigeben
end;

procedure TControlPanel.WMRebuild(var Msg: TMessage);
begin
  Rebuild;
end;

end.
