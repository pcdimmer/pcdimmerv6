unit App.StreamDeck;

{ Elgato Stream Deck direkt über USB (HID), ohne die Software von Elgato. Die Tasten
  zeigen die Seiten des Kontrollpanels. Passt nicht alles auf das Gerät, blättert die
  letzte Taste weiter.

  Protokoll nach der alten PC_DIMMER-Version und python-elgato-streamdeck. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  Vcl.Graphics, PCD.Types, PCD.Items, PCD.Project, App.Controller, App.Midi;

type
  TDeckImage = (diBmpTurned, diBmpTransposed, diJpegTurned, diJpeg);

  TDeckModel = record
    ProductId: Word;
    Name: string;
    Columns, Rows, Pixels: Integer;
    Image: TDeckImage;
    KeyOffset: Integer;  // erste Taste im Eingangsbericht (mit Berichtsnummer)
    Mirrored: Boolean;   // Tasten zählen von rechts nach links
    TouchKeys: Integer;  // zusätzliche Sensortasten zum Blättern
    OldCommands: Boolean;
    function KeyCount: Integer;
  end;

  /// Zeichnet und bedient; unabhängig von der USB-Verbindung
  TDeckView = class
  private type
    TPage = record
      Title: string;
      PageId: string;
      Keys: TArray<Integer>; // Taste des Kontrollpanels je Gerätetaste, -1 = leer
    end;
    TPressed = record
      Active, Moved: Boolean;
      Button: TPanelButton;
      Since: UInt64;
    end;
  private
    FController: TController;
    FModel: TDeckModel;
    FPages: TArray<TPage>;
    FPage: Integer;
    FShown: TArray<string>;
    FPressed: TArray<TPressed>;
    FFadeUp: Boolean;
    FOnImage: TProc<Integer, TBytes>;
    FDirty: Boolean;
    FLastTick: UInt64;
    procedure BuildPages;
    function PageKey: Integer; // Blättertaste oder -1
    function ButtonOf(Key: Integer; out B: TPanelButton): Boolean;
    function KeySignature(Key: Integer; out B: TPanelButton; out State: TPanelState): string;
    procedure Paint(Bitmap: TBitmap; Key: Integer; const B: TPanelButton; const State: TPanelState);
  public
    constructor Create(Controller: TController; const Model: TDeckModel);
    procedure KeyDown(Key: Integer);
    procedure KeyUp(Key: Integer);
    procedure ReleaseAll;
    procedure Tick(Now: UInt64);
    procedure Changed;
    procedure Refresh;
    procedure Turn(Steps: Integer);
    function PageCount: Integer;
    /// Bild einer Taste, aufrecht (für Vorschau und Tests)
    procedure DrawKey(Key: Integer; Bitmap: TBitmap);
    property Page: Integer read FPage;
    property Model: TDeckModel read FModel;
    /// Fertige Bilddaten für das Gerät
    property OnImage: TProc<Integer, TBytes> read FOnImage write FOnImage;
  end;

  TDeckDevice = class
  private type
    TReader = class(TThread)
    protected
      procedure Execute; override;
    public
      Deck: TDeckDevice;
    end;
    TWriter = class(TThread)
    protected
      procedure Execute; override;
    public
      Deck: TDeckDevice;
    end;
  private
    FHandle: THandle;
    FView: TDeckView;
    FPost: TPostProc;
    FReader: TReader;
    FWriter: TWriter;
    FStop, FWork: TEvent;
    FLock: TCriticalSection;
    FImages: TDictionary<Integer, TBytes>;
    FBrightness: Integer; // -1 = nichts zu senden
    FReportSize, FFeatureSize, FInputSize: Integer;
    FKeys: TArray<Boolean>;
    FAlive: IInterface;
    FLost: Boolean;
    function Write(const Data: TBytes): Boolean;
    procedure SetFeature(const Data: array of Byte);
    procedure Keys(const Report: TBytes);
  public
    Path, Error: string;
    constructor Create(Controller: TController; const APath: string; const Model: TDeckModel;
      const Post: TPostProc);
    destructor Destroy; override;
    procedure SetBrightness(Percent: Integer);
    property View: TDeckView read FView;
    property Lost: Boolean read FLost;
  end;

function FindDeckModel(ProductId: Word; out Model: TDeckModel): Boolean;
/// Angeschlossene Geräte (Gerätepfad und Produktnummer)
function FindDecks: TArray<TPair<string, Word>>;
/// Zerlegt ein Tastenbild in USB-Berichte
function DeckImageReports(const Model: TDeckModel; Key: Integer; const Image: TBytes): TArray<TBytes>;
/// Dreht das Bild passend zum Gerät und wandelt es in dessen Format um
function EncodeDeckImage(const Model: TDeckModel; Bitmap: TBitmap): TBytes;

implementation

uses
  PCD.Lang, System.Math, System.Types, System.UITypes, Vcl.Imaging.jpeg, PCD.Kernel, PCD.Color, App.Theme;

const
  Models: array [0 .. 12] of TDeckModel = (
    (ProductId: $0060; Name: 'Stream Deck'; Columns: 5; Rows: 3; Pixels: 72; Image: diBmpTurned; KeyOffset: 1;
      Mirrored: True; TouchKeys: 0; OldCommands: True),
    (ProductId: $0063; Name: 'Stream Deck Mini'; Columns: 3; Rows: 2; Pixels: 80; Image: diBmpTransposed;
      KeyOffset: 1; Mirrored: False; TouchKeys: 0; OldCommands: True),
    (ProductId: $0090; Name: 'Stream Deck Mini'; Columns: 3; Rows: 2; Pixels: 80; Image: diBmpTransposed;
      KeyOffset: 1; Mirrored: False; TouchKeys: 0; OldCommands: True),
    (ProductId: $00B3; Name: 'Stream Deck Mini'; Columns: 3; Rows: 2; Pixels: 80; Image: diBmpTransposed;
      KeyOffset: 1; Mirrored: False; TouchKeys: 0; OldCommands: True),
    (ProductId: $00B8; Name: 'Stream Deck Mini'; Columns: 3; Rows: 2; Pixels: 80; Image: diBmpTransposed;
      KeyOffset: 1; Mirrored: False; TouchKeys: 0; OldCommands: True),
    (ProductId: $006D; Name: 'Stream Deck'; Columns: 5; Rows: 3; Pixels: 72; Image: diJpegTurned; KeyOffset: 4;
      Mirrored: False; TouchKeys: 0; OldCommands: False),
    (ProductId: $0080; Name: 'Stream Deck MK.2'; Columns: 5; Rows: 3; Pixels: 72; Image: diJpegTurned;
      KeyOffset: 4; Mirrored: False; TouchKeys: 0; OldCommands: False),
    (ProductId: $00A5; Name: 'Stream Deck MK.2'; Columns: 5; Rows: 3; Pixels: 72; Image: diJpegTurned;
      KeyOffset: 4; Mirrored: False; TouchKeys: 0; OldCommands: False),
    (ProductId: $00B9; Name: 'Stream Deck MK.2'; Columns: 5; Rows: 3; Pixels: 72; Image: diJpegTurned;
      KeyOffset: 4; Mirrored: False; TouchKeys: 0; OldCommands: False),
    (ProductId: $006C; Name: 'Stream Deck XL'; Columns: 8; Rows: 4; Pixels: 96; Image: diJpegTurned;
      KeyOffset: 4; Mirrored: False; TouchKeys: 0; OldCommands: False),
    (ProductId: $008F; Name: 'Stream Deck XL'; Columns: 8; Rows: 4; Pixels: 96; Image: diJpegTurned;
      KeyOffset: 4; Mirrored: False; TouchKeys: 0; OldCommands: False),
    (ProductId: $009A; Name: 'Stream Deck Neo'; Columns: 4; Rows: 2; Pixels: 96; Image: diJpegTurned;
      KeyOffset: 4; Mirrored: False; TouchKeys: 2; OldCommands: False),
    (ProductId: $0084; Name: 'Stream Deck +'; Columns: 4; Rows: 2; Pixels: 120; Image: diJpeg; KeyOffset: 4;
      Mirrored: False; TouchKeys: 0; OldCommands: False));

  HoldMs = 350;      // länger gedrückt = dimmen statt schalten
  FadeTimeMs = 2500; // einmal ganz auf oder zu

type
  TAlive = class(TInterfacedObject)
  public
    Deck: TDeckDevice;
  end;

{ --- Windows --- }

type
  TSpDeviceInterfaceData = record
    cbSize: DWORD;
    InterfaceClassGuid: TGUID;
    Flags: DWORD;
    Reserved: ULONG_PTR;
  end;

  THidCaps = record
    Usage, UsagePage, InputLen, OutputLen, FeatureLen: Word;
    Rest: array [0 .. 26] of Word;
  end;

const
  DIGCF_PRESENT = 2;
  DIGCF_DEVICEINTERFACE = $10;

function SetupDiGetClassDevsW(ClassGuid: PGUID; Enumerator: PChar; Parent: HWND; Flags: DWORD): THandle; stdcall;
  external 'setupapi.dll';
function SetupDiEnumDeviceInterfaces(Info: THandle; DevInfo: Pointer; const ClassGuid: TGUID; Index: DWORD;
  var Data: TSpDeviceInterfaceData): BOOL; stdcall; external 'setupapi.dll';
function SetupDiGetDeviceInterfaceDetailW(Info: THandle; const Data: TSpDeviceInterfaceData; Detail: Pointer;
  Size: DWORD; Needed: PDWORD; DevInfo: Pointer): BOOL; stdcall; external 'setupapi.dll';
function SetupDiDestroyDeviceInfoList(Info: THandle): BOOL; stdcall; external 'setupapi.dll';
procedure HidD_GetHidGuid(out Guid: TGUID); stdcall; external 'hid.dll';
function HidD_GetPreparsedData(H: THandle; out Data: Pointer): ByteBool; stdcall; external 'hid.dll';
function HidD_FreePreparsedData(Data: Pointer): ByteBool; stdcall; external 'hid.dll';
function HidP_GetCaps(Data: Pointer; out Caps: THidCaps): Integer; stdcall; external 'hid.dll';
function HidD_SetFeature(H: THandle; Buffer: Pointer; Size: ULONG): ByteBool; stdcall; external 'hid.dll';
function CancelIoEx(H: THandle; Overlapped: POverlapped): BOOL; stdcall; external 'kernel32.dll';

function FindDecks: TArray<TPair<string, Word>>;
var
  Guid: TGUID;
  Info: THandle;
  D: TSpDeviceInterfaceData;
  I, Size: DWORD;
  Detail: TBytes;
  Path: string;
  P: Integer;
  Model: TDeckModel;
begin
  Result := nil;
  HidD_GetHidGuid(Guid);
  Info := SetupDiGetClassDevsW(@Guid, nil, 0, DIGCF_PRESENT or DIGCF_DEVICEINTERFACE);
  if Info = INVALID_HANDLE_VALUE then
    Exit;
  try
    I := 0;
    D.cbSize := SizeOf(D);
    while SetupDiEnumDeviceInterfaces(Info, nil, Guid, I, D) do
    begin
      Inc(I);
      Size := 0;
      SetupDiGetDeviceInterfaceDetailW(Info, D, nil, 0, @Size, nil);
      if Size < 6 then
        Continue;
      SetLength(Detail, Size + 2); // Platz für ein Textende
      FillChar(Detail[0], Length(Detail), 0);
      PDWORD(@Detail[0])^ := {$IFDEF WIN64}8{$ELSE}6{$ENDIF};
      if not SetupDiGetDeviceInterfaceDetailW(Info, D, @Detail[0], Size, nil, nil) then
        Continue;
      Path := PChar(@Detail[4]);
      P := Path.ToLower.IndexOf('vid_0fd9&pid_');
      if (P >= 0) and FindDeckModel(StrToIntDef('$' + Path.Substring(P + 13, 4), 0), Model) then
        Result := Result + [TPair<string, Word>.Create(Path, Model.ProductId)];
    end;
  finally
    SetupDiDestroyDeviceInfoList(Info);
  end;
end;

{ --- Modelle und Bilddaten --- }

function TDeckModel.KeyCount: Integer;
begin
  Result := Columns * Rows;
end;

function FindDeckModel(ProductId: Word; out Model: TDeckModel): Boolean;
var
  M: TDeckModel;
begin
  for M in Models do
    if M.ProductId = ProductId then
    begin
      Model := M;
      Exit(True);
    end;
  Result := False;
end;

function EncodeDeckImage(const Model: TDeckModel; Bitmap: TBitmap): TBytes;
var
  Turned: TBitmap;
  Jpeg: TJPEGImage;
  Stream: TBytesStream;
  X, Y, N: Integer;
  Src: TArray<PRGBTriple>;
  Dst, Pixel: PRGBTriple;
begin
  N := Bitmap.Width;
  Turned := TBitmap.Create;
  Stream := TBytesStream.Create;
  try
    Turned.PixelFormat := pf24bit;
    Turned.SetSize(N, N);
    SetLength(Src, N);
    for Y := 0 to N - 1 do
      Src[Y] := Bitmap.ScanLine[Y];
    for Y := 0 to N - 1 do
    begin
      Dst := Turned.ScanLine[Y];
      for X := 0 to N - 1 do
      begin
        case Model.Image of
          diBmpTurned, diJpegTurned:
            begin
              Pixel := Src[N - 1 - Y];
              Inc(Pixel, N - 1 - X);
            end;
          diBmpTransposed:
            begin
              Pixel := Src[X];
              Inc(Pixel, Y);
            end;
        else
          Pixel := Src[Y];
          Inc(Pixel, X);
        end;
        Dst^ := Pixel^;
        Inc(Dst);
      end;
    end;
    if Model.Image in [diBmpTurned, diBmpTransposed] then
      Turned.SaveToStream(Stream)
    else
    begin
      Jpeg := TJPEGImage.Create;
      try
        Jpeg.CompressionQuality := 92;
        Jpeg.Assign(Turned);
        Jpeg.SaveToStream(Stream);
      finally
        Jpeg.Free;
      end;
    end;
    Result := Copy(Stream.Bytes, 0, Stream.Size);
  finally
    Stream.Free;
    Turned.Free;
  end;
end;

function DeckImageReports(const Model: TDeckModel; Key: Integer; const Image: TBytes): TArray<TBytes>;
var
  Size, Head, Part, Pos, Index, N: Integer;
  R: TBytes;
  Last: Boolean;
begin
  Result := nil;
  Size := 1024;
  Head := IfThen(Model.OldCommands, 16, 8);
  Part := Size - Head;
  if Model.Image = diBmpTurned then
  begin
    Size := 8191;
    Part := (Length(Image) + 1) div 2; // das erste Modell erwartet genau zwei Teile
  end;
  if Model.Mirrored then
    Key := Key - Key mod Model.Columns + Model.Columns - 1 - Key mod Model.Columns;
  Pos := 0;
  Index := 0;
  while Pos < Length(Image) do
  begin
    N := Min(Part, Length(Image) - Pos);
    Last := Pos + N = Length(Image);
    R := nil;
    SetLength(R, Size);
    R[0] := 2;
    if Model.OldCommands then
    begin
      R[1] := 1;
      R[2] := Index + Ord(Model.Image = diBmpTurned);
      R[4] := Ord(Last);
      R[5] := Key + 1;
    end
    else
    begin
      R[1] := 7;
      R[2] := Key;
      R[3] := Ord(Last);
      R[4] := N and $FF;
      R[5] := N shr 8;
      R[6] := Index and $FF;
      R[7] := Index shr 8;
    end;
    Move(Image[Pos], R[Head], N);
    Result := Result + [R];
    Inc(Pos, N);
    Inc(Index);
  end;
end;

{ --- TDeckView --- }

constructor TDeckView.Create(Controller: TController; const Model: TDeckModel);
begin
  inherited Create;
  FController := Controller;
  FModel := Model;
  SetLength(FShown, Model.KeyCount);
  SetLength(FPressed, Model.KeyCount + Model.TouchKeys);
  FDirty := True;
end;

procedure TDeckView.Changed;
begin
  FDirty := True;
end;

procedure TDeckView.Refresh;
var
  I: Integer;
begin
  for I := 0 to High(FShown) do
    FShown[I] := '';
end;

procedure TDeckView.BuildPages;
var
  P: TPanelPage;
  Pages: TArray<TPage>;
  Reserve, Fits, Many: Boolean;
  V: TPage;
  C, R, I, Per, N: Integer;
  List: TArray<Integer>;
  Keep: string;

  procedure NewPage;
  var
    K: Integer;
  begin
    V.PageId := P.Id;
    V.Title := P.Name;
    V.Keys := nil;
    SetLength(V.Keys, FModel.KeyCount);
    for K := 0 to High(V.Keys) do
      V.Keys[K] := -1;
  end;

  function FitsPage(LastFree: Boolean): Boolean;
  var
    B: TPanelButton;
  begin
    Result := True;
    for B in P.Buttons do
      Result := Result and (B.Column < FModel.Columns) and (B.Row < FModel.Rows) and
        not(LastFree and (B.Column = FModel.Columns - 1) and (B.Row = FModel.Rows - 1));
  end;

begin
  FDirty := False;
  Keep := '';
  if FPage <= High(FPages) then
    Keep := FPages[FPage].PageId;
  Pages := nil;
  Many := FController.Engine.Project.Panels.Count > 1;
  for P in FController.Engine.Project.Panels do
  begin
    if P.Buttons = nil then
      Continue;
    Reserve := (Many or not FitsPage(False)) and (FModel.TouchKeys = 0);
    Fits := FitsPage(Reserve);
    if Fits then
    begin
      // Gleiche Anordnung wie am Bildschirm
      NewPage;
      for I := 0 to High(P.Buttons) do
        V.Keys[P.Buttons[I].Row * FModel.Columns + P.Buttons[I].Column] := I;
      Pages := Pages + [V];
      Continue;
    end;
    // Sonst der Reihe nach auf mehrere Seiten
    List := nil;
    for R := 0 to P.Rows - 1 do
      for C := 0 to P.Columns - 1 do
        if P.ButtonAt(C, R) >= 0 then
          List := List + [P.ButtonAt(C, R)];
    Per := FModel.KeyCount - Ord(Reserve);
    N := 0;
    for I := 0 to High(List) do
    begin
      if I mod Per = 0 then
      begin
        if I > 0 then
          Pages := Pages + [V];
        NewPage;
        Inc(N);
        if N > 1 then
          V.Title := Format('%s %d', [P.Name, N]);
      end;
      V.Keys[I mod Per] := List[I];
    end;
    Pages := Pages + [V];
  end;
  FPages := Pages;
  FPage := EnsureRange(FPage, 0, Max(0, High(FPages)));
  // nach dem Umsortieren auf derselben Seite bleiben
  if (FPages <> nil) and (FPages[FPage].PageId <> Keep) then
    for I := High(FPages) downto 0 do
      if FPages[I].PageId = Keep then
        FPage := I;
end;

function TDeckView.PageCount: Integer;
begin
  if FDirty then
    BuildPages;
  Result := Length(FPages);
end;

function TDeckView.PageKey: Integer;
begin
  if (PageCount > 1) and (FModel.TouchKeys = 0) then
    Result := FModel.KeyCount - 1
  else
    Result := -1;
end;

procedure TDeckView.Turn(Steps: Integer);
begin
  if PageCount > 1 then
    FPage := (FPage + Steps + PageCount) mod PageCount;
end;

function TDeckView.ButtonOf(Key: Integer; out B: TPanelButton): Boolean;
var
  P: TPanelPage;
begin
  Result := False;
  if (PageCount = 0) or (Key = PageKey) or not InRange(Key, 0, FModel.KeyCount - 1) then
    Exit;
  P := FController.Engine.Project.FindPanel(FPages[FPage].PageId);
  Result := (P <> nil) and InRange(FPages[FPage].Keys[Key], 0, High(P.Buttons));
  if Result then
    B := P.Buttons[FPages[FPage].Keys[Key]];
end;

procedure TDeckView.KeyDown(Key: Integer);
var
  B: TPanelButton;
begin
  if not InRange(Key, 0, High(FPressed)) or FPressed[Key].Active then
    Exit;
  if Key >= FModel.KeyCount then
    Turn(IfThen(Key = FModel.KeyCount, -1, 1))
  else if Key = PageKey then
    Turn(1)
  else if ButtonOf(Key, B) then
  begin
    FPressed[Key].Active := True;
    FPressed[Key].Moved := False;
    FPressed[Key].Button := B;
    FPressed[Key].Since := GetTickCount64;
    if B.Action in FaderActions then
      FFadeUp := FController.PanelState(B, nil).Value < 0.5
    else
      FController.PanelPress(B);
  end;
end;

procedure TDeckView.KeyUp(Key: Integer);
begin
  if not InRange(Key, 0, High(FPressed)) or not FPressed[Key].Active then
    Exit;
  FPressed[Key].Active := False;
  with FPressed[Key] do
    if not(Button.Action in FaderActions) then
      FController.PanelRelease(Button)
    else if not Moved then
      // kurzer Druck schaltet
      if FController.PanelState(Button, nil).Value > 0 then
        FController.PanelFader(Button, 0)
      else
        FController.PanelFader(Button, 1);
end;

procedure TDeckView.ReleaseAll;
var
  I: Integer;
begin
  for I := 0 to High(FPressed) do
    if FPressed[I].Active then
    begin
      FPressed[I].Moved := True; // kein Schalten
      KeyUp(I);
    end;
end;

function TDeckView.KeySignature(Key: Integer; out B: TPanelButton; out State: TPanelState): string;
begin
  if Key = PageKey then
    Exit(Format('page %d/%d %s', [FPage, PageCount, FPages[FPage].Title]));
  State := Default(TPanelState);
  if not ButtonOf(Key, B) then
    Exit('empty');
  State := FController.PanelState(B, nil);
  Result := Format('%s|%s|%d|%d|%d|%d|%s|%d', [State.Title, State.Sub, Ord(State.Active),
    Round(State.Value * 100), B.Color, Ord(B.Action), B.ItemId, Ord(FPressed[Key].Active)]);
end;

procedure TDeckView.DrawKey(Key: Integer; Bitmap: TBitmap);
var
  B: TPanelButton;
  State: TPanelState;
begin
  KeySignature(Key, B, State);
  Bitmap.PixelFormat := pf24bit;
  Bitmap.SetSize(FModel.Pixels, FModel.Pixels);
  Paint(Bitmap, Key, B, State);
end;

procedure TDeckView.Paint(Bitmap: TBitmap; Key: Integer; const B: TPanelButton; const State: TPanelState);
var
  C: TCanvas;
  N, X, W, I, Size: Integer;
  R, Need, Bar: TRect;
  Fill, Ink: TColor;
  Colors: TArray<TRGB>;
  Item: TShowItem;

  function P(Value: Integer): Integer; // gedacht für 72 Punkte
  begin
    Result := MulDiv(Value, N, 72);
  end;

  procedure Write(Area: TRect; const Text: string; Start: Integer; Color: TColor; Bold: Boolean);
  begin
    C.Font.Name := TextFont;
    C.Font.Color := Color;
    C.Font.Style := [];
    if Bold then
      C.Font.Style := [fsBold];
    Size := Start;
    // Schrift verkleinern, bis auch das längste Wort passt
    repeat
      C.Font.Height := -P(Size);
      Need := Rect(0, 0, Area.Width, 0);
      DrawText(C.Handle, PChar(Text), Length(Text), Need, DT_CALCRECT or DT_WORDBREAK or DT_NOPREFIX);
      Dec(Size);
    until (Size < 9) or ((Need.Width <= Area.Width) and (Need.Height <= Area.Height));
    Area.Top := Area.Top + Max(0, (Area.Height - Need.Height) div 2);
    DrawText(C.Handle, PChar(Text), Length(Text), Area, DT_CENTER or DT_WORDBREAK or DT_NOPREFIX or
      DT_END_ELLIPSIS);
  end;

begin
  C := Bitmap.Canvas;
  N := FModel.Pixels;
  C.Brush.Color := clBlack;
  C.FillRect(Rect(0, 0, N, N));
  C.Brush.Style := bsClear;
  if Key = PageKey then
  begin
    FillRound(C, Rect(P(3), P(3), N - P(3), N - P(3)), P(8), ColPanel, ColBorder);
    Write(Rect(P(6), P(8), N - P(6), P(46)), FPages[(FPage + 1) mod PageCount].Title, 13, ColText, False);
    Write(Rect(P(6), P(48), N - P(6), P(66)), Format('%d / %d  ›', [FPage + 1, PageCount]), 13, ColAccent, True);
    Exit;
  end;
  if State.Title = '' then
    Exit;
  Fill := ColRaised;
  if B.Color >= 0 then
    Fill := Blend(ColRaised, ToColor(TRGB.FromInt(B.Color)), IfThen(State.Active, 1, 0.45))
  else if State.Active then
    Fill := Blend(ColRaised, ColAccent, 0.45);
  if State.Active and (B.Action = paBlackout) then
    Fill := ColDanger;
  if FPressed[Key].Active then
    Fill := Blend(Fill, clWhite, 0.2);
  Ink := ColText;
  if GetRValue(Fill) * 3 + GetGValue(Fill) * 6 + GetBValue(Fill) > 1400 then
    Ink := ColOnAccent;
  FillRound(C, Rect(P(2), P(2), N - P(2), N - P(2)), P(8), Fill,
    TColor(IfThen(State.Active, ColAccent, ColBorder)), IfThen(State.Active, P(4), 1));
  R := Rect(P(7), P(8), N - P(7), N - P(8));
  if B.Action in FaderActions then
  begin
    Bar := Rect(P(9), N - P(19), N - P(9), N - P(11));
    FillRound(C, Bar, P(4), ColBack);
    I := Round(Bar.Width * State.Value);
    if I > P(3) then
      FillRound(C, Rect(Bar.Left, Bar.Top, Bar.Left + I, Bar.Bottom), P(4), ColAccent);
    Write(Rect(R.Left, N - P(37), R.Right, N - P(20)), State.Sub, 12, Ink, False);
    R.Bottom := N - P(37);
  end
  else if B.Action in [paGo, paBack] then
  begin
    Write(Rect(R.Left, P(36), R.Right, N - P(7)), State.Sub, 11, Ink, False);
    R.Bottom := P(36);
  end
  else if B.Action in ItemActions then
  begin
    Item := FController.Engine.Project.FindItem(B.ItemId);
    Colors := nil;
    if Item <> nil then
      Colors := FController.ItemColors(Item);
    if Colors <> nil then
    begin
      W := R.Width div Length(Colors);
      X := R.Left;
      for I := 0 to High(Colors) do
      begin
        FillRound(C, Rect(X, P(9), X + W - P(2), P(14)), P(2), ToColor(Colors[I]));
        Inc(X, W);
      end;
      R.Top := P(16);
    end;
  end;
  Write(R, State.Title, 15, Ink, True);
end;

procedure TDeckView.Tick(Now: UInt64);
var
  Key, Drawn: Integer;
  B: TPanelButton;
  State: TPanelState;
  Text: string;
  Bitmap: TBitmap;
  Step, Value: Double;
begin
  Step := 0;
  if FLastTick > 0 then
    Step := Min(200, Now - FLastTick) / FadeTimeMs;
  FLastTick := Now;
  for Key := 0 to High(FPressed) do
    if FPressed[Key].Active and (FPressed[Key].Button.Action in FaderActions) and
      (Now - FPressed[Key].Since > HoldMs) then
    begin
      FPressed[Key].Moved := True;
      Value := FController.PanelState(FPressed[Key].Button, nil).Value;
      FController.PanelFader(FPressed[Key].Button, EnsureRange(Value + IfThen(FFadeUp, Step, -Step), 0, 1));
    end;
  if not Assigned(FOnImage) then
    Exit;
  Bitmap := nil;
  Drawn := 0;
  try
    for Key := 0 to FModel.KeyCount - 1 do
    begin
      Text := KeySignature(Key, B, State);
      if Text = FShown[Key] then
        Continue;
      // Beim Blättern nicht alle Tasten in einem Durchgang: die Bedienung bleibt flüssig
      Inc(Drawn);
      if Drawn > 16 then
        Break;
      FShown[Key] := Text;
      if Bitmap = nil then
        Bitmap := TBitmap.Create;
      Bitmap.PixelFormat := pf24bit;
      Bitmap.SetSize(FModel.Pixels, FModel.Pixels);
      Paint(Bitmap, Key, B, State);
      GdiFlush;
      FOnImage(Key, EncodeDeckImage(FModel, Bitmap));
    end;
  finally
    Bitmap.Free;
  end;
end;

{ --- TDeckDevice --- }

constructor TDeckDevice.Create(Controller: TController; const APath: string; const Model: TDeckModel;
  const Post: TPostProc);
var
  Data: Pointer;
  Caps: THidCaps;
  A: TAlive;
begin
  inherited Create;
  Path := APath;
  FPost := Post;
  FBrightness := -1;
  FLock := TCriticalSection.Create;
  FStop := TEvent.Create(nil, True, False, '');
  FWork := TEvent.Create(nil, False, False, '');
  FImages := TDictionary<Integer, TBytes>.Create;
  FView := TDeckView.Create(Controller, Model);
  SetLength(FKeys, Model.KeyCount + Model.TouchKeys);
  A := TAlive.Create;
  A.Deck := Self;
  FAlive := A;
  FHandle := CreateFile(PChar(Path), GENERIC_READ or GENERIC_WRITE, FILE_SHARE_READ or FILE_SHARE_WRITE, nil,
    OPEN_EXISTING, FILE_FLAG_OVERLAPPED, 0);
  if FHandle = INVALID_HANDLE_VALUE then
  begin
    Error := Tr('Kein Zugriff: ') + SysErrorMessage(GetLastError).Trim;
    Exit;
  end;
  FReportSize := IfThen(Model.Image = diBmpTurned, 8191, 1024);
  FFeatureSize := IfThen(Model.OldCommands, 17, 32);
  FInputSize := 512;
  if HidD_GetPreparsedData(FHandle, Data) then
  begin
    FillChar(Caps, SizeOf(Caps), 0);
    HidP_GetCaps(Data, Caps);
    HidD_FreePreparsedData(Data);
    if Caps.OutputLen > 0 then
      FReportSize := Caps.OutputLen;
    if Caps.FeatureLen > 0 then
      FFeatureSize := Caps.FeatureLen;
    if Caps.InputLen > 0 then
      FInputSize := Caps.InputLen;
  end;
  FView.OnImage :=
    procedure(Key: Integer; Image: TBytes)
    begin
      FLock.Enter;
      try
        FImages.AddOrSetValue(Key, Image);
      finally
        FLock.Leave;
      end;
      FWork.SetEvent;
    end;
  FReader := TReader.Create(True);
  FReader.Deck := Self;
  FReader.Start;
  FWriter := TWriter.Create(True);
  FWriter.Deck := Self;
  FWriter.Start;
end;

destructor TDeckDevice.Destroy;
begin
  if FAlive <> nil then
    (FAlive as TAlive).Deck := nil;
  if FView <> nil then
    FView.ReleaseAll;
  if FStop <> nil then
    FStop.SetEvent;
  FReader.Free;
  FWriter.Free;
  if (FHandle <> INVALID_HANDLE_VALUE) and (FHandle <> 0) then
  begin
    // Das Gerät zeigt wieder sein Logo
    if (FView <> nil) and not FLost then
      if FView.Model.OldCommands then
        SetFeature([$0B, $63])
      else
        SetFeature([$03, $02]);
    CloseHandle(FHandle);
  end;
  FView.Free;
  FImages.Free;
  FWork.Free;
  FStop.Free;
  FLock.Free;
  inherited;
end;

procedure TDeckDevice.SetFeature(const Data: array of Byte);
var
  B: TBytes;
begin
  SetLength(B, Max(FFeatureSize, Length(Data)));
  FillChar(B[0], Length(B), 0);
  Move(Data[0], B[0], Length(Data));
  HidD_SetFeature(FHandle, @B[0], Length(B));
end;

procedure TDeckDevice.SetBrightness(Percent: Integer);
begin
  FLock.Enter;
  FBrightness := EnsureRange(Percent, 0, 100);
  FLock.Leave;
  FWork.SetEvent;
end;

function TDeckDevice.Write(const Data: TBytes): Boolean;
var
  O: TOverlapped;
  B: TBytes;
  Done: DWORD;
  Handles: array [0 .. 1] of THandle;
begin
  B := Copy(Data);
  SetLength(B, FReportSize);
  FillChar(O, SizeOf(O), 0);
  O.hEvent := CreateEvent(nil, True, False, nil);
  try
    Done := 0;
    if not WriteFile(FHandle, B[0], Length(B), Done, @O) then
    begin
      if GetLastError <> ERROR_IO_PENDING then
        Exit(False);
      Handles[0] := O.hEvent;
      Handles[1] := FStop.Handle;
      if WaitForMultipleObjects(2, @Handles, False, 2000) <> WAIT_OBJECT_0 then
        CancelIoEx(FHandle, @O);
    end;
    // wartet auch nach dem Abbrechen, damit der Puffer frei ist
    Result := GetOverlappedResult(FHandle, O, Done, True);
  finally
    CloseHandle(O.hEvent);
  end;
end;

procedure TDeckDevice.TWriter.Execute;
var
  Todo: TArray<TPair<Integer, TBytes>>;
  P: TPair<Integer, TBytes>;
  R: TBytes;
  Bright: Integer;
  M: TDeckModel;
begin
  NameThreadForDebugging('Stream Deck: Bilder');
  M := Deck.FView.Model;
  while Deck.FStop.WaitFor(0) <> wrSignaled do
  begin
    Deck.FWork.WaitFor(200);
    Deck.FLock.Enter;
    try
      Todo := Deck.FImages.ToArray;
      Deck.FImages.Clear;
      Bright := Deck.FBrightness;
      Deck.FBrightness := -1;
    finally
      Deck.FLock.Leave;
    end;
    if Bright >= 0 then
      if M.OldCommands then
        Deck.SetFeature([$05, $55, $AA, $D1, $01, Bright])
      else
        Deck.SetFeature([$03, $08, Bright]);
    for P in Todo do
      for R in DeckImageReports(M, P.Key, P.Value) do
      begin
        if Deck.FStop.WaitFor(0) = wrSignaled then
          Exit;
        if not Deck.Write(R) then
          Break; // abgezogen: der Empfang meldet das
      end;
  end;
end;

procedure TDeckDevice.TReader.Execute;
var
  O: TOverlapped;
  B: TBytes;
  Done: DWORD;
  Handles: array [0 .. 1] of THandle;
  Alive: IInterface;

  procedure Deliver(const Report: TBytes; Gone: Boolean);
  begin
    Deck.FPost(
      procedure
      var
        D: TDeckDevice;
      begin
        D := (Alive as TAlive).Deck;
        if D = nil then
          Exit;
        if Gone then
        begin
          D.FLost := True;
          D.FView.ReleaseAll;
        end
        else
          D.Keys(Report);
      end);
  end;

begin
  NameThreadForDebugging('Stream Deck: Tasten');
  Alive := Deck.FAlive;
  FillChar(O, SizeOf(O), 0);
  O.hEvent := CreateEvent(nil, True, False, nil);
  try
    Handles[0] := O.hEvent;
    Handles[1] := Deck.FStop.Handle;
    while Deck.FStop.WaitFor(0) <> wrSignaled do
    begin
      B := nil;
      SetLength(B, Deck.FInputSize);
      ResetEvent(O.hEvent);
      Done := 0;
      if not ReadFile(Deck.FHandle, B[0], Length(B), Done, @O) then
      begin
        if GetLastError <> ERROR_IO_PENDING then
        begin
          Deliver(nil, True);
          Exit;
        end;
        if WaitForMultipleObjects(2, @Handles, False, INFINITE) <> WAIT_OBJECT_0 then
        begin
          CancelIoEx(Deck.FHandle, @O);
          GetOverlappedResult(Deck.FHandle, O, Done, True);
          Exit;
        end;
      end;
      if not GetOverlappedResult(Deck.FHandle, O, Done, True) then
      begin
        Deliver(nil, True);
        Exit;
      end;
      SetLength(B, Done);
      if Done > 0 then
        Deliver(B, False);
    end;
  finally
    CloseHandle(O.hEvent);
  end;
end;

procedure TDeckDevice.Keys(const Report: TBytes);
var
  M: TDeckModel;
  I, K: Integer;
  IsDown: Boolean;
begin
  M := FView.Model;
  if (Length(Report) < M.KeyOffset + Length(FKeys)) or (Report[0] <> 1) or
    ((M.KeyOffset = 4) and (Report[1] <> 0)) then // andere Berichte: Drehregler, Touchstreifen
    Exit;
  for I := 0 to High(FKeys) do
  begin
    K := I;
    if M.Mirrored then
      K := I - I mod M.Columns + M.Columns - 1 - I mod M.Columns;
    IsDown := Report[M.KeyOffset + I] <> 0;
    if IsDown = FKeys[K] then
      Continue;
    FKeys[K] := IsDown;
    if IsDown then
      FView.KeyDown(K)
    else
      FView.KeyUp(K);
  end;
end;

end.
