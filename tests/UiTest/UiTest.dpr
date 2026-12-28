program UiTest;

{ Bedient das echte Hauptfenster mit nachgebildeten Mausklicks, prüft die Wirkung
  und speichert Bilder nach build\ui.  Aufruf: UiTest <Projektdatei> <Bildordner> <Teil> [Sprache]
  In jeder Sprache laufen dieselben Schritte. Zu lange Beschriftungen stehen als "ZU BREIT" im Protokoll. }

{$APPTYPE CONSOLE}
{$R 'PCDimmer6.res'}

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Types,
  System.Math, System.StrUtils, System.IOUtils, Vcl.Menus, Vcl.Forms, Vcl.Controls, Vcl.Graphics, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Imaging.pngimage, Vcl.Themes, Vcl.Styles,
  System.Generics.Collections, PCD.Lang, PCD.Types, PCD.Items, PCD.Project, PCD.FixtureType, PCD.Color, App.Theme, App.Controller, App.Controls, App.StageView,
  App.ControlPanel, App.Dialogs, App.Flow, App.Panel, App.DeviceEditor, App.Midi, App.Web, App.Remote, App.StreamDeck, App.Timeline, App.Channels, App.Calibration, App.BeamDialog, App.Beat, PCD.Aim, PCD.Media, PCD.Wasapi, PCD.Beat, PCD.Output, PCD.Output.Usb, App.MainForm,
  LegacyWriter in '..\LegacyWriter.pas';

var
  Form: TMainForm;
  Failures: Integer;
  Folder: string;

procedure Check(Condition: Boolean; const Text: string);
begin
  if Condition then
    Writeln('  ok     ', Text)
  else
  begin
    Writeln('  FEHLER ', Text);
    Inc(Failures);
  end;
end;

procedure Pump(Ms: Integer);
var
  T: UInt64;
  M: TMsg;
begin
  T := GetTickCount64;
  repeat
    // Nicht Application.ProcessMessages: Zeichnen und Zeitgeber lösen sich sonst
    // gegenseitig so schnell ab, dass es nie zurückkehrt
    while (GetTickCount64 - T < UInt64(Ms)) and PeekMessage(M, 0, 0, 0, PM_REMOVE) do
    begin
      TranslateMessage(M);
      DispatchMessage(M);
    end;
    CheckSynchronize; // im Konsolenprogramm fehlt das Fenster, das sonst Synchronize ausführt
    MsgWaitForMultipleObjects(0, Pointer(nil)^, False, 5, QS_ALLINPUT);
  until GetTickCount64 - T >= UInt64(Ms);
end;

type
  /// Nachgebildetes DE-Interface, damit der Test nichts an echte Geräte sendet
  TFakeUsb = class(TInterfacedObject, IHidPort)
    procedure Write(const Packet: TBytes);
  end;

var
  FakeUsbValue: Integer = -1;

procedure TFakeUsb.Write(const Packet: TBytes);
begin
  if Packet[0] = 0 then
    FakeUsbValue := Packet[1];
end;

function FakeUsbList: TArray<THidInfo>;
begin
  SetLength(Result, 1);
  Result[0].Serial := '0000000000000811';
  Result[0].Vendor := $04B4;
  Result[0].Product := $0F1F;
end;

function FakeUsbOpen(const Path: string): IHidPort;
begin
  Result := TFakeUsb.Create;
end;

var
  TooWide: TStringList;

/// Meldet Beschriftungen, die in ihr Element nicht hineinpassen
procedure CheckWidths(P: TWinControl; Ppi: Integer);
var
  I, W, Room: Integer;
  C: TControl;
  B: TBitmap;
  Text: string;
begin
  B := TBitmap.Create;
  try
    for I := 0 to P.ControlCount - 1 do
    begin
      C := P.Controls[I];
      if not C.Visible or (C.Width = 0) then
        Continue;
      Text := '';
      Room := C.Width;
      if (C is TLabel) and not TLabel(C).WordWrap and not TLabel(C).AutoSize then
      begin
        Text := TLabel(C).Caption;
        B.Canvas.Font := TLabel(C).Font;
      end
      else if C is TCheckBox then
      begin
        Text := TCheckBox(C).Caption;
        B.Canvas.Font := TCheckBox(C).Font;
        Dec(Room, MulDiv(20, Ppi, 96));
      end
      else if C is TRadioButton then
      begin
        Text := TRadioButton(C).Caption;
        B.Canvas.Font := TRadioButton(C).Font;
        Dec(Room, MulDiv(20, Ppi, 96));
      end
      else if C is TPcdButton then
      begin
        Text := TPcdButton(C).Caption;
        B.Canvas.Font.Name := TextFont;
        B.Canvas.Font.Style := [];
        B.Canvas.Font.Height := -MulDiv(14, Ppi, 96);
        Dec(Room, MulDiv(IfThen(TPcdButton(C).Icon <> '', 38, 8), Ppi, 96));
      end;
      W := B.Canvas.TextWidth(Text);
      if (Text <> '') and (W > Room) and (TooWide.IndexOf(Text) < 0) then
      begin
        TooWide.Add(Text);
        Writeln(Format('  ZU BREIT %s (%d von %d)', [Text, MulDiv(W, 96, Ppi), MulDiv(Room, 96, Ppi)]));
      end;
      if C is TWinControl then
        CheckWidths(TWinControl(C), Ppi);
    end;
  finally
    B.Free;
  end;
end;

procedure Shot(Target: TForm; const Name: string);
var
  B: TBitmap;
  P: TPngImage;
begin
  CheckWidths(Target, Target.CurrentPPI);
  B := TBitmap.Create;
  P := TPngImage.Create;
  try
    B.PixelFormat := pf24bit;
    B.SetSize(Target.ClientWidth, Target.ClientHeight);
    B.Canvas.Brush.Color := Target.Color;
    B.Canvas.FillRect(Rect(0, 0, B.Width, B.Height));
    B.Canvas.Lock;
    Target.PaintTo(B.Canvas, 0, 0);
    B.Canvas.Unlock;
    P.Assign(B);
    P.SaveToFile(Folder + '\' + Name + '.png');
  finally
    P.Free;
    B.Free;
  end;
end;

procedure Mouse(C: TWinControl; Msg: Cardinal; X, Y: Integer; Keys: WPARAM);
begin
  C.Perform(Msg, Keys, MakeLParam(Word(X), Word(Y)));
end;

procedure Click(C: TWinControl; X: Integer = -1; Y: Integer = -1; Keys: WPARAM = 0);
begin
  if X < 0 then
    X := C.Width div 2;
  if Y < 0 then
    Y := C.Height div 2;
  Mouse(C, WM_LBUTTONDOWN, X, Y, MK_LBUTTON or Keys);
  Mouse(C, WM_LBUTTONUP, X, Y, Keys);
  Pump(60);
end;

/// Alle Bewegtscheinwerfer mit Gobo leuchten durch ein drehendes Muster, dazu kommen zwanzig weitere
procedure TurnGobos(C: TController);
var
  F: TFixture;
  T: TFixtureType;
  K: TFixtureChannel;
  Options: TAddFixtureOptions;
  Ids: TArray<string>;
  I, N: Integer;
begin
  T := nil;
  for F in C.Engine.Project.Fixtures do
    if F.CanCalibrate and (F.FixtureType.FindKind(ckGobo2) <> nil) then
      T := F.FixtureType;
  if T = nil then
    Exit;
  Options := Default(TAddFixtureOptions);
  Options.Count := 20;
  Options.Name := 'Gobo';
  Options.Universe := 5;
  C.AddFixtures(T, Options);
  Ids := nil;
  I := 0;
  for F in C.Engine.Project.Fixtures do
    if F.CanCalibrate and (F.FixtureType.FindKind(ckGobo2) <> nil) then
    begin
      Ids := Ids + [F.Id];
      if F.Universe = 5 then
      begin
        F.X := 1 + I mod 5 * 2.4;
        F.Y := 1 + I div 5 * 1.6;
        F.Z := 4.5;
      end;
      Inc(I);
      K := F.FixtureType.FindKind(ckGobo2);
      N := 1 + I mod (Length(K.Ranges) - 1);
      C.Engine.SetAttribute(F.Id, K.Key, K.SelectValue(N));
      K := F.FixtureType.FindKind(ckGobo2Rot);
      if (K <> nil) and (K.Find(rfRotateRight) >= 0) then
        C.Engine.SetAttribute(F.Id, K.Key, K.Ranges[K.Find(rfRotateRight)].ValueAt(0.5));
      C.Engine.SetAttribute(F.Id, 'pan', 0.3 + I mod 7 * 0.05);
      C.Engine.SetAttribute(F.Id, 'tilt', 0.6);
    end;
  C.Select(Ids);
  C.SetColor(TRGB.Create(1, 1, 1));
  for F in C.SelectedFixtures do
    C.Engine.SetAttribute(F.Id, 'dimmer', 1);
end;

/// Mit der rechten Maustaste ziehen
procedure DragRight(C: TWinControl; X1, Y1, X2, Y2: Integer);
begin
  Mouse(C, WM_RBUTTONDOWN, X1, Y1, MK_RBUTTON);
  Mouse(C, WM_MOUSEMOVE, (X1 + X2) div 2, (Y1 + Y2) div 2, MK_RBUTTON);
  Mouse(C, WM_MOUSEMOVE, X2, Y2, MK_RBUTTON);
  Mouse(C, WM_RBUTTONUP, X2, Y2, 0);
  Pump(60);
end;

procedure Drag(C: TWinControl; X1, Y1, X2, Y2: Integer);
var
  I: Integer;
begin
  Mouse(C, WM_LBUTTONDOWN, X1, Y1, MK_LBUTTON);
  for I := 1 to 10 do
  begin
    Mouse(C, WM_MOUSEMOVE, X1 + (X2 - X1) * I div 10, Y1 + (Y2 - Y1) * I div 10, MK_LBUTTON);
    Pump(5);
  end;
  // Steht der echte Mauszeiger über dem Fenster, meldet Windows auch dessen Position
  Mouse(C, WM_MOUSEMOVE, X2, Y2, MK_LBUTTON);
  Mouse(C, WM_LBUTTONUP, X2, Y2, 0);
  Pump(60);
end;

var
  Germans: TArray<TArray<string>>; // Zeilen der Texttabelle
  Column: Integer;

/// Gehört der angezeigte Text zu einem deutschen Text, der so beginnt?
function Matches(const Text, Shown: string; Whole: Boolean = False): Boolean;
var
  L: TArray<string>;
begin
  if Whole then
    Result := Text = Shown
  else
    Result := Pos(Text, Shown) = 1;
  if not Result and (Column > 0) then
    for L in Germans do
      if (Length(L) > Column) and (Pos(L[Column], Shown) = 1) and
        (Whole and (L[0] = Text) or not Whole and (Pos(Text, L[0]) = 1)) then
        Exit(True);
end;

/// Findet ein sichtbares Bedienelement nach Klasse und Beschriftung
function Find(Root: TWinControl; AClass: TClass; const Text: string = ''; Nth: Integer = 0): TWinControl;
var
  Left: Integer;

  function Search(P: TWinControl): TWinControl;
  var
    I: Integer;
    C: TControl;
  begin
    Result := nil;
    for I := 0 to P.ControlCount - 1 do
    begin
      C := P.Controls[I];
      if not C.Visible or not(C is TWinControl) then
        Continue;
      if (C is AClass) and ((Text = '') or
        ((C is TPcdControl) and Matches(Text, TPcdButton(C).Caption)) or Matches(Text, C.Hint)) then
      begin
        if Left = 0 then
          Exit(TWinControl(C));
        Dec(Left);
      end;
      Result := Search(TWinControl(C));
      if Result <> nil then
        Exit;
    end;
  end;

begin
  Left := Nth;
  Result := Search(Root);
  if Result = nil then
    raise Exception.CreateFmt('Bedienelement nicht gefunden: %s "%s"', [AClass.ClassName, Text]);
end;

/// Führt Proc aus, sobald der nächste Dialog offen ist
type
  TDialogRunner = class(TComponent)
  public
    Proc: TProc<TForm>;
    /// Dieses Fenster zählt nicht: Der nächste Schritt gilt dem, das gleich darüber öffnet
    Skip: TForm;
    procedure Timer(Sender: TObject);
    procedure Error(Sender: TObject; E: Exception);
  end;

procedure TDialogRunner.Error(Sender: TObject; E: Exception);
begin
  // Das Programm würde einen Hinweis zeigen, den hier niemand schließt
  Writeln('  ABBRUCH ', E.ClassName, ': ', E.Message);
  Flush(Output);
  TerminateProcess(GetCurrentProcess, 2);
end;

procedure TDialogRunner.Timer(Sender: TObject);
var
  P: TProc<TForm>;
begin
  if (Screen.ActiveCustomForm is TPcdDialog) or (Screen.FormCount > 1) then
  begin
    P := Proc;
    if not Assigned(P) or (Screen.Forms[0] = Skip) then
      Exit;
    Skip := nil;
    Proc := nil;
    P(Screen.Forms[0]);
  end;
end;

var
  Runner: TDialogRunner;

procedure WithDialog(const Open: TProc; const Proc: TProc<TForm>);
begin
  Runner.Proc := Proc;
  Open();
  Check(not Assigned(Runner.Proc), 'Dialog wurde bedient');
  Pump(100);
end;

procedure RunFlowTests(C: TController; Stage: TStageView);
var
  Flow: TFlowPanel;
  Show: TShowPanel;
  Seq: TSequence;
  Item: TShowItem;
  Edit: TEdit;
  P: TPoint;
  N: Integer;
begin
  Writeln('Abläufe');
  Click(Find(Form, TPcdButton, 'Abläufe'));
  Flow := TFlowPanel(Find(Form, TFlowPanel));
  Pump(150);
  Shot(Form, '10-ablaeufe-leer');
  Click(Find(Form, TPcdList), 120, Form.ScaleValue(70)); // erster Ablauf
  Check(Flow.ItemId <> '', 'Ablauf ausgewählt');
  Click(Find(Flow, TPcdButton, 'Starten'));
  Pump(500);
  Check(C.Engine.IsActive(Flow.ItemId), 'Sequenz läuft');
  Shot(Form, '11-sequenz');
  Edit := TEdit(Find(Flow, TEdit, '', 0));
  Edit.SetFocus;
  Edit.Text := 'Umbenannt';
  Edit.Perform(WM_KEYDOWN, VK_RETURN, 0);
  Pump(50);
  Check(C.Engine.Project.FindItem(Flow.ItemId).Name = 'Umbenannt', 'Name übernommen');
  Seq := C.Engine.Project.FindItem(Flow.ItemId) as TSequence;
  N := Length(Seq.Steps);
  Click(Find(Flow, TPcdList), 100, Form.ScaleValue(24));
  Edit := TEdit(Find(Flow, TEdit, '', 2));
  Edit.SetFocus;
  Edit.Text := '0,75';
  Edit.Modified := True;
  Edit.Perform(WM_KEYDOWN, VK_RETURN, 0);
  Pump(50);
  Seq := C.Engine.Project.FindItem(Flow.ItemId) as TSequence;
  Check(Seq.Steps[0].FadeMs = 750, 'Überblendzeit des Schritts');
  WithDialog(
    procedure
    begin
      Click(Find(Flow, TPcdButton, 'Szenen'));
    end,
    procedure(D: TForm)
    begin
      Click(Find(D, TPcdList), 100, Form.ScaleValue(66));
      Click(Find(D, TPcdList), 100, Form.ScaleValue(150));
      Shot(D, '12-auswahl');
      Click(Find(D, TPcdButton, 'Übernehmen'));
    end);
  Seq := C.Engine.Project.FindItem(Flow.ItemId) as TSequence;
  Check(Length(Seq.Steps) = N + 2, 'zwei Szenen als Schritte');
  C.Undo;
  C.Undo;
  C.Undo;
  Seq := C.Engine.Project.FindItem(Flow.ItemId) as TSequence;
  Check((Length(Seq.Steps) = N) and (Seq.Name <> 'Umbenannt'), 'alles rückgängig');
  Check(C.Engine.IsActive(Flow.ItemId), 'Sequenz läuft weiter');
  Click(Find(Flow, TPcdButton, 'Beenden'));
  Check(not C.Engine.IsActive(Flow.ItemId), 'Sequenz beendet');

  for Item in C.Engine.Project.Flows.ToArray do
    if Item.Kind = ikEffect then
    begin
      Flow.ItemId := Item.Id;
      C.ToggleItem(Item.Id);
      Pump(400);
      Shot(Form, '13-effekt-' + Item.Name);
      if TEffect(Item).Target = etColor then
      begin
        // Dasselbe als Lauflicht Pixel für Pixel
        C.BeginEdit('Lauflicht');
        TEffect(C.Engine.Project.FindItem(Flow.ItemId)).Shape := esChase;
        TEffect(C.Engine.Project.FindItem(Flow.ItemId)).Order := eoAcross;
        C.EndEdit;
        Pump(700);
        Check(C.Engine.IsActive(Flow.ItemId), 'Lauflicht läuft');
        Shot(Form, '13b-lauflicht');
        C.Undo;
        Break;
      end;
    end;
  C.Engine.StartScene(C.Engine.Project.Scenes[4].Id);
  for Item in C.Engine.Project.Flows.ToArray do
    if Item.Kind = ikNodes then
    begin
      Flow.ItemId := Item.Id;
      C.ToggleItem(Item.Id);
      Pump(700);
      Shot(Form, '14-lichtpunkte');
      P := Stage.NodePos(1);
      Drag(Stage, P.X, P.Y, P.X - 120, P.Y - 100);
      Check(TNodeSet(C.Engine.Project.FindItem(Item.Id)).Nodes[1].X < 8.5, 'Lichtpunkt auf der Bühne gezogen');
      C.Undo;
      Check(SameValue(TNodeSet(C.Engine.Project.FindItem(Flow.ItemId)).Nodes[1].X, 9.5, 1E-6), 'Ziehen ist ein Schritt');
      Click(Find(Flow, TPcdColorPicker), Form.ScaleValue(150), Form.ScaleValue(12));
      Check(TNodeSet(C.Engine.Project.FindItem(Flow.ItemId)).Nodes[1].Color <> $0040FF, 'Farbe des Lichtpunkts');
      C.Undo;
      Break;
    end;
  for Item in C.Engine.Project.Flows.ToArray do
    if Item.Kind = ikCueList then
      Flow.ItemId := Item.Id;
  Pump(100);
  N := Length(TCueList(C.Engine.Project.FindItem(Flow.ItemId)).Cues);
  Click(Find(Flow, TPcdButton, 'Bild aufnehmen'));
  Check(Length(TCueList(C.Engine.Project.FindItem(Flow.ItemId)).Cues) = N + 1, 'Bild aufgenommen');
  Check(C.Engine.CueIndex(Flow.ItemId) = N, 'neuer Cue ist aktiv');
  Pump(150);
  Shot(Form, '15-cueliste');
  C.Undo;
  C.Engine.StopAll(0);
  C.SelectAll;
  C.Select([C.Engine.Project.Fixtures[0].Id, C.Engine.Project.Fixtures[1].Id, C.Engine.Project.Fixtures[2].Id]);
  N := C.Engine.Project.Flows.Count;
  WithDialog(
    procedure
    begin
      ShowChaserAssistant(C);
    end,
    procedure(D: TForm)
    begin
      Shot(D, '16-lauflicht');
      Click(Find(D, TPcdButton, 'Anlegen'));
    end);
  Check(C.Engine.Project.Flows.Count = N + 1, 'Lauflicht angelegt');
  C.Undo;
  C.Engine.StopAll(0);

  Writeln('Kontrollpanel');
  Click(Find(Form, TPcdButton, 'Show'));
  Pump(100);
  Show := TShowPanel(Find(Form, TShowPanel));
  Click(Find(Show, TPageTabs), Form.ScaleValue(110), Form.ScaleValue(20));
  Check(Show.Grid.Visible, 'eigene Seite sichtbar');
  P := Show.Grid.CellCenter(0, 0);
  Click(Show.Grid, P.X, P.Y);
  Check(C.Engine.IsActive(C.Engine.Project.Scenes[0].Id), 'Taste startet Szene');
  P := Show.Grid.CellCenter(0, 2);
  Mouse(Show.Grid, WM_LBUTTONDOWN, P.X, P.Y, MK_LBUTTON);
  Check(C.Engine.IsActive(C.Engine.Project.Scenes[1].Id), 'Blitztaste gedrückt');
  // Zweiter Finger bedient gleichzeitig einen Regler
  P := Show.Grid.CellCenter(2, 2);
  Show.Grid.Press(7, P.X, P.Y);
  Check(Abs(C.Engine.ItemLevel(C.Engine.Project.Scenes[3].Id) - 0.5) < 0.1, 'Regler mit zweitem Finger');
  Show.Grid.Release(7);
  Mouse(Show.Grid, WM_LBUTTONUP, P.X, P.Y, 0);
  Check(not C.Engine.IsActive(C.Engine.Project.Scenes[1].Id), 'Blitztaste losgelassen');
  Form.Perform(WM_KEYDOWN, VK_SPACE, 0);
  Pump(700);
  Form.Perform(WM_KEYDOWN, VK_SPACE, 0);
  Pump(1000);
  Shot(Form, '17-kontrollpanel');
  Click(Find(Show, TPcdButton, 'Tasten einrichten'));
  P := Show.Grid.CellCenter(3, 3);
  WithDialog(
    procedure
    begin
      Click(Show.Grid, P.X, P.Y);
    end,
    procedure(D: TForm)
    begin
      TComboBox(Find(D, TComboBox)).ItemIndex := Ord(paTap);
      TEdit(Find(D, TEdit)).Text := 'Takt 2';
      Shot(D, '18-taste');
      Click(Find(D, TPcdButton, 'Übernehmen'));
    end);
  Check(C.Engine.Project.Panels[0].ButtonAt(3, 3) >= 0, 'Taste belegt');
  Drag(Show.Grid, P.X, P.Y, Show.Grid.CellCenter(0, 0).X, Show.Grid.CellCenter(0, 0).Y);
  Check(C.Engine.Project.Panels[0].Buttons[C.Engine.Project.Panels[0].ButtonAt(0, 0)].Action = paTap, 'Taste verschoben');
  Shot(Form, '19-einrichten');
  C.Undo;
  C.Undo;
  Click(Find(Show, TPcdButton, 'Tasten einrichten'));
  Click(Find(Show, TPageTabs), Form.ScaleValue(20), Form.ScaleValue(20));
  C.Engine.StopAll(0);
  C.Engine.Kernel.GrandMaster := 1;
  Pump(100);

  Writeln('Kleines Fenster');
  Form.ClientWidth := 1000;
  Form.ClientHeight := 640;
  Pump(300);
  Shot(Form, '21-klein');
  Form.ClientWidth := 1400;

  Writeln('Große Darstellung (200 %)');
  Click(Find(Form, TPcdButton, 'Abläufe'));
  Form.ScaleForPPI(192);
  Pump(300);
  Shot(Form, '20-ablaeufe-skaliert');
  Check(Abs(Flow.Width - Form.ScaleValue(416)) < 40, 'Bereich ist breit genug');


end;

/// Wählt einen Menüeintrag des Geräteeditors
procedure Menu(D: TForm; const Text: string; Nth: Integer = 0);
var
  I: Integer;
begin
  for I := 0 to D.ComponentCount - 1 do
    if (D.Components[I] is TMenuItem) and Matches(Text, TMenuItem(D.Components[I]).Caption, True) then
    begin
      if Nth = 0 then
      begin
        TMenuItem(D.Components[I]).Click;
        Pump(20);
        Exit;
      end;
      Dec(Nth);
    end;
  raise Exception.Create('Menüeintrag nicht gefunden: ' + Text);
end;

procedure Enter(E: TWinControl; const Text: string);
begin
  E.SetFocus;
  TEdit(E).Text := Text;
  E.Perform(WM_KEYDOWN, VK_RETURN, 0);
  Pump(20);
end;

procedure RunRemoteTests(C: TController);
var
  L: TMidiLink;
  B: TRemoteBinding;
  View: TDeckView;
  M: TDeckModel;
  Sheet, Key: TBitmap;
  P: TPngImage;
  I: Integer;
begin
  Writeln('Fernbedienung');
  Form.Remote.Web.Start('127.0.0.1', 0, '482913');
  // Ein Gerät vortäuschen, damit das Anlernen geprüft werden kann
  Form.Remote.Midi.Clear;
  L := TMidiLink.Create;
  L.Device.Name := 'Testregler';
  L.Mode := mmFree;
  Form.Remote.Midi.Add(L);
  B := Default(TRemoteBinding);
  B.Source := 'midi:note:1:36';
  B.Action := paBlackout;
  C.Engine.Project.SetBinding(B);
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Fernbedienung'));
    end,
    procedure(D: TForm)
    begin
      Pump(350);
      Shot(D, '30-fernbedienung-handy');
      Click(Find(D, TPcdButton, 'X-Touch'));
      Shot(D, '31-fernbedienung-xtouch');
      Click(Find(D, TPcdButton, 'Stream Deck'));
      Shot(D, '32-fernbedienung-streamdeck');
      Click(Find(D, TPcdButton, 'OSC'));
      Shot(D, '37-fernbedienung-osc');
      Click(Find(D, TPcdButton, 'KI'));
      Shot(D, '38-fernbedienung-ki');
      Click(Find(D, TPcdButton, 'MIDI-Geräte'));
      Click(Find(D, TPcdButton, 'Anlernen'));
      Shot(D, '33-fernbedienung-midi');
      Form.Remote.Input('midi:cc:1:7', 0.7);
      Runner.Skip := D;
      Runner.Proc :=
        procedure(E: TForm)
        begin
          Check(E.Caption = Format(Tr('Regler %s') + Tr(' (Kanal %s)'), ['7', '1']), 'Regler erkannt: ' + E.Caption);
          TComboBox(Find(E, TComboBox)).ItemIndex := 10; // Eigenschaft von Geräten
          TComboBox(Find(E, TComboBox)).OnChange(nil);
          Pump(50);
          Shot(E, '34-zuordnung');
          Click(Find(E, TPcdButton, 'Übernehmen'));
          Runner.Proc :=
            procedure(F: TForm)
            begin
              Shot(F, '35-zuordnungen');
              Click(Find(F, TPcdButton, 'Schließen'));
            end;
        end;
    end);

  Check(Length(C.Engine.Project.Bindings) = 2, 'Zuordnung angelegt');
  Check(C.Engine.Project.Bindings[1].Attribute = 'dimmer', 'Dimmer der Auswahl');
  Form.Remote.Input('midi:note:1:36', 1);
  Check(C.Engine.Kernel.Blackout, 'Taste schaltet Blackout');
  Form.Remote.Input('midi:note:1:36', 0);
  Form.Remote.Web.Stop;
  C.Undo;

  // Bild eines Stream Deck
  FindDeckModel($0080, M);
  View := TDeckView.Create(C, M);
  Sheet := TBitmap.Create;
  Key := TBitmap.Create;
  P := TPngImage.Create;
  try
    C.Engine.StartScene(C.Engine.Project.Scenes[1].Id);
    Pump(200);
    Sheet.PixelFormat := pf24bit;
    Sheet.SetSize(5 * 80, 3 * 80);
    for I := 0 to M.KeyCount - 1 do
    begin
      View.DrawKey(I, Key);
      Sheet.Canvas.Draw(4 + I mod 5 * 80, 4 + I div 5 * 80, Key);
    end;
    P.Assign(Sheet);
    P.SaveToFile(Folder + '\36-streamdeck.png');
  finally
    P.Free;
    Key.Free;
    Sheet.Free;
    View.Free;
  end;
end;

procedure RunDeviceTests(C: TController);
var
  Own, Key: string;
  T: TFixtureType;
  Before, W, H: Integer;
begin
  Check(C.Engine.Project.FindFixtureType('Lightmaxx_LEDPar64').FindKind(ckDimmer).MainRange >= 0,
    'Beispielprojekt kennt die Dimmergrenze');
  // Eigene Geräte des Benutzers bleiben unberührt
  Own := TPath.Combine(TPath.GetTempPath, 'pcd6ui_' + NewId);
  C.LoadLibrary([FindAsset('Devices'), Own]);
  Before := C.DeviceLibrary.Types.Count;
  try
    Writeln('Neues Gerät beschreiben');
    WithDialog(
      procedure
      begin
        Click(Find(Form, TPcdButton, 'Gerät hinzufügen'));
      end,
      procedure(A: TForm)
      begin
        Shot(A, '30-assistent');
        Runner.Proc :=
          procedure(D: TForm)
          var
            E: TDeviceForm;
            Bar: TRangeBar;
            Ch: TFixtureChannel;
            P: TPoint;
            Raw: Integer;
          begin
            E := D as TDeviceForm;
            Pump(100);
            Shot(D, '31-editor-leer');
            Menu(D, 'Dimmer, RGB, Strobe');
            Check(E.Device.Channels.Count = 5, 'Vorlage legt Kanäle an');
            Enter(Find(D, TEdit, '', 0), 'Testfirma');
            Enter(Find(D, TEdit, '', 1), 'Kombi-PAR');
            Check(E.Device.Name = 'Kombi-PAR', 'Name übernommen');
            Click(Find(D, TPcdList), 100, D.ScaleValue(20)); // Kanal 1: Dimmer
            Menu(D, 'Dimmer, dann Strobe');
            Pump(300);
            Bar := TRangeBar(Find(D, TRangeBar));
            Ch := E.Device.Channels[0];
            Check(Length(Ch.Ranges) = 2, 'Bereiche angelegt');
            P := Bar.PointOf(189);
            Drag(Bar, P.X + 1, P.Y, Bar.PointOf(150).X + 1, P.Y);
            Check(InRange(Ch.Ranges[0].ValueTo, 148, 152) and
              (Ch.Ranges[1].ValueFrom = Ch.Ranges[0].ValueTo + 1), 'Grenze gezogen, Nachbar geht mit');
            Click(Find(D, TPcdButton, 'Rückgängig'));
            Ch := E.Device.Channels[0];
            Check(Ch.Ranges[0].ValueTo = 189, 'Rückgängig stellt die Grenze wieder her');
            P := Bar.PointOf(220);
            Click(Bar, P.X, P.Y);
            Check(InRange(Bar.Value, 219, 221), 'Klick stellt den Kanalwert ein');
            Click(Find(D, TPcdButton, 'Beginnt hier'));
            Check(InRange(E.Device.Channels[0].Ranges[1].ValueFrom, 219, 221), 'Bereich beginnt hier');
            Pump(300);
            Shot(D, '32-editor-dimmer');
            Raw := C.Engine.Kernel.GetFrame[0][400];
            Check(Raw = 0, 'ohne Test keine Ausgabe');
            TEdit(Find(D, TEdit, '', 10)).Text := '401';
            Shot(D, '32b');
            TCheckBox(Find(D, TCheckBox, '', 2)).Checked := True;
            Pump(300);
            Raw := C.Engine.Kernel.GetFrame[0][400];
            Check(Raw > 180, 'Test gibt den Dimmer am Gerät aus');
            Click(Find(D, TPcdButton, 'Speichern'));
          end;
        Click(Find(A, TPcdButton, 'Neu'));
        Check(C.DeviceLibrary.Types.Count = Before + 1, 'Gerät steht in der Bibliothek');
        Pump(100);
        Shot(A, '33-assistent-neu');
        Click(Find(A, TPcdButton, 'Hinzufügen'));
      end);
    Pump(100);
    Check(C.Engine.Kernel.GetFrame[0][400] = 0, 'Test ist nach dem Schließen beendet');
    Check(C.Engine.Project.Fixtures.Last.FixtureType.Name = 'Kombi-PAR', 'neues Gerät im Projekt');

    Writeln('Gerätetyp im Projekt ändern');
    for T in C.Engine.Project.FixtureTypes do
      if T.Has(ckPan) then
        Key := T.Key;
    C.Select([C.Engine.Project.Fixtures[7].Id]);
    Pump(100);
    Shot(Form, '34-einrichten');
    WithDialog(
      procedure
      begin
        Click(Find(Form, TPcdButton, 'Gerätetyp bearbeiten'));
      end,
      procedure(D: TForm)
      begin
        Pump(200);
        Click(Find(D, TPcdList), 100, D.ScaleValue(20 + 42 * 5)); // Farbrad
        Pump(200);
        Shot(D, '35-editor-farbrad');
        TPcdList(Find(D, TPcdList)).SetSelection(['8'], True); // Gobo 2 drehen
        TPcdList(Find(D, TPcdList)).OnSelect(nil);
        Pump(200);
        Shot(D, '36-editor-drehung');
        Menu(D, 'Freier Platz (ohne Funktion)');
        Runner.Proc :=
          procedure(A: TForm)
          begin
            Shot(A, '37-verwerfen');
            // Fenster schließen erst, wenn der jeweilige Schritt zurückkehrt
            Click(Find(A, TPcdButton, 'Weiter bearbeiten'));
            Runner.Proc :=
              procedure(E: TForm)
              begin
                Check((E = D) and D.Visible, 'nicht gespeicherte Änderungen gehen nicht verloren');
                Click(Find(D, TPcdButton, 'Speichern'));
              end;
          end;
        Runner.Skip := D;
        Click(Find(D, TPcdButton, 'Abbrechen'));
      end);
    T := C.Engine.Project.FindFixtureType(Key);
    Check((T <> nil) and (T.ChannelCount = 19), 'Projekt benutzt den geänderten Typ');
    C.Undo;
    Check(C.Engine.Project.FindFixtureType(Key).ChannelCount = 18, 'im Projekt rückgängig');

    Writeln('Bedienfeld mit Funktionen');
    Click(Find(Form, TPcdButton, 'Programmieren'));
    C.Select([C.Engine.Project.Fixtures[7].Id]);
    C.SetAttribute('dimmer', 1);
    C.SetAttribute('strobe', 0.6);
    C.SetAttribute('gobo2rot:turn', 0.2);
    Pump(300);
    TControlPanel(Find(Form, TControlPanel)).WheelScroll(-1400);
    Pump(200);
    Shot(Form, '38-bedienfeld');

    Writeln('Geräteeditor bei 200 %');
    WithDialog(
      procedure
      begin
        EditDevice(C, C.DeviceLibrary.Find('Ignition_Parsifal500'), demEdit, nil, Key);
      end,
      procedure(D: TForm)
      begin
        W := D.ClientWidth;
        H := D.ClientHeight;
        D.ScaleForPPI(192);
        Pump(400);
        Shot(D, '39-editor-skaliert');
        Check((D.ClientWidth = 2 * W) and (D.ClientHeight = 2 * H), 'Fenster wächst mit');
        Click(Find(D, TPcdButton, 'Abbrechen'));
      end);
  finally
    if TDirectory.Exists(Own) then
      TDirectory.Delete(Own, True);
  end;
end;

/// Einfaches Musikstück: Bassschlag mit 120 BPM
procedure WriteSong(const FileName: string; Seconds: Integer);
const
  Rate = 24000;
var
  F: TFileStream;
  Header: packed record
    Riff: array [0 .. 3] of AnsiChar;
    Size: Integer;
    Wave: array [0 .. 7] of AnsiChar;
    FmtSize: Integer;
    Tag, Channels: Word;
    Rate, Bytes: Integer;
    Align, Bits: Word;
    Data: array [0 .. 3] of AnsiChar;
    DataSize: Integer;
  end;
  Samples: TArray<SmallInt>;
  I: Integer;
  T, H: Double;
begin
  SetLength(Samples, Seconds * Rate);
  for I := 0 to High(Samples) do
  begin
    T := I / Rate;
    H := Frac(T * 2) / 2;
    Samples[I] := Round((0.6 * Exp(-H * 14) * Sin(2 * Pi * 60 * H) + 0.12 * Sin(T * 2 * Pi * 220) * Sin(T * 0.8)) * 32000);
  end;
  Header.Riff := 'RIFF';
  Header.DataSize := Length(Samples) * 2;
  Header.Size := 36 + Header.DataSize;
  Header.Wave := 'WAVEfmt ';
  Header.FmtSize := 16;
  Header.Tag := 1;
  Header.Channels := 1;
  Header.Rate := Rate;
  Header.Bytes := Rate * 2;
  Header.Align := 2;
  Header.Bits := 16;
  Header.Data := 'data';
  F := TFileStream.Create(FileName, fmCreate);
  try
    F.WriteBuffer(Header, SizeOf(Header));
    F.WriteBuffer(Samples[0], Header.DataSize);
  finally
    F.Free;
  end;
end;

procedure RunTimelineTests(C: TController);
var
  Dock: TTimelineDock;
  View: TTimelineView;
  Id, A, B, Song: string;
  R: TRect;
  P: TPoint;
  Clip, Other: TClip;
  N, X, Y: Integer;
  Flow: TFlowPanel;
  Edit: TEdit;
  Before: Double;

  function T: TTimeline;
  begin
    Result := C.Engine.Project.FindItem(Id) as TTimeline;
  end;

begin
  Writeln('Zeitleiste');
  C.Engine.AudioDevice := SilentDevice;
  Click(Find(Form, TPcdButton, 'Abläufe'));
  Id := C.CreateItem(ikTimeline).Id;
  Flow := TFlowPanel(Find(Form, TFlowPanel));
  // Auswahl über die Liste: die Zeitleiste ist der letzte Eintrag
  TPcdList(Find(Form, TPcdList)).SetSelection([Id], True);
  TPcdList(Find(Form, TPcdList)).OnSelect(nil);
  Pump(150);
  Dock := TTimelineDock(Find(Form, TTimelineDock));
  View := Dock.View;
  Check(Flow.ItemId = Id, 'Zeitleiste ausgewählt');
  Shot(Form, '50-zeitleiste-leer');

  // Szene aus der Liste auf die erste Spur ziehen
  P := Dock.Items.ScreenToClient(View.ClientToScreen(Point(View.TimeX(2000), View.TrackMiddle(0))));
  Drag(Dock.Items, 60, Form.ScaleValue(66), P.X, P.Y);
  Check(Length(T.Tracks[0].Clips) = 1, 'Szene aus der Liste gezogen');
  Check(C.UndoText.StartsWith(T.Name) and (C.UndoText.Length > T.Name.Length + 5), 'ein Schritt zum Zurücknehmen');
  A := T.Tracks[0].Clips[0].Id;
  Check((Length(View.SelectedClips) = 1) and (View.SelectedClips[0] = A), 'neuer Block ist markiert');
  View.SnapActive := False;
  View.Zoom(3, View.TimeX(0));

  // Einblenddauer mit der Maus
  T.GetClip(A, Clip);
  R := View.ClipBounds(A);
  X := View.TimeX(Clip.StartMs + Clip.FadeInMs);
  Drag(View, X, R.Top + 5, View.TimeX(Clip.StartMs + 1800), R.Top + 5);
  T.GetClip(A, Other);
  Check(Abs(Other.FadeInMs - 1800) < 60, Format('Einblenddauer gezogen: %d ms', [Other.FadeInMs]));
  Check((Other.StartMs = Clip.StartMs) and (Other.LengthMs = Clip.LengthMs), 'Block bleibt dabei liegen');
  X := View.TimeX(Other.EndMs - Other.FadeOutMs);
  Drag(View, X, R.Top + 5, View.TimeX(Other.EndMs - 700), R.Top + 5);
  T.GetClip(A, Clip);
  Check(Abs(Clip.FadeOutMs - 700) < 60, Format('Ausblenddauer gezogen: %d ms', [Clip.FadeOutMs]));
  C.Undo;
  T.GetClip(A, Clip);
  Check(Clip.FadeOutMs = Other.FadeOutMs, 'rückgängig');

  // Länge und Lage
  R := View.ClipBounds(A);
  Y := R.CenterPoint.Y + 6;
  Drag(View, R.Right - 2, Y, View.TimeX(Clip.StartMs + 4000), Y);
  T.GetClip(A, Clip);
  Check(Abs(Clip.LengthMs - 4000) < 60, Format('Länge gezogen: %d ms', [Clip.LengthMs]));
  R := View.ClipBounds(A);
  Drag(View, R.CenterPoint.X, Y, R.CenterPoint.X + View.TimeX(3000) - View.TimeX(2000), View.TrackMiddle(1));
  Check((T.Tracks[0].Clips = nil) and (Length(T.Tracks[1].Clips) = 1), 'auf die zweite Spur gezogen');
  T.GetClip(A, Other);
  Check(Abs(Other.StartMs - Clip.StartMs - 1000) < 60, 'und eine Sekunde später');

  // Zweiter Block: Überlappung wird zur Überblendung
  B := C.AddClip(Id, C.Engine.Project.Scenes[2].Id, 1, Other.EndMs + 1000);
  Pump(50);
  R := View.ClipBounds(B);
  Y := R.CenterPoint.Y + 6;
  Drag(View, R.Left + 30, Y, R.Left + 30 - (View.TimeX(2000) - View.TimeX(0)), Y);
  T.GetClip(B, Clip);
  T.GetClip(A, Other);
  Check((Clip.StartMs < Other.EndMs) and (Clip.FadeInMs = Other.EndMs - Clip.StartMs), 'überlappende Blöcke blenden über');

  // Einrasten am Ende des Nachbarn
  View.SnapActive := True;
  R := View.ClipBounds(B);
  Drag(View, R.Left + 40, Y, View.TimeX(Other.EndMs) + 43, Y);
  T.GetClip(B, Clip);
  Check(Clip.StartMs = Other.EndMs, 'rastet am Nachbarn ein');

  Writeln('Musik');
  Song := TPath.Combine(Folder, 'testlied.wav');
  WriteSong(Song, 24);
  View.InsertMusic([Song], Point(0, 0), False);
  Pump(500);
  Check((Length(T.Tracks[2].Clips) = 1) and (T.Tracks[2].Clips[0].LengthMs = 24000), 'Musik auf der Musikspur');
  View.ShowAll;
  Click(Find(Flow, TPcdButton, 'Takt erkennen'));
  Check(Abs(T.Bpm - 120) < 0.1, Format('Takt erkannt: %.2f BPM', [T.Bpm]));
  C.AddClip(Id, C.Engine.Project.Flows[0].Id, 0, 10000);
  View.Seek(12000);
  View.AddMarker;
  Pump(100);
  Click(View, View.TimeX(1500), View.TrackMiddle(2) + 8);
  Shot(Form, '51-zeitleiste');

  Writeln('Musik in allen Zoomstufen verschieben');
  // Früher: Division durch null, wenn der Rand zwischen zwei Pixeln lag
  View.SnapActive := False;
  for N := 0 to 11 do
  begin
    View.Zoom(IfThen(N < 6, 0.83, 1.37), View.TimeX(0));
    Clip := T.Tracks[2].Clips[0];
    R := View.ClipBounds(Clip.Id);
    X := Min(View.Width - 200, Max(R.Left, 0) + 180);
    Mouse(View, WM_LBUTTONDOWN, X, View.TrackMiddle(2) + 8, MK_LBUTTON);
    for Y := 1 to 40 do
    begin
      Mouse(View, WM_MOUSEMOVE, X + Y, View.TrackMiddle(2) + 8, MK_LBUTTON);
      View.Repaint;
    end;
    Mouse(View, WM_LBUTTONUP, X + 40, View.TrackMiddle(2) + 8, 0);
    View.Repaint;
    if T.Tracks[2].Clips[0].StartMs <> Clip.StartMs then
      C.Undo;
  end;
  Check(T.Tracks[2].Clips[0].StartMs = 0, 'ohne Fehler verschoben und zurückgenommen');
  View.SnapActive := True;
  View.ShowAll;

  Writeln('Suche in der Liste');
  Edit := TEdit(Find(Dock, TEdit));
  N := Dock.Items.Count;
  Edit.SetFocus;
  Edit.Text := AnsiUpperCase(C.Engine.Project.Scenes[0].Name);
  Pump(50);
  Check((Dock.Items.Count >= 2) and (Dock.Items.Count < N), Format('%d statt %d Zeilen', [Dock.Items.Count, N]));
  P := Dock.ScreenToClient(Edit.ClientToScreen(Point(Edit.Width, Edit.Height)));
  Check((P.X > Dock.Width * 3 div 4) and (P.X <= Dock.Width) and (P.Y > Dock.Height * 3 div 4) and
    (P.Y <= Dock.Height), Format('Suchfeld steht sichtbar rechts unten: %d, %d', [P.X, P.Y]));
  Shot(Form, '57-suche');
  Edit.Text := 'gibt es nicht';
  Check(Dock.Items.Count = 0, 'nichts gefunden');
  Edit.Text := Tr('Sequenz').ToLower;
  Check(Dock.Items.Count > 1, 'auch nach der Art');
  PostMessage(Edit.Handle, WM_KEYDOWN, VK_ESCAPE, 0);
  Pump(50);
  Check((Edit.Text = '') and (Dock.Items.Count = N), 'Esc leert die Suche');
  Form.ActiveControl := nil;

  Writeln('Abspielen');
  View.Seek(4000);
  Click(Find(Dock, TPcdButton, 'Abspielen'));
  Pump(900);
  Check(C.Engine.TimelinePlaying(Id), 'läuft');
  Check(InRange(View.Position, 4300, 5100), Format('Stelle nach 0,9 s: %.0f ms', [View.Position]));
  Shot(Form, '52-zeitleiste-laeuft');
  Click(View, View.TimeX(8000), Form.ScaleValue(28));
  Check(InRange(View.Position, 7950, 8300), Format('Klick auf das Lineal springt: %.0f ms', [View.Position]));
  Click(Find(Dock, TPcdButton, 'Abspielen'));
  Before := View.Position;
  Pump(300);
  Check(not C.Engine.TimelinePlaying(Id) and SameValue(View.Position, Before, 1), 'Pause hält an');
  Click(Find(Form, TPcdButton, 'Show'));
  Pump(200);
  Check(Find(Form, TTransportBar).Visible and not Dock.Visible, 'im Bereich Show gibt es eine kleine Leiste');
  Shot(Form, '53-show-leiste');
  Click(Find(Form, TPcdButton, 'Abläufe'));
  Pump(150);
  Check(Dock.Visible, 'zurück zur Zeitleiste');
  Click(Find(Dock, TPcdButton, 'Beenden'));
  Pump(100);
  Check(not C.Engine.IsActive(Id), 'beendet');

  Writeln('Aufnahme');
  Click(View, 40, View.TrackMiddle(0));
  N := Length(T.Tracks[0].Clips);
  View.Seek(1000);
  Click(Find(Dock, TPcdButton, 'Aufnehmen'));
  Pump(500);
  C.ToggleItem(C.Engine.Project.Scenes[0].Id);
  Pump(700);
  C.ToggleItem(C.Engine.Project.Scenes[0].Id);
  Pump(200);
  Shot(Form, '54-aufnahme');
  Click(Find(Dock, TPcdButton, 'Aufnehmen'));
  Check(Length(T.Tracks[0].Clips) = N + 1, 'gestartete Szene ist ein Block geworden');
  Check(InRange(T.Tracks[0].Clips[0].LengthMs, 600, 1000), Format('Länge %d ms', [T.Tracks[0].Clips[0].LengthMs]));
  View.Stop;

  Writeln('Tasten und Spuren');
  View.HandleKey(Ord('A'), [ssCtrl]);
  N := Length(View.SelectedClips);
  Check(N = 5, 'Strg+A markiert alle Blöcke');
  View.HandleKey(VK_DELETE, []);
  Check(T.LengthMs = 0, 'Entf löscht');
  C.Undo;
  Check(T.LengthMs = 24000, 'wieder da');
  Click(View, View.TimeX(6000), View.TrackMiddle(2) + 8);
  View.Seek(5000);
  View.HandleKey(Ord('S'), []);
  Check(Length(T.Tracks[2].Clips) = 2, 'S teilt die Musik');
  C.Undo;
  Click(Find(Dock, TPcdButton, 'Weitere Lichtspur'));
  Check((Length(T.Tracks) = 4) and not T.Tracks[2].Audio, 'weitere Lichtspur');
  Click(View, Form.ScaleValue(150), View.TrackMiddle(3) - Form.ScaleValue(22));
  Check(T.Tracks[3].Muted, 'Musik stumm');
  N := T.Tracks[0].Height;
  Drag(View, 40, Form.ScaleValue(36 + N), 40, Form.ScaleValue(36 + N + 30));
  Check(T.Tracks[0].Height = N + 30, Format('Spurhöhe gezogen: %d', [T.Tracks[0].Height]));
  Drag(View, View.TimeX(2000), 5, View.TimeX(6000), 5);
  Check(T.Loop and (T.LoopToMs - T.LoopFromMs = 4000), Format('Wiederholung aufgezogen: %d bis %d', [T.LoopFromMs, T.LoopToMs]));

  Writeln('Eigenschaften des Blocks');
  R := View.ClipBounds(B);
  Click(View, R.CenterPoint.X, R.CenterPoint.Y + 6);
  Pump(100);
  Edit := TEdit(Find(Flow, TEdit, '', 4)); // Name, Ausblenden, Beginn, Länge, Einblenden
  Edit.SetFocus;
  Edit.Text := '1,25';
  Edit.Perform(WM_KEYDOWN, VK_RETURN, 0);
  Pump(50);
  T.GetClip(B, Clip);
  Check(Clip.FadeInMs = 1250, Format('Einblenden als Zahl: %d', [Clip.FadeInMs]));
  Shot(Form, '55-block');

  Writeln('Große Darstellung (200 %)');
  Form.ScaleForPPI(192);
  Pump(200);
  View.ShowAll;
  Pump(100);
  Shot(Form, '56-skaliert');
  C.NewProject;
  Pump(100);
  Check(not Dock.Visible, 'neues Projekt: Zeitleiste ist weg');
  DeleteFile(Song);
end;

procedure RunExtraTests(C: TController);
var
  D: TForm;
  Grid: TChannelGrid;
  F: TFixture;
  Pan, Dimmer: TFixtureChannel;
  Id, Song, Audio: string;
  P: TPoint;
  N, Before: Integer;
  Flow: TFlowPanel;
  S: TPcdSlider;
  Item: TShowItem;
  Dmx: TFunc<TFixtureChannel, Integer>;
  Area: TComboBox;
  K: Integer;
  Stage: TStageView;

begin
  Dmx :=
    function(Channel: TFixtureChannel): Integer
    var
      Head: TFixture;
    begin
      Head := C.Engine.Project.FindFixture(Id);
      Result := C.Engine.Kernel.GetFrame[Head.Universe][Head.Address + Channel.Offset];
    end;
  Writeln('Taskleiste');
  Check(GetWindow(Form.Handle, GW_OWNER) = 0, 'Hauptfenster gehört keinem anderen Fenster');
  Check(GetWindowLong(Form.Handle, GWL_EXSTYLE) and WS_EX_APPWINDOW <> 0, 'steht in der Taskleiste');

  Writeln('Kanalübersicht');
  F := C.Engine.Project.Fixtures[0];
  C.Engine.SetAttribute(F.Id, 'dimmer', 0.5);
  C.Engine.SetAttribute(F.Id, 'r', 1);
  Pump(100);
  Click(Find(Form, TPcdButton, 'Kanalübersicht'));
  Pump(250);
  D := Screen.ActiveCustomForm as TForm;
  Check(D is TChannelForm, 'Fenster offen');
  Grid := TChannelForm(D).Grid;
  Check(Grid.ShownCount = 512, 'alle 512 Kanäle');
  Check((Grid.Info(F.Address).Device = F.Name) and (Grid.Info(F.Address).Channel <> ''),
    'Kanal heißt "' + Grid.Info(F.Address).Channel + '"');
  Shot(D, '70-kanaele');
  P := Grid.TileRect(F.Address).CenterPoint;
  Mouse(Grid, WM_MOUSEMOVE, P.X, P.Y, 0);
  Check(Grid.HotText.Contains(F.Name), Grid.HotText);
  Click(Grid, P.X, P.Y);
  Check(C.IsSelected(F.Id), 'Klick wählt das Gerät aus');
  TCheckBox(Find(D, TCheckBox)).Checked := True;
  Pump(50);
  Check((Grid.ShownCount > 0) and (Grid.ShownCount < 512), Format('%d belegte Kanäle', [Grid.ShownCount]));
  Before := Grid.ShownCount;
  TEdit(Find(D, TEdit)).Text := 'dimmer';
  Pump(150);
  Check((Grid.ShownCount > 0) and (Grid.ShownCount < Before), Format('%d Kanäle mit "dimmer"', [Grid.ShownCount]));
  Shot(D, '71-kanaele-suche');
  D.ScaleForPPI(192);
  Pump(100);
  Shot(D, '72-kanaele-skaliert');
  Click(Find(Form, TPcdButton, 'Kanalübersicht'));
  Pump(100);
  Check(Screen.FormCount = 1, 'zweiter Klick schließt das Fenster');
  C.ClearDirect;

  Writeln('Kalibrieren');
  Id := '';
  for F in C.Engine.Project.Fixtures do
    if F.CanCalibrate and (Id = '') then
      Id := F.Id;
  F := C.Engine.Project.FindFixture(Id);
  Pan := F.FixtureType.FindKind(ckPan);
  Dimmer := F.FixtureType.FindKind(ckDimmer);
  C.Select([Id]);
  Pump(500); // eingestellte Werte vom Schritt davor blenden noch aus
  Shot(Form, '73-eigenschaften');
  Before := Dmx(Pan);
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Kalibrieren'));
    end,
    procedure(D: TForm)
    var
      Field: TWinControl;
      W: Integer;
    begin
      Click(Find(D, TPcdButton, 'Neu'));
      Field := Find(D, TPcdXYPad); // der erste Nachbar davor ist das Eckenfeld
      Field := TWinControl(Field.Parent.Controls[Field.Parent.ControlCount - 1]);
      for W := 0 to D.ControlCount - 1 do
        if D.Controls[W].ClassName = 'TCornerField' then
          Field := TWinControl(D.Controls[W]);
      W := Field.Width - 1;
      Drag(Field, W div 4, W div 4, W div 10, W div 5);
      Check(Abs(Dmx(Pan) - 25) <= 1, Format('Scheinwerfer fährt mit: Pan %d', [Dmx(Pan)]));
      if Dimmer <> nil then
        Check(Dmx(Dimmer) > 0, 'Lampe ist an');
      Drag(Field, W * 3 div 4, W * 3 div 4, W * 9 div 10, W * 8 div 10);
      Check(Abs(Dmx(Pan) - 230) <= 1, Format('dritte Ecke: Pan %d', [Dmx(Pan)]));
      Drag(Field, W div 2, W div 2, W * 6 div 10, W * 4 div 10); // fünfter Punkt
      Pump(100);
      Shot(D, '74-kalibrieren');
      Click(Find(D, TPcdXYPad), 0, 0);
      Check(Abs(Dmx(Pan) - 25) <= 1, Format('Probefahrt oben links: Pan %d', [Dmx(Pan)]));
      Click(Find(D, TPcdButton, 'Übernehmen'));
    end);
  F := C.Engine.Project.FindFixture(Id);
  Check((Length(F.Calibrations) = 1) and (F.Calibration = 0), 'Bereich gespeichert und aktiv');
  Check(Abs(F.Calibrations[0].Pan[0] - 0.1) < 0.01, 'Ecke liegt dort, wo sie hingezogen wurde');
  Check((Abs(F.Calibrations[0].PanCenter - 0.1) < 0.02) and (Abs(F.Calibrations[0].TiltCenter + 0.1) < 0.02), 'fünfter Punkt gespeichert');
  if Dimmer <> nil then
    Check(Dmx(Dimmer) = 0, 'Lampe ist wieder aus');
  C.Engine.SetAttribute(Id, 'pan', 0);
  C.Engine.SetAttribute(Id, 'tilt', 0);
  C.SetColor(TRGB.Create(1, 1, 1));
  C.Engine.SetAttribute(Id, 'dimmer', 1);
  Pump(100);
  Stage := TStageView(Find(Form, TStageView));
  F := C.Engine.Project.FindFixture(Id);
  P := Stage.FixturePos(F);
  Check((P.X - Stage.BeamPos(F, 0, 0.5).X = Stage.BeamPos(F, 1, 0.5).X - P.X) and (Stage.BeamPos(F, 0, 0).X < P.X) and
    (Stage.BeamPos(F, 0, 0).Y < P.Y) and (Abs(Stage.BeamPos(F, 0.5, 0.5).X - P.X) <= 1) and
    (Abs((P.Y - Stage.BeamPos(F, 0.3, 0).Y) - (P.X - Stage.BeamPos(F, 0, 0.8).X)) <= 1),
    'Lichtkegel bewegt sich im Quadrat um das Gerät');
  Check(Abs(Dmx(Pan) - 25) <= 1, Format('Pan 0 fährt zur Ecke: %d', [Dmx(Pan)]));
  Shot(Form, '75-kalibriert');

  // Bühnenkalibrierung: immer da, nicht löschbar, reicht über die Ecken hinaus
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Kalibrieren'));
    end,
    procedure(D: TForm)
    var
      List: TPcdList;
      W, H: Integer;
    begin
      List := nil;
      for W := 0 to D.ComponentCount - 1 do
        if (D.Components[W] is TPcdList) and (Length(TPcdList(D.Components[W]).Items) = 4) then
          List := TPcdList(D.Components[W]);
      Check(List <> nil, 'Liste: ohne, Bühnenkalibrierung, Zusatzpunkte, eigener Bereich');
      if List = nil then
        Exit;
      Click(List, 40, List.Height * 3 div 10);
      H := 0;
      while (List.SelectedId <> IntToStr(StageAreaIndex)) and (H < List.Height) do
      begin
        Click(List, 40, H);
        Inc(H, 10);
      end;
      Check(List.SelectedId = IntToStr(StageAreaIndex), 'Bühnenkalibrierung gewählt');
      Check(not Find(D, TPcdButton, 'Löschen').Enabled, 'nicht löschbar');
      Check(TPcdXYPad(Find(D, TPcdXYPad)).Extra = 0.75, 'darf 75 % über die Ecken hinaus');
      Shot(D, '74b-buehnenkalibrierung');
      D.ScaleForPPI(192);
      Pump(100);
      Shot(D, '74c-buehnenkalibrierung-skaliert');
      D.ScaleForPPI(96);
      Pump(50);
      Click(Find(D, TPcdButton, 'Übernehmen'));
    end);
  Check(C.Engine.Project.FindFixture(Id).CanAim, 'Bühnenkalibrierung aktiv');
  // Noch einmal öffnen: Beim Einstellen darf die aktive Kalibrierung nicht mitrechnen
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Kalibrieren'));
    end,
    procedure(D: TForm)
    var
      List: TPcdList;
      Field: TWinControl;
      W, H: Integer;
      Cal: TCalibration;
    begin
      Cal := C.Engine.Project.FindFixture(Id).StageArea;
      List := nil;
      Field := nil;
      for W := 0 to D.ComponentCount - 1 do
        if D.Components[W].ClassName = 'TCornerField' then
          Field := TWinControl(D.Components[W])
        else if (D.Components[W] is TPcdList) and (Length(TPcdList(D.Components[W]).Items) = 4) then
          List := TPcdList(D.Components[W]);
      W := Field.Width - 1;
      Click(Field, Round(Cal.Pan[2] * W), Round(Cal.Tilt[2] * W));
      Check(Abs(Dmx(Pan) - Cal.Pan[2] * 255) <= 1.5, Format('Ecke 3 roh angefahren: Pan %d, eingestellt %.0f', [Dmx(Pan),
        Cal.Pan[2] * 255]));
      Check(C.IsRawAim(C.Engine.Project.FindFixture(Id)), 'Ansicht zeigt die rohe Stellung');
      H := 0;
      while (List.SelectedId <> '-3') and (H < List.Height) do
      begin
        Click(List, 40, H);
        Inc(H, 10);
      end;
      Check(List.SelectedId = '-3', 'Zusatzpunkte gewählt');
      Click(Field, 0, 0);
      Click(Field, W, W);
      SendMessage(Field.Handle, WM_KEYDOWN, VK_LEFT, 0);
      Pump(50);
      Shot(D, '74d-zusatzpunkte');
      D.ScaleForPPI(192);
      Pump(100);
      Shot(D, '74e-zusatzpunkte-skaliert');
      D.ScaleForPPI(96);
      Pump(50);
      Click(Find(D, TPcdButton, 'Übernehmen'));
    end);
  Check(C.Engine.Project.FindFixture(Id).CanAim and C.Engine.Project.FindFixture(Id).SecondReady, 'Zusatzpunkte gespeichert');
  C.Undo;
  Check(C.Engine.Project.FindFixture(Id).CanAim and not C.Engine.Project.FindFixture(Id).SecondReady, 'Zusatzpunkte rückgängig');
  Pan := C.Engine.Project.FindFixture(Id).FixtureType.FindKind(ckPan);
  C.Select([Id]);
  Click(Find(Form, TPcdButton, 'Programmieren'));
  Pump(100);
  Click(Find(Form, TPcdXYPad), 3, 100);
  Pump(100);
  Check(C.Engine.GetAttribute(Id, 'pan') < -0.4, 'über die Ecke hinaus');
  Shot(Form, '79c-buehnenkalibrierung');
  // Räumliche Ansicht
  Click(Stage, Stage.SwitchRect.Right - 5, Stage.SwitchRect.CenterPoint.Y);
  Check(Stage.View3D, '3D eingeschaltet');
  Pump(200);
  Shot(Form, '79d-3d');
  F := C.Engine.Project.FindFixture(Id);
  P := Stage.Space.PointOf(PositionOf(F));
  DragRight(Stage, Stage.Width div 2, 20, Stage.Width div 2 + 60, 30);
  Pump(100);
  Check(P <> Stage.Space.PointOf(PositionOf(F)), 'rechte Taste dreht');
  P := Stage.Space.PointOf(PositionOf(F));
  Drag(Stage, 3, 60, Stage.Width - 3, Stage.Height - 3);
  Check((Length(C.SelectedFixtures) > 1) and (P = Stage.Space.PointOf(PositionOf(F))), 'linke Taste wählt mit dem Rahmen aus, ohne zu drehen');
  C.Select([]);
  Click(Stage, P.X, P.Y);
  Check(C.IsSelected(Id), 'Klick in 3D wählt das Gerät');
  Shot(Form, '79e-3d-gedreht');
  for K := 0 to F.FixtureType.Channels.Count - 1 do
    if F.FixtureType.Channels[K].Kind = ckGobo1 then
      for N := 0 to High(F.FixtureType.Channels[K].Ranges) do
        if (F.FixtureType.Channels[K].Ranges[N].Image <> '') and (N > 0) then
        begin
          C.Engine.SetAttribute(Id, F.FixtureType.Channels[K].Key, F.FixtureType.Channels[K].SelectValue(N));
          C.Engine.SetAttribute(Id, 'pan', 0.5);
          C.Engine.SetAttribute(Id, 'tilt', 0.7);
          Pump(100);
          Shot(Form, Format('79i-gobo-%d', [N]));
          if N >= 4 then
            Break;
        end;
  Click(Stage, Stage.SwitchRect.Left + 5, Stage.SwitchRect.CenterPoint.Y);
  Check(not Stage.View3D, 'wieder Draufsicht');
  // Zwei Geräte, eines davon ohne Kalibrierung: Farben zeigen, wer eine Stelle erreicht
  for F in C.Engine.Project.Fixtures do
    if F.CanCalibrate and (F.Id <> Id) then
      C.Select([Id, F.Id]);
  Pump(100);
  Shot(Form, '79f-zwei-erreichbar');
  C.Select([Id]);
  WithDialog(
    procedure
    begin
      EditBeams(C);
    end,
    procedure(D: TForm)
    begin
      Shot(D, '79g-strahl');
      Click(Find(D, TPcdButton, 'Übernehmen'));
    end);
  Check(C.Engine.Project.FindFixture(Id).PanRange = 540, 'Winkel übernommen');
  C.Undo;
  C.Select([C.Engine.Project.Fixtures[0].Id]);
  WithDialog(
    procedure
    begin
      EditBeams(C);
    end,
    procedure(D: TForm)
    begin
      Click(Find(D, TPcdButton, 'zum Publikum'));
      D.ScaleForPPI(120);
      Pump(50);
      Shot(D, '79h-strahl-fest');
      Click(Find(D, TPcdButton, 'Übernehmen'));
    end);
  Check(C.Engine.Project.Fixtures[0].Aimed and (C.Engine.Project.Fixtures[0].AimTilt = 45), 'Richtung übernommen');
  C.Undo;
  C.Select([Id]);
  C.Undo;
  Check(C.Engine.Project.FindFixture(Id).Calibration = 0, 'Bühnenkalibrierung rückgängig');
  Pan := C.Engine.Project.FindFixture(Id).FixtureType.FindKind(ckPan);

  // Umschalten über die Auswahlliste, dann unter "Programmieren" bedienen
  for N := 0 to 5 do
  begin
    if TPcdButton(Find(Form, TPcdButton, 'Einrichten')).Down = False then
      Click(Find(Form, TPcdButton, 'Einrichten'));
    Pump(50);
    Area := nil;
    for K := 0 to Form.ComponentCount - 1 do
      if (Form.Components[K] is TComboBox) and (TComboBox(Form.Components[K]).Items.IndexOf(Format(Tr('Bereich %d'), [1])) >= 0) then
        Area := TComboBox(Form.Components[K]);
    Check((Area <> nil) and Area.Enabled, 'Auswahlliste nennt den Bereich');
    SendMessage(Area.Handle, CB_SETCURSEL, N mod 2 * 2, 0); // 1 wäre die Bühnenkalibrierung
    SendMessage(Area.Parent.Handle, WM_COMMAND, MakeWParam(GetDlgCtrlID(Area.Handle), CBN_SELCHANGE), Area.Handle);
    Pump(50);
    Check(C.Engine.Project.FindFixture(Id).Calibration = N mod 2 - 1, Format('Bereich umgeschaltet auf %d', [N mod 2]));
    Click(Find(Form, TPcdButton, 'Programmieren'));
    Pump(100);
    Click(Find(Form, TPcdXYPad), 0, 0);
    Pump(100);
    Check(Abs(Dmx(Pan) - 25 * (N mod 2)) <= 1, Format('Programmieren, Ecke oben links: Pan %d', [Dmx(Pan)]));
    Check(TPcdXYPad(Find(Form, TPcdXYPad)).HasArea = (N mod 2 = 1), 'Fläche zeigt, ob ein Bereich gilt');
  end;
  Drag(Find(Form, TPcdXYPad), 0, 0, 150, 60);
  Pump(100);
  Shot(Form, '79-programmieren-bereich');
  for F in C.Engine.Project.Fixtures do
    if F.CanCalibrate and (F.Id <> Id) then
      C.Select([Id, F.Id]);
  Pump(100);
  Check(TPcdXYPad(Find(Form, TPcdXYPad)).Note = Format(Tr('Bereich %d'), [1]) + '  ·  ' + Format(Tr('%d von %d ohne Bereich'), [1, 2]),
    TPcdXYPad(Find(Form, TPcdXYPad)).Note);
  Shot(Form, '79b-zwei-geraete');
  C.Select([Id]);
  Click(Find(Form, TPcdButton, 'Einrichten'));
  // Aufeinanderfolgende Änderungen sind ein Schritt; der letzte macht das Kalibrieren rückgängig
  while C.Engine.Project.FindFixture(Id).Calibration >= 0 do
    C.Undo;
  if C.Engine.Project.FindFixture(Id).Calibrations <> nil then
    C.Undo;
  Check(C.Engine.Project.FindFixture(Id).Calibrations = nil, 'rückgängig');
  // Rückgängig ersetzt das Projekt samt Gerätetypen
  Pan := C.Engine.Project.FindFixture(Id).FixtureType.FindKind(ckPan);
  C.Engine.SetAttribute(Id, 'pan', 0);
  Pump(100);
  Check(Dmx(Pan) = 0, 'wieder ganzer Bereich');
  C.ClearDirect;
  Pump(500);
  Check(Dmx(Pan) = Before, Format('alles wie vorher: %d, %d', [Dmx(Pan), Before]));
  WithDialog(
    procedure
    begin
      ShowCalibration(C, []);
    end,
    procedure(D: TForm)
    begin
      Click(Find(D, TPcdButton, 'Neu'));
      D.ScaleForPPI(192);
      Pump(100);
      Shot(D, '76-kalibrieren-skaliert');
      Click(Find(D, TPcdButton, 'Abbrechen'));
    end);
  Check(C.Engine.Project.FindFixture(Id).Calibrations = nil, 'Abbrechen ändert nichts');

  Writeln('Audioszene');
  C.Engine.AudioDevice := SilentDevice;
  Song := TPath.Combine(Folder, 'gong.wav');
  WriteSong(Song, 6);
  Click(Find(Form, TPcdButton, 'Abläufe'));
  Audio := C.AddAudioScenes([Song]);
  TPcdList(Find(Form, TPcdList)).SetSelection([Audio], True);
  TPcdList(Find(Form, TPcdList)).OnSelect(nil);
  Pump(150);
  Flow := TFlowPanel(Find(Form, TFlowPanel));
  Check(Flow.ItemId = Audio, 'ausgewählt');
  S := TPcdSlider(Find(Flow, TPcdSlider, 'Panorama'));
  Click(S, S.Width - 2, S.Height - Form.ScaleValue(12));
  Check(TAudioScene(C.Engine.Project.FindItem(Audio)).Pan > 0.9, 'Panorama ganz rechts');
  S := TPcdSlider(Find(Flow, TPcdSlider, 'Grundlautstärke'));
  Click(S, S.Width div 2, S.Height - Form.ScaleValue(12));
  Check(Abs(TAudioScene(C.Engine.Project.FindItem(Audio)).Volume - 0.5) < 0.1, 'halbe Lautstärke');
  for N := 0 to 1 do
  begin
    TEdit(Find(Flow, TEdit, '', 1 + N)).SetFocus; // Name, Einblenden, Ausblenden
    TEdit(Find(Flow, TEdit, '', 1 + N)).Text := IfThen(N = 0, '0,5', '2');
    TEdit(Find(Flow, TEdit, '', 1 + N)).Perform(WM_KEYDOWN, VK_RETURN, 0);
    Pump(50);
  end;
  Item := C.Engine.Project.FindItem(Audio);
  Check((Item.FadeMs = 500) and (Item.ReleaseMs = 2000), Format('Blenden: %d und %d ms', [Item.FadeMs, Item.ReleaseMs]));
  Click(Find(Flow, TPcdButton, 'Starten'));
  Pump(500);
  Check(C.Engine.IsActive(Audio), 'läuft');
  Shot(Form, '77-audioszene');
  Click(Find(Flow, TPcdButton, 'Beenden'));
  Check(not C.Engine.IsActive(Audio) and (C.Engine.EndingCount = 1), 'beendet und blendet aus');
  Click(Find(Form, TPcdButton, 'Show'));
  Pump(150);
  Shot(Form, '78-show');
  C.NewProject;
  DeleteFile(Song);
  Dmx := nil; // löst den Selbstbezug der Hilfsfunktion
end;

/// Vergleicht, was wirklich im Fenster steht, mit einem frisch gezeichneten Bild
function StaleShare(W: TWinControl): Double;
var
  Seen, Fresh: TBitmap;
  DC: HDC;
  X, Y, N: Integer;
begin
  Seen := TBitmap.Create;
  Fresh := TBitmap.Create;
  try
    Seen.PixelFormat := pf24bit;
    Fresh.PixelFormat := pf24bit;
    Seen.SetSize(W.ClientWidth, W.ClientHeight);
    Fresh.SetSize(W.ClientWidth, W.ClientHeight);
    DC := GetDC(W.Handle);
    BitBlt(Seen.Canvas.Handle, 0, 0, Seen.Width, Seen.Height, DC, 0, 0, SRCCOPY);
    ReleaseDC(W.Handle, DC);
    Fresh.Canvas.Lock;
    W.PaintTo(Fresh.Canvas, 0, 0);
    Fresh.Canvas.Unlock;
    N := 0;
    for Y := 0 to Seen.Height div 2 - 1 do
      for X := 0 to Seen.Width div 2 - 1 do
        Inc(N, Ord(Seen.Canvas.Pixels[X * 2, Y * 2] <> Fresh.Canvas.Pixels[X * 2, Y * 2]));
    Result := N * 4 / Max(1, Seen.Width * Seen.Height);
  finally
    Fresh.Free;
    Seen.Free;
  end;
end;

procedure RunPixelTests(C: TController);
var
  F: TFixture;
  Panel: TControlPanel;
  I, N: Integer;
  Worst: Double;
  Stage: TStageView;
  Map: TPcdPixelMap;
  T, Bar: TFixtureType;
  O: TAddFixtureOptions;
  Scene: TScene;
  V: TSceneValue;
  P: TPoint;
  Id: string;
  Ids: TArray<string>;

  procedure Keys(Alt, Ctrl: Boolean);
  var
    State: TKeyboardState;
  begin
    GetKeyboardState(State);
    State[VK_MENU] := IfThen(Alt, $80, 0);
    State[VK_CONTROL] := IfThen(Ctrl, $80, 0);
    SetKeyboardState(State);
  end;

  function Chosen: string;
  var
    K: Integer;
  begin
    Result := '';
    for K in C.CellsOf(F) do
      Result := Result + (K + 1).ToString + ' ';
    Result := Trim(Result);
  end;

  function Red(Cell: Integer): Double;
  begin
    Result := C.Engine.GetAttribute(F.Id, Bar.FindKind(ckRed).Key + '@' + Cell.ToString);
  end;

  procedure AltClick(Cell: Integer; Ctrl: Boolean = False);
  begin
    P := Stage.CellPos(F, Cell - 1);
    Keys(True, Ctrl);
    Mouse(Stage, WM_LBUTTONDOWN, P.X, P.Y, MK_LBUTTON or IfThen(Ctrl, MK_CONTROL, 0));
    Mouse(Stage, WM_LBUTTONUP, P.X, P.Y, 0);
    Keys(False, False);
    Pump(150);
  end;

begin
  Writeln('Szene suchen');
  C.NewProject;
  Pump(300);
  Shot(Form, '89-leer');
  N := C.DeviceLibrary.Types.Count;
  for T in C.DeviceLibrary.Types do
    if T.Has(ckRed) and (T.CellCount = 1) and (N > 0) then
    begin
      O := Default(TAddFixtureOptions);
      O.Count := 1;
      O.Name := 'PAR';
      C.AddFixtures(T, O);
      N := 0;
    end;
  C.SelectAll;
  for I := 1 to 40 do
  begin
    C.SetColor(HsvToRgb(I / 40, 1, 1));
    Scene := C.CreateScene(Format('Stimmung %d', [I]), 0);
    Scene.Category := IfThen(I mod 2 = 0, 'Abend', 'Morgen');
    if I = 33 then
      Id := Scene.Id;
  end;
  C.ClearDirect;
  WithDialog(
    procedure
    begin
      Ids := nil;
      Check(ChooseItems(C, 'Szene oder Ablauf', [ikScene], False, Ids), 'übernommen');
    end,
    procedure(D: TForm)
    var
      L: TPcdList;
      E: TEdit;
    begin
      L := TPcdList(Find(D, TPcdList));
      E := TEdit(Find(D, TEdit));
      Check(D.ActiveControl = E, 'Suchfeld ist gleich bereit');
      Check(L.Count = 41, 'alle 40 Szenen und die Überschrift');
      Shot(D, '90-szene-waehlen');
      E.Text := 'gibt es nicht';
      Pump(50);
      Check((L.Count = 0) and (L.Selection = nil), 'kein Treffer');
      E.Perform(WM_KEYDOWN, VK_RETURN, 0);
      Check(D.ModalResult = 0, 'Enter ohne Treffer lässt das Fenster offen');
      E.Text := 'abend';
      Pump(50);
      Check(L.Count = 21, 'Suche nach Kategorie');
      E.Text := 'morgen 3';
      Pump(50);
      Shot(D, '91-szene-suchen');
      E.Text := '33';
      Pump(50);
      Check((L.Count = 2) and (L.SelectedId = Id), 'Suche nach Name wählt den Treffer');
      E.Perform(WM_KEYDOWN, VK_RETURN, 0);
    end);
  Check((Length(Ids) = 1) and (Ids[0] = Id), 'Enter übernimmt den Treffer');
  WithDialog(
    procedure
    begin
      Ids := [C.Engine.Project.Scenes[4].Id];
      ChooseItems(C, 'Mehrere', [ikScene], True, Ids);
    end,
    procedure(D: TForm)
    var
      L: TPcdList;
    begin
      L := TPcdList(Find(D, TPcdList));
      TEdit(Find(D, TEdit)).Text := '33';
      Pump(50);
      Click(L, 100, Form.ScaleValue(70));
      TEdit(Find(D, TEdit)).Text := '12';
      Pump(50);
      Click(L, 100, Form.ScaleValue(70));
      Click(Find(D, TPcdButton, 'Übernehmen'));
    end);
  Check((Length(Ids) = 3) and (Ids[0] = C.Engine.Project.Scenes[4].Id) and (Ids[1] = Id) and
    (Ids[2] = C.Engine.Project.Scenes[11].Id), 'Mehrfachauswahl bleibt über mehrere Suchen erhalten');

  Writeln('Einzelne Pixel');
  C.NewProject;
  Bar := nil;
  for T in C.DeviceLibrary.Types do
    if (Bar = nil) and T.Has(ckRed) and (T.CellCount = 1) and (T.ChannelCount = 3) and not T.Has(ckDimmer) then
      Bar := T.Clone;
  Check(Bar <> nil, 'RGB-Gerät als Vorlage');
  Bar.Key := 'Test_Pixelbar';
  Bar.Name := 'Pixelbar';
  Bar.CellsX := 8;
  O := Default(TAddFixtureOptions);
  O.Count := 2;
  O.Name := 'Leiste';
  C.AddFixtures(Bar, O);
  Click(Find(Form, TPcdButton, 'Programmieren'));
  F := C.Engine.Project.Fixtures[0];
  C.Select([F.Id]);
  Pump(200);
  Stage := TStageView(Find(Form, TStageView));
  Map := TPcdPixelMap(Find(Form, TPcdPixelMap));
  Check(Map <> nil, 'Pixelfeld in der rechten Leiste');
  C.SetColor(TRGB.Create(0, 0, 1));
  AltClick(3);
  Check(Chosen = '3', 'Alt+Klick wählt Pixel: ' + Chosen);
  C.SetColor(TRGB.Create(1, 0, 0));
  Pump(150);
  Check((Red(3) = 1) and (Red(2) = 0) and (Red(4) = 0), 'nur Pixel 3 wird rot');
  AltClick(5, True);
  Check(Chosen = '3 5', 'mit Strg dazu: ' + Chosen);
  AltClick(3, True);
  Check(Chosen = '5', 'nochmal Strg nimmt heraus: ' + Chosen);
  Keys(True, False);
  Drag(Stage, Stage.CellPos(F, 1).X, Stage.CellPos(F, 1).Y, Stage.CellPos(F, 3).X, Stage.CellPos(F, 3).Y);
  Keys(False, False);
  Check(Chosen = '2 3 4', 'Alt+Ziehen: ' + Chosen);
  Shot(Form, '92-pixel');
  P := Map.PlaceRect(6).CenterPoint;
  Click(Map, P.X, P.Y);
  Check(Chosen = '7', 'Klick im Pixelfeld: ' + Chosen);
  Drag(Map, Map.PlaceRect(0).CenterPoint.X, P.Y, Map.PlaceRect(2).CenterPoint.X, P.Y);
  Check(Chosen = '1 2 3', 'Ziehen im Pixelfeld: ' + Chosen);
  // Ohne eigenen Dimmer rechnet das Programm ihn für jeden Pixel einzeln
  C.SetAttribute('dimmer', 0.5);
  Pump(100);
  Check((Abs(C.Engine.GetAttribute(F.Id, 'dimmer@2') - 0.5) < 0.01) and (Abs(C.Engine.GetAttribute(F.Id, 'dimmer@7') - 0.5) > 0.01),
    'Dimmer gilt nur den gewählten Pixeln');
  Scene := C.CreateScene('Pixel', 0);
  N := 0;
  for V in Scene.Values do
    if (V.FixtureId = F.Id) and SameText(V.Attribute, Bar.FindKind(ckRed).Key + '@3') and (V.Value = 1) then
      Inc(N);
  Check(N = 1, 'Szene merkt sich den einzelnen Pixel');
  C.ReleaseAttribute(Bar.FindKind(ckRed).Key);
  Pump(400);
  Check(not C.IsDirect(F.Id, Bar.FindKind(ckRed).Key + '@3') and C.IsDirect(F.Id, Bar.FindKind(ckRed).Key + '@5'),
    'Loslassen gilt nur den gewählten Pixeln');
  C.ClearDirect;
  Pump(400);
  Check(Red(3) = 0, 'losgelassen');
  C.Engine.StartScene(Scene.Id);
  Pump(200);
  Check((Red(3) = 1) and (Red(2) = 0), 'Szene setzt den einzelnen Pixel');
  C.SelectAll;
  Pump(200);
  Map := TPcdPixelMap(Find(Form, TPcdPixelMap));
  Click(Map, Map.PlaceRect(3).CenterPoint.X, P.Y);
  Check((Length(C.CellsOf(C.Engine.Project.Fixtures[0])) = 1) and (Length(C.CellsOf(C.Engine.Project.Fixtures[1])) = 1),
    'bei zwei Leisten gilt die Pixelwahl für beide');
  Form.Perform(WM_KEYDOWN, VK_ESCAPE, 0);
  Check(not C.HasCells and (Length(C.SelectedFixtures) = 2), 'Esc: wieder ganze Geräte');
  P := Stage.FixturePos(F);
  Click(Stage, P.X, P.Y);
  Check((Length(C.SelectedFixtures) = 1) and not C.HasCells, 'Klick ohne Alt wählt das ganze Gerät');
  Bar.CellsY := 4;
  Bar.Key := 'Test_Matrix';
  O := Default(TAddFixtureOptions);
  O.Count := 1;
  O.Name := 'Matrix';
  O.Address := 100;
  C.AddFixtures(Bar, O);
  F := C.Engine.Project.Fixtures[2];
  F.Rotation := 30;
  C.Select([F.Id]);
  Pump(200);
  AltClick(11);
  Check(Chosen = '11', 'gedrehte Matrix: ' + Chosen);
  Map := TPcdPixelMap(Find(Form, TPcdPixelMap));
  Drag(Map, Map.PlaceRect(9).CenterPoint.X, Map.PlaceRect(9).CenterPoint.Y, Map.PlaceRect(18).CenterPoint.X,
    Map.PlaceRect(18).CenterPoint.Y);
  Check(Chosen = '10 11 18 19', 'Rahmen in der Matrix: ' + Chosen);
  C.SetColor(TRGB.Create(1, 0.5, 0));
  Pump(200);
  Shot(Form, '93-matrix');
  Bar.Free;
  C.NewProject;
  Form.OpenFile(ParamStr(1));

  Writeln('Logo und Info');
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdLogo));
    end,
    procedure(D: TForm)
    begin
      Check(Find(D, TPcdButton, 'Lizenz lesen') <> nil, 'Info-Fenster mit Lizenz');
      Shot(D, '96-info');
      D.ScaleForPPI(192);
      D.SetBounds(D.Left, D.Top, D.Width - D.ClientWidth + 920, D.Height - D.ClientHeight + 540);
      Pump(100);
      Shot(D, '97-info-skaliert');
      Click(Find(D, TPcdButton, 'Schließen'));
    end);

  Writeln('Geräte aus Szene entfernen');
  Click(Find(Form, TPcdButton, 'Programmieren'));
  C.SelectAll;
  C.SetAttribute('dimmer', 1);
  Id := C.CreateScene('Alles', 0).Id;
  C.ClearDirect;
  Pump(400);
  C.EditScene(Id);
  C.Select([C.Engine.Project.Fixtures[0].Id]);
  Pump(200);
  Shot(Form, '94-aus-szene');
  Click(Find(Form, TPcdButton, 'Aus Szene entfernen'));
  Pump(400);
  N := 0;
  for V in C.Engine.Project.FindScene(Id).Values do
    if V.FixtureId = C.Engine.Project.Fixtures[0].Id then
      Inc(N);
  Check((N = 0) and (C.Engine.Project.FindScene(Id).Values <> nil), 'nur das gewählte Gerät ist entfernt');
  Check(not Find(Form, TPcdButton, 'Aus Szene entfernen').Enabled, 'Knopf ist danach grau');
  Check(C.UndoText = Format(Tr('Geräte aus Szene "%s" entfernen'), ['Alles']), C.UndoText);
  C.ClearDirect;
  Pump(400);
  Check(Find(Form, TPcdButton, 'Geräte loslassen') <> nil, 'ohne Szene heißt der Knopf anders');

  Writeln('Nur selektierte Geräte speichern');
  C.SelectAll;
  C.SetAttribute('dimmer', 1);
  C.Select([C.Engine.Project.Fixtures[0].Id, C.Engine.Project.Fixtures[1].Id]);
  TCheckBox(Find(Form, TCheckBox, 'Beim Speichern')).Checked := True;
  Pump(200);
  Shot(Form, '95-nur-selektierte');
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Als Szene speichern'));
    end,
    procedure(D: TForm)
    begin
      TEdit(Find(D, TEdit)).Text := 'Nur zwei';
      Click(Find(D, TPcdButton, 'Speichern'));
    end);
  Scene := C.Engine.Project.Scenes.Last;
  N := 0;
  for V in Scene.Values do
    if not C.IsSelected(V.FixtureId) then
      Inc(N);
  Check((Scene.Name = 'Nur zwei') and (N = 0) and (Length(Scene.Values) >= 2), 'nur die zwei ausgewählten Geräte sind in der Szene');
  C.Select([]);
  I := C.Engine.Project.Scenes.Count;
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Als Szene speichern'));
    end,
    procedure(D: TForm)
    begin
      Check(D.Caption = Tr('Nur selektierte Geräte'), 'ohne Auswahl kommt ein Hinweis');
      D.ModalResult := mrCancel;
    end);
  Check(C.Engine.Project.Scenes.Count = I, 'und keine Szene');
  TCheckBox(Find(Form, TCheckBox, 'Beim Speichern')).Checked := False;
  C.ClearDirect;
  Pump(400);

  Writeln('Fertiger Effekt und Freigabe');
  C.Select([C.Engine.Project.Fixtures[0].Id, C.Engine.Project.Fixtures[1].Id, C.Engine.Project.Fixtures[2].Id]);
  Pump(100);
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Fertiger Effekt'));
    end,
    procedure(D: TForm)
    var
      Tiles: TWinControl;
      K: Integer;
    begin
      Pump(400);
      Shot(D, '98-fertige-effekte');
      Tiles := nil;
      for K := 0 to D.ControlCount - 1 do
        if D.Controls[K].ClassName = 'TMoodTiles' then
          Tiles := TWinControl(D.Controls[K]);
      Click(Tiles, 20, 20);
    end);
  Id := C.Engine.Project.Flows.Last.Id;
  Check(C.Engine.Project.FindItem(Id).Name = Tr('Feuer'), 'ein Klick auf die Kachel legt den Effekt an');
  Check(C.Engine.IsActive(Id), 'und startet ihn');
  Pump(1300);
  Shot(Form, '99-feuer');
  Stage := TStageView(Find(Form, TStageView));
  Check((C.BlockedFixtures = nil) and Stage.NoticeRect.IsEmpty, 'nichts ist blockiert');
  C.SetAttribute('dimmer', 1);
  C.Engine.SetAttribute(C.Engine.Project.Fixtures[7].Id, 'dimmer', 0.7);
  Pump(300);
  Check(Length(C.BlockedFixtures) = 3, 'drei Geräte sind blockiert');
  Check(Stage.BadgePos(C.Engine.Project.Fixtures[7]).X > 0, 'ein viertes ist nur von Hand eingestellt');
  Shot(Form, '99b-blockiert');
  P := Stage.BadgePos(C.Engine.Project.Fixtures[0]);
  Click(Stage, P.X, P.Y);
  Pump(400);
  Check(Length(C.BlockedFixtures) = 2, 'Klick auf das Schloss gibt ein Gerät frei');
  Check(Stage.BadgePos(C.Engine.Project.Fixtures[0]).X < 0, 'sein Schloss ist weg');
  Check(Length(C.SelectedFixtures) = 3, 'die Auswahl bleibt');
  Click(Stage, Stage.NoticeRect.CenterPoint.X, Stage.NoticeRect.CenterPoint.Y);
  Pump(400);
  Check((C.BlockedFixtures = nil) and Stage.NoticeRect.IsEmpty, 'der Hinweis oben gibt alle frei');
  Check(C.DirectCount > 0, 'das nicht blockierte Gerät behält seinen Wert');
  Form.ScaleForPPI(144);
  C.SetAttribute('dimmer', 1);
  Pump(400);
  Shot(Form, '99c-skaliert');
  Form.ScaleForPPI(96);
  C.Engine.StopAll(0);
  C.ClearDirect;
  C.Undo;
  TFlowPanel(Find(Form, TFlowPanel)).ItemId := C.CreateMood(esSunrise);
  Pump(300);
  Shot(Form, '99d-sonnenaufgang');
  TFlowPanel(Find(Form, TFlowPanel)).ItemId := C.CreateMood(esDisco);
  Pump(300);
  Shot(Form, '99e-disco');
  C.Undo;
  C.Undo;
  Pump(200);

  Writeln('Rechte Leiste scrollen');
  Click(Find(Form, TPcdButton, 'Programmieren'));
  for F in C.Engine.Project.Fixtures do
    if F.CanCalibrate then
      C.Select([F.Id]);
  Form.SetBounds(0, 0, 1300, 640); // außerhalb des Bildschirms gibt es nichts zu vergleichen
  Pump(300);
  Panel := TControlPanel(Find(Form, TControlPanel));
  Worst := StaleShare(Panel);
  Check(Worst < 0.001, Format('vor dem Scrollen: %.2f %% Abweichung', [Worst * 100]));
  Worst := 0;
  for I := 1 to 24 do
  begin
    Panel.WheelScroll(IfThen(I <= 12, -47, 53));
    if I mod 3 = 0 then
      Pump(20);
    Worst := Max(Worst, StaleShare(Panel));
  end;
  Check(Worst < 0.001, Format('beim Scrollen bleiben keine Reste stehen: %.2f %% Abweichung', [Worst * 100]));
end;

procedure RunImportTests(C: TController);
var
  Old: string;
  Combo: TComboBox;
begin
  Writeln('Projekt aus Version 4 öffnen');
  Old := TPath.Combine(TPath.GetTempPath, 'PCD6-Importtest.pcdproj');
  WriteLegacyFile(Old, LegacyCore);
  try
    WithDialog(
      procedure
      begin
        Form.OpenFile(Old);
      end,
      procedure(D: TForm)
      begin
        Shot(D, '60-import-hinweise');
        Click(Find(D, TPcdButton, 'OK'));
      end);
    Pump(200);
    Check(C.Engine.Project.Title = 'Theater Übung', 'Titel übernommen');
    Check(C.Engine.Project.Fixtures.Count = 2, 'Geräte übernommen');
    Check(C.FileName = '', 'altes Projekt wird nicht überschrieben');
    Check(C.Modified, 'neues Projekt ist noch nicht gespeichert');
    Shot(Form, '61-import');
    C.Engine.StartItem(C.Engine.Project.Scenes[0].Id, 0);
    Pump(200);
    Check(C.Engine.GetAttribute(C.Engine.Project.Fixtures[0].Id, 'r') > 0.99, 'Szene leuchtet');
  finally
    TFile.Delete(Old);
  end;

  Writeln('Serielles Interface einrichten');
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Kein Ausgang'));
    end,
    procedure(D: TForm)
    begin
      Click(Find(D, TPcdButton, 'Enttec Pro'));
      Combo := TComboBox(Find(D, TComboBox));
      Check(Combo.Visible, 'Anschluss wählbar');
      Combo.ItemIndex := Combo.Items.Add('COM250 Test');
      Combo.OnChange(Combo);
      Pump(500);
      Shot(D, '62-ausgang-seriell');
      Click(Find(D, TPcdButton, 'Schließen'));
    end);
  Check(C.Engine.Project.Outputs[0].Driver = 'enttecpro', 'Treiber angelegt');
  Check(C.Engine.Project.Outputs[0].Setting('port', '') = 'COM250', 'Anschluss übernommen');
  Check(C.Engine.Outputs.Status(C.Engine.Project.Outputs[0].Id).State = osError, 'fehlender Anschluss wird gemeldet');
end;

/// Taktquelle, Fenster zur Soundkarte und Zeitsteuerung
procedure RunBeatTests(C: TController);
const
  Rate = BeatSampleRate;
var
  Source, Repeating: TComboBox;
  Flow: TFlowPanel;
  Seq: TSequence;
  Item: TShowItem;
  Music: TArray<Single>;
  I, Before: Integer;
  B: Double;
  Target, Id: string;
  S: TSchedule;

  procedure Choose(Box: TComboBox; Index: Integer);
  begin
    Box.ItemIndex := Index;
    Box.OnChange(Box);
    Pump(100);
  end;

  procedure Enter(Nth: Integer; const Text: string);
  var
    E: TEdit;
  begin
    E := TEdit(Find(Flow, TEdit, '', Nth));
    E.SetFocus;
    E.Text := Text;
    E.Modified := True;
    E.Perform(WM_KEYDOWN, VK_RETURN, 0);
    Pump(60);
  end;

  function Current: TSchedule;
  begin
    Result := C.Engine.Project.FindItem(Id) as TSchedule;
  end;

begin
  Writeln('Taktquelle');
  C.Engine.BeatDevice := SilentDevice; // kein echter Eingang
  Click(Find(Form, TPcdButton, 'Abläufe'));
  Pump(100);
  Flow := TFlowPanel(Find(Form, TFlowPanel));
  Seq := nil;
  for Item in C.Engine.Project.Flows do
    if Item is TSequence then
      Seq := TSequence(Item);
  Target := Seq.Id;
  for I := 0 to 20 do
  begin
    Source := TComboBox(Find(Form, TComboBox, '', I));
    if (Source <> nil) and (Source.Items.Count = 3) and (Source.Items[1] = Tr('Soundkarte')) then
      Break;
  end;
  Check((Source <> nil) and (Source.ItemIndex = 0), 'Auswahl der Taktquelle, zuerst intern');
  Shot(Form, 'a1-takt-intern');

  Choose(Source, 2);
  Check(C.Engine.Project.Beat.Source = bsManual, 'von Hand');
  Before := Floor(C.Engine.Kernel.Beat);
  Mouse(Find(Form, TPcdButton, 'Nächster Schlag'), WM_LBUTTONDOWN, 10, 10, MK_LBUTTON);
  Check(Floor(C.Engine.Kernel.Beat) = Before + 1, 'schaltet schon beim Drücken');
  Mouse(Find(Form, TPcdButton, 'Nächster Schlag'), WM_LBUTTONUP, 10, 10, 0);
  Check(Floor(C.Engine.Kernel.Beat) = Before + 1, 'und nur einmal');
  Pump(1200);
  Check(Floor(C.Engine.Kernel.Beat) = Before + 1, 'wartet auf den nächsten Schlag');
  SendMessage(Form.Handle, WM_KEYDOWN, Ord('T'), 0);
  SendMessage(Form.Handle, WM_KEYDOWN, Ord('T'), $40000000);
  SendMessage(Form.Handle, WM_KEYUP, Ord('T'), 0);
  Check(Floor(C.Engine.Kernel.Beat) = Before + 2, 'Taste T, Wiederholung beim Halten zählt nicht');
  Shot(Form, 'a2-takt-hand');
  Click(Find(Form, TPcdButton, 'Show'));
  Pump(150);
  Click(Find(Find(Form, TShowPanel), TPcdButton, 'Takt'));
  Check(Floor(C.Engine.Kernel.Beat) = Before + 3, 'Taste "Takt" in Show');
  Shot(Form, 'a3-show-takt');

  Click(Find(Form, TPcdButton, 'Abläufe'));
  Pump(100);
  Choose(Source, 1);
  Check(C.Engine.Listener <> nil, 'Soundkarte');
  SetLength(Music, Rate * 3);
  for I := 0 to High(Music) do
  begin
    B := Frac(I / Rate * 2) / 2;
    Music[I] := 0.6 * Exp(-B * 14) * Sin(2 * Pi * 60 * B) + 0.1 * Sin(2 * Pi * 880 * I / Rate) + 0.05 * (Random - 0.5);
  end;
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Einstellen'));
    end,
    procedure(D: TForm)
    var
      N: Integer;
      V: TBeatView;
      Start: UInt64;
    begin
      Pump(100);
      Shot(D, 'a4-soundkarte-still');
      Start := GetTickCount64;
      for N := 0 to 99 do // drei Sekunden Musik auf den nachgebildeten Eingang
      begin
        C.Engine.Listener.Process(@Music[N * (Rate * 3 div 100)], Rate * 3 div 100, 1);
        // Nach der Uhr, sonst käme die Musik um die Rechenzeit zu langsam
        while GetTickCount64 < Start + UInt64(N + 1) * 30 do
          Pump(1);
      end;
      Check(Abs(C.Engine.Kernel.Bpm - 120) < 8, Format('Tempo aus der Musik: %.0f', [C.Engine.Kernel.Bpm]));
      Shot(D, 'a5-soundkarte');
      V := TBeatView(Find(D, TBeatView));
      Drag(V, Round(Ln(120 / 20) / Ln(500) * V.Width), 40, V.Width div 2, 40);
      Check((C.Engine.Project.Beat.HighHz > 300) and (Abs(C.Engine.Project.Beat.LowHz - 40) < 1),
        Format('obere Grenze gezogen: %.0f', [C.Engine.Project.Beat.HighHz]));
      Click(Find(D, TPcdButton, 'Bassschläge'));
      Check(Abs(C.Engine.Project.Beat.HighHz - 120) < 1, 'zurück auf Bass');
      D.ScaleForPPI(192);
      Pump(100);
      Shot(D, 'a6-soundkarte-skaliert');
      Click(Find(D, TPcdButton, 'Schließen'));
    end);
  Shot(Form, 'a7-takt-soundkarte');
  C.Undo;
  C.Undo;
  C.Undo;
  C.Undo;
  Pump(50);
  Check((C.Engine.Project.Beat.Source = bsInternal) and (C.Engine.Listener = nil) and (Source.ItemIndex = 0), 'rückgängig');

  Writeln('Zeitsteuerung');
  Id := C.CreateSchedule(Target);
  TPcdList(Find(Form, TPcdList)).SetSelection([Id], True);
  TPcdList(Find(Form, TPcdList)).OnSelect(nil);
  Pump(200);
  Check(Flow.ItemId = Id, 'ausgewählt');
  Check(C.Engine.IsActive(Id) and not C.Engine.IsActive(Target), 'eingeschaltet, wartet');
  Shot(Form, 'b1-zeit-einmal');
  // Felder: Name, dann Start (Uhrzeit, Datum), dann Ende
  Enter(1, '18.30');
  Enter(2, '26' + FormatSettings.DateSeparator + '12' + FormatSettings.DateSeparator + '2040');
  S := Current;
  Check(FormatDateTime('hh:nn yyyy', S.StartAt, TFormatSettings.Invariant) = '18:30 2040', 'Start: ' + DateTimeToStr(S.StartAt));
  Check(S.StopAt > S.StartAt, 'Ende rückt mit');
  Enter(3, '23');
  Check(FormatDateTime('hh:nn', Current.StopAt, TFormatSettings.Invariant) = '23:00', 'Ende: ' + DateTimeToStr(Current.StopAt));
  Enter(3, 'Unsinn');
  Check(FormatDateTime('hh:nn', Current.StopAt, TFormatSettings.Invariant) = '23:00', 'ungültige Uhrzeit ändert nichts');

  for I := 0 to 20 do
  begin
    Repeating := TComboBox(Find(Flow, TComboBox, '', I));
    if (Repeating <> nil) and (Repeating.Items.Count = 3) and (Repeating.Items[1] = Tr('Jeden Tag')) then
      Break;
  end;
  Choose(Repeating, 2);
  Before := Current.Days;
  Click(Find(Flow, TPcdButton, 'Sa'));
  Check(Current.Days = Before xor 32, 'Samstag dazu');
  Shot(Form, 'b2-zeit-woche');
  Choose(Repeating, 1);
  // Vor einer Minute gestartet, endet in einer Stunde: läuft sofort
  Enter(1, FormatDateTime('hh:nn', Now - 1 / 1440, TFormatSettings.Invariant));
  Enter(2, FormatDateTime('hh:nn', Now + 1 / 24, TFormatSettings.Invariant));
  Pump(1200);
  Check(C.Engine.IsActive(Target), 'Sequenz läuft');
  Shot(Form, 'b3-zeit-taeglich');
  C.Undo;
  C.Redo;
  Pump(100);
  Check(C.Engine.IsActive(Target) and C.Engine.IsActive(Id), 'rückgängig und wiederholen stört nicht');
  Click(Find(Flow, TPcdButton, 'Ausschalten'));
  Pump(100);
  Check(not C.Engine.IsActive(Target) and not C.Engine.IsActive(Id), 'ausgeschaltet');
  Click(Find(Flow, TPcdButton, 'Einschalten'));
  Pump(100);
  Check(C.Engine.IsActive(Target), 'wieder eingeschaltet');
  Choose(Repeating, 0);
  WithDialog(
    procedure
    begin
      Click(Find(Flow, TPcdButton, 'Kalender öffnen'));
    end,
    procedure(D: TForm)
    begin
      Pump(100);
      Shot(D, 'b4-kalender');
      Click(Find(D, TPcdButton, 'Übernehmen'));
    end);
  Form.ScaleForPPI(192);
  Pump(200);
  Shot(Form, 'b5-skaliert');
  Form.ScaleForPPI(96);
  C.NewProject;
  Pump(100);
end;

procedure RunTests(Part: Integer);
var
  C: TController;
  Stage: TStageView;
  F: TFixture;
  X, Y: Double;
  N, Count: Integer;
  P: TPoint;
  Tiles: TPcdTiles;
  T: TFixtureType;
  O: TAddFixtureOptions;
  Id: string;
  Edit: TEdit;
  Item: TShowItem;
begin
  C := Form.Controller;
  Stage := TStageView(Find(Form, TStageView));

  Writeln('Projekt öffnen');
  Form.OpenFile(ParamStr(1));
  Pump(200);
  Check(C.Engine.Project.Fixtures.Count = 13, 'Beispielprojekt hat 13 Geräte');
  if Part = 5 then // kein Test: Webseite 40 s lang zum Ansehen bereitstellen
  begin
    Form.Remote.Web.Start('127.0.0.1', 8099, '482913');
    C.Engine.Project.Beat.Source := bsManual;
    C.Engine.BeatChanged;
    C.CreateSchedule(C.Engine.Project.Scenes[0].Id);
    C.Engine.StartScene(C.Engine.Project.Scenes[1].Id);
    for F in C.Engine.Project.Fixtures do
      C.Engine.SetAttribute(F.Id, 'dimmer', 0.8);
    for Item in C.Engine.Project.Flows do
      if Item.Kind = ikCueList then
        C.Engine.CueGo(Item.Id);
    Pump(40000);
    Exit;
  end;
  if Part = 8 then // kein Test: Bilder eines anderen Projekts, alt oder neu, viertes Argument
  begin
    if SameText(ExtractFileExt(ParamStr(4)), '.pcd6') then
      Form.OpenFile(ParamStr(4))
    else
    WithDialog(
      procedure
      begin
        Form.OpenFile(ParamStr(4));
      end,
      procedure(D: TForm)
      begin
        Shot(D, 'a-hinweise');
        Click(Find(D, TPcdButton, 'OK'));
      end);
    Pump(300);
    Shot(Form, 'b-einrichten');
    Click(Find(Form, TPcdButton, 'Show'));
    Pump(300);
    Shot(Form, 'c-show');
    Stage := TStageView(Find(Form, TStageView));
    Click(Find(Form, TPcdButton, 'Programmieren'));
    for Item in Form.Controller.Engine.Project.Flows.ToArray do
      if Item.Kind = ikEffect then
        Form.Controller.ToggleItem(Item.Id);
    Stage.View3D := True;
    N := Stage.FrameCount;
    Pump(1500);
    Writeln(Format('  Bildrate in 3D: %.0f', [(Stage.FrameCount - N) / 1.5]));
    Shot(Form, 'd-raum');
    // Dasselbe mit drehenden Gobos in vielen Bewegtscheinwerfern
    TurnGobos(Form.Controller);
    Pump(300);
    N := Stage.FrameCount;
    Pump(1500);
    Writeln(Format('  Bildrate in 3D mit Gobos: %.0f', [(Stage.FrameCount - N) / 1.5]));
    Shot(Form, 'e-gobos');
    Exit;
  end;
  if Part = 9 then
  begin
    RunExtraTests(C);
    Exit;
  end;
  if Part = 10 then
  begin
    RunPixelTests(C);
    Exit;
  end;
  if Part = 11 then
  begin
    RunBeatTests(C);
    Exit;
  end;
  if Part = 7 then
  begin
    RunImportTests(C);
    Exit;
  end;
  if Part = 6 then
  begin
    RunTimelineTests(C);
    Exit;
  end;
  if Part = 4 then
  begin
    RunRemoteTests(C);
    Exit;
  end;
  if Part = 3 then
  begin
    RunDeviceTests(C);
    Exit;
  end;
  if Part = 2 then
  begin
    RunFlowTests(C, Stage);
    Exit;
  end;
  Shot(Form, '1-einrichten');

  Writeln('Bühne: auswählen, verschieben, Rückgängig');
  Click(Find(Form, TPcdList), 100, Form.ScaleValue(60));
  Check(Length(C.SelectedFixtures) = 1, 'Auswahl über die Liste');
  F := C.SelectedFixtures[0];
  Shot(Form, '2-geraet');
  // Die ganze Ansicht zeigen, dann liegt die Bühnenmitte in der Fenstermitte
  X := F.X;
  Y := F.Y;
  C.Select([]);
  Drag(Stage, 3, 3, Stage.Width - 3, Stage.Height - 3);
  Check(Length(C.SelectedFixtures) = 13, 'Einrahmen wählt alle Geräte');
  C.MoveSelected(1, 0);
  Check(SameValue(C.Engine.Project.Fixtures[1].X, X + 1, 1E-6), 'Verschieben');
  Click(Find(Form, TPcdButton, 'Rückgängig'));
  Check(SameValue(C.Engine.Project.Fixtures[1].X, X, 1E-6) and
    SameValue(C.Engine.Project.Fixtures[1].Y, Y, 1E-6), 'Rückgängig stellt die Position wieder her');

  C.Select([]);
  F := C.Engine.Project.Fixtures[1];
  P := Stage.FixturePos(F);
  Drag(Stage, P.X, P.Y, P.X + 80, P.Y + 60);
  F := C.Engine.Project.Fixtures[1];
  Check((F.X > X + 0.5) and (F.Y > Y + 0.3), Format('Gerät mit der Maus gezogen (%.1f m, %.1f m)', [F.X - X, F.Y - Y]));
  Check(SameValue(C.Engine.Project.Fixtures[2].X, X + 1.8, 1E-6), 'andere Geräte bleiben stehen');
  C.Undo;

  Writeln('Geräteassistent');
  Count := C.Engine.Project.Fixtures.Count;
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Gerät hinzufügen'));
    end,
    procedure(D: TForm)
    var
      E: TEdit;
    begin
      E := TEdit(Find(D, TEdit));
      E.Text := 'rgbw';
      Pump(100);
      TEdit(Find(D, TEdit, '', 1)).Text := '4';
      Pump(200);
      Shot(D, '3-assistent');
      Click(Find(D, TPcdButton, 'Hinzufügen'));
    end);
  Check(C.Engine.Project.Fixtures.Count = Count + 4, 'vier Geräte hinzugefügt');
  Check(C.Engine.Project.Fixtures.Last.Universe = 0, 'Universum 1');
  Click(Find(Form, TPcdButton, 'Ausgewählte Geräte löschen'));
  Check(C.Engine.Project.Fixtures.Count = Count, 'wieder gelöscht');

  Writeln('Eigenschaften');
  C.Select([C.Engine.Project.Fixtures[0].Id]);
  Pump(50);
  Edit := TEdit(Find(Form, TEdit, '', 2));
  Edit.SetFocus;
  Edit.Text := '300';
  Edit.Perform(WM_KEYDOWN, VK_RETURN, 0);
  Pump(100);
  Check(C.Engine.Project.Fixtures[0].Address = 299, 'Adresse mit Enter übernommen');
  C.Undo;
  Check(C.Engine.Project.Fixtures[0].Address = 0, 'Adresse rückgängig');

  Writeln('Programmieren');
  Click(Find(Form, TPcdButton, 'Programmieren'));
  Check(Find(Form, TControlPanel).Visible, 'Bedienfeld sichtbar');
  Click(Find(Form, TPcdList), 100, Form.ScaleValue(24)); // erste Gruppe
  Check(Length(C.SelectedFixtures) = 6, 'Gruppe wählt sechs Geräte');
  Click(Find(Form, TPcdColorPicker), Form.ScaleValue(20), Form.ScaleValue(12));
  Pump(200);
  Check(C.DirectCount > 0, 'Farbe wirkt direkt');
  Check(C.Engine.GetAttribute(C.SelectedFixtures[0].Id, 'r') > 0.9, 'Rot ist an');
  Check(C.Engine.GetAttribute(C.SelectedFixtures[0].Id, 'dimmer') > 0.9, 'Dimmer wurde geöffnet');
  Shot(Form, '4-programmieren');
  N := C.Engine.Project.Scenes.Count;
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Als Szene speichern'));
    end,
    procedure(D: TForm)
    begin
      TEdit(Find(D, TEdit)).Text := 'Testszene';
      Pump(100);
      Shot(D, '5-szene');
      Click(Find(D, TPcdButton, 'Speichern'));
    end);
  Check(C.Engine.Project.Scenes.Count = N + 1, 'Szene gespeichert');
  Click(Find(Form, TPcdButton, 'Einstellungen loslassen'));
  Pump(500);
  Check(C.DirectCount = 0, 'Einstellungen losgelassen');
  C.Select([C.Engine.Project.Fixtures[7].Id, C.Engine.Project.Fixtures[8].Id]);
  Pump(100);
  Shot(Form, '6-movinghead');
  Click(Find(Form, TPcdXYPad), 30, 30);
  Check(C.Engine.GetAttribute(C.SelectedFixtures[1].Id, 'pan') < 0.3, 'Pan über die Fläche');
  C.ClearDirect;

  Writeln('Show');
  Click(Find(Form, TPcdButton, 'Show'));
  Tiles := TPcdTiles(Find(Form, TPcdTiles));
  Pump(100);
  for N := 0 to 4 do
    C.Engine.StartScene(C.Engine.Project.Scenes[N].Id);
  Pump(3300);
  Shot(Form, '7-show');
  Click(Find(Form, TPcdButton, 'Beenden'));
  Pump(1500);
  Check(C.Engine.Kernel.GetPlaybacks = nil, 'alle Szenen beendet');
  Click(Tiles, Form.ScaleValue(60), Form.ScaleValue(60));
  Check(C.Engine.Kernel.GetPlaybacks <> nil, 'Druck auf die Kachel startet eine Szene');
  Click(Find(Form, TPcdButton, 'Blackout'));
  Check(C.Engine.Kernel.Blackout, 'Blackout an');
  Click(Find(Form, TPcdButton, 'Blackout'));
  Check(not C.Engine.Kernel.Blackout, 'Blackout aus');

  Writeln('Ausgänge');
  WithDialog(
    procedure
    begin
      Click(Find(Form, TPcdButton, 'Kein Ausgang'));
    end,
    procedure(D: TForm)
    begin
      Click(Find(D, TPcdButton, 'Art-Net'));
      TEdit(Find(D, TEdit, '', 1)).Text := '127.0.0.1'; // Test sendet nicht ins Netz
      TEdit(Find(D, TEdit, '', 3)).Text := '2';
      TEdit(Find(D, TEdit, '', 3)).SetFocus;
      TEdit(Find(D, TEdit, '', 2)).SetFocus;
      Pump(900);
      Shot(D, '8-ausgaenge');
      Click(Find(D, TPcdButton, 'Schließen'));
    end);
  Check(C.Engine.Project.Outputs.Count = 1, 'Ausgang angelegt');
  Check(Length(C.Engine.Project.Outputs[0].Routes) = 2, 'zwei Universen');
  Check(C.Engine.Project.Outputs[0].Setting('host', '') = '127.0.0.1', 'IP-Adresse übernommen');
  Pump(400);
  Check(C.Engine.Outputs.Status(C.Engine.Project.Outputs[0].Id).PacketsSent > 0, 'Art-Net sendet');

  Writeln('DE-Interface');
  ListHidDevices := FakeUsbList;
  OpenHidPort := FakeUsbOpen;
  WithDialog(
    procedure
    begin
      ShowOutputs(C);
    end,
    procedure(D: TForm)
    begin
      Click(Find(D, TPcdButton, 'DE-Interface'));
      Click(Find(D, TPcdButton, 'Interfaces suchen'));
      Pump(1200);
      Shot(D, '8-de-interface');
      Check(FakeUsbValue >= 0, 'Werte kommen am Interface an');
      Check(C.Engine.Outputs.Status(C.Engine.Project.Outputs[1].Id).State = osRunning, 'Interface läuft');
      Click(Find(D, TPcdButton, 'Schließen'));
    end);
  C.Engine.Project.Outputs[1].Enabled := False;

  Writeln('Bildrate mit 200 Geräten');
  C.Engine.Project.Outputs[0].Enabled := False;
  C.NewProject;
  for T in C.DeviceLibrary.Types do
    if T.Key = 'Generic_RGBWScheinwerfer' then
      for N := 0 to 9 do
      begin
        O.Count := 20;
        O.Name := 'PAR';
        O.Universe := 0;
        O.Address := 0;
        O.CreateGroup := False;
        C.AddFixtures(T, O);
      end;
  C.SelectAll;
  C.SetColor(TRGB.Create(0, 0.5, 1));
  Pump(100);
  Id := C.CreateScene('A', 3000).Id;
  C.ClearDirect;
  Pump(500);
  C.Engine.StartScene(Id);
  Stage.ShowAll;
  Count := Stage.FrameCount;
  Pump(2000);
  Count := Stage.FrameCount - Count;
  Writeln('  Bildrate: ', Count / 2:0:1, ' Bilder/s bei 200 Geräten');
  Check(Count >= 30, 'Bühnenansicht bleibt flüssig');
  Shot(Form, '8b-viele');
  Form.OpenFile(ParamStr(1));

  Writeln('Große Darstellung (200 %)');
  Click(Find(Form, TPcdButton, 'Programmieren'));
  Form.ClientWidth := 700; // passt vergrößert noch auf den Bildschirm
  C.Select([C.Engine.Project.Fixtures[7].Id]);
  Form.ScaleForPPI(192);
  Pump(200);
  Shot(Form, '9-skaliert');
end;

/// Ein offener Dialog ohne Antwort würde sonst ewig warten
function Watchdog(Data: Pointer): DWORD; stdcall;
begin
  Result := 0;
  Sleep(90000);
  Writeln('  ABBRUCH Zeitgrenze überschritten');
  Flush(Output);
  TerminateProcess(GetCurrentProcess, 3);
end;

var
  Timer: TTimer;
  ThreadId: DWORD;
begin
  ReportMemoryLeaksOnShutdown := True;
  CloseHandle(CreateThread(nil, 0, @Watchdog, nil, 0, ThreadId));
  Folder := ExpandFileName(ParamStr(2));
  TooWide := TStringList.Create;
  if (ParamCount > 3) and (ParamStr(3) <> '8') then
  begin
    Folder := Folder + '\' + ParamStr(4);
    SetLanguage(ParamStr(4), LanguageTable);
    for var Line in LanguageTable.Replace(#13, '').Split([#10]) do
      Germans := Germans + [Line.Split([' | '])];
    for var I := 0 to High(LanguagesIn(LanguageTable)) do
      if LanguagesIn(LanguageTable)[I].Code = Language then
        Column := I;
  end;
  ForceDirectories(Folder);
  Application.Initialize;
  TStyleManager.TrySetStyle('Windows10 Dark');
  try
    Form := TMainForm.Create(nil);
    Runner := TDialogRunner.Create(nil);
    try
      Form.SkipStartup := True;
      Form.Show;
      Timer := TTimer.Create(Runner);
      Timer.Interval := 150;
      Timer.OnTimer := Runner.Timer;
      Application.OnException := Runner.Error;
      RunTests(StrToIntDef(ParamStr(3), 1));
    finally
      Runner.Free;
      Form.Free;
    end;
  except
    on E: Exception do
    begin
      Writeln('  ABBRUCH ', E.ClassName, ': ', E.Message);
      Inc(Failures);
    end;
  end;
  TooWide.Free;
  Writeln('Oberflächentest: ', Failures, ' Fehler');
  ExitCode := Ord(Failures > 0);
end.
