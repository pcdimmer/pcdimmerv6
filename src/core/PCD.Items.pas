unit PCD.Items;

{ Alles, was in einem Projekt gestartet werden kann: Szenen, Sequenzen, Effekte,
  Knotensteuerungen und Cuelisten, dazu die Seiten des Kontrollpanels.
  Die Klassen enthalten nur Daten und deren JSON-Form, den Ablauf übernehmen
  PCD.Flow und PCD.Engine. }

interface

uses
  System.SysUtils, System.JSON, System.Generics.Collections, PCD.Types;

type
  TProjectItem = class
  public
    Id: string;
    Name: string;
    constructor Create; virtual;
  end;

  TSceneValue = record
    FixtureId: string;
    Attribute: string; // Kanalschlüssel, bei Matrixgeräten auch "r@3" für Zelle 3
    Value: Double;     // 0..1
    FadeMs: Integer;   // -1 = Zeit der Szene
    DelayMs: Integer;
  end;

  TItemKind = (ikScene, ikSequence, ikEffect, ikNodes, ikCueList, ikTimeline, ikAudio, ikSchedule);
  TItemKinds = set of TItemKind;

  { --- Woher der Takt kommt --- }

  TBeatSource = (bsInternal, bsAudio, bsManual);

  TBeatSettings = record
    Source: TBeatSource;
    LowHz, HighHz: Double; // Frequenzbereich, in dem die Schläge gesucht werden
    Sensitivity: Double;   // 0..1
    class function Default: TBeatSettings; static;
    /// Bringt alle Werte in den erlaubten Bereich
    procedure Limit;
    procedure Save(O: TJSONObject);
    procedure Load(O: TJSONObject);
  end;

  /// Startbares Element
  TShowItem = class(TProjectItem)
  public
    Category: string;
    FadeMs: Integer;
    ReleaseMs: Integer;
    constructor Create; override;
    class function Kind: TItemKind; virtual; abstract;
    procedure Save(O: TJSONObject); virtual;
    procedure Load(O: TJSONObject); virtual;
    procedure RemoveFixture(const FixtureId: string); virtual;
    /// Entfernt Verweise auf andere Elemente, die es nicht mehr gibt
    function KeepItems(const Exists: TPredicate<string>): Integer; virtual;
    function KeepFixtures(const Exists: TPredicate<string>): Integer; virtual;
  end;
  TShowItemClass = class of TShowItem;

  TScene = class(TShowItem)
  public
    Values: TArray<TSceneValue>;
    class function Kind: TItemKind; override;
    procedure Save(O: TJSONObject); override;
    procedure Load(O: TJSONObject); override;
    function KeepFixtures(const Exists: TPredicate<string>): Integer; override;
    procedure SetValue(const FixtureId, Attribute: string; Value: Double;
      FadeMs: Integer = -1; DelayMs: Integer = 0);
  end;

  { --- Sequenz (früher "Effekt" im Effektsequenzer) --- }

  TSequenceStep = record
    Name: string;
    SceneIds: TArray<string>;
    Values: TArray<TSceneValue>; // eigene Werte, haben Vorrang vor den Szenen
    FadeMs: Integer;             // Überblendung in diesen Schritt
    HoldMs: Integer;             // danach stehen lassen
    Beats: Double;               // Dauer in Takten, wenn die Sequenz dem Takt folgt
    class function Create(AFadeMs, AHoldMs: Integer): TSequenceStep; static;
  end;

  TSequenceMode = (smForward, smBackward, smPingPong, smRandom);

  TSequence = class(TShowItem)
  public
    Steps: TArray<TSequenceStep>;
    Mode: TSequenceMode;
    Loops: Integer; // 0 = endlos
    Speed: Double;  // 1 = normal
    OnBeat: Boolean;
    constructor Create; override;
    class function Kind: TItemKind; override;
    procedure Save(O: TJSONObject); override;
    procedure Load(O: TJSONObject); override;
    function KeepItems(const Exists: TPredicate<string>): Integer; override;
    function KeepFixtures(const Exists: TPredicate<string>): Integer; override;
  end;

  { --- Effekt: fortlaufende Bewegung, Helligkeits- oder Farbwelle --- }

  TEffectTarget = (etPosition, etDimmer, etColor, etMood);
  TEffectShape = (
    esCircle, esEight, esLineH, esLineV, esSquare, esCustom, // Position
    esWave, esFadeOut, esFadeIn, esPulse, esSparkle,         // Helligkeit
    esRainbow, esTwoColors, esChase,                         // Farbe
    // Stimmung: fertige Effekte aus Farbe und Helligkeit
    esFire, esCandle, esStorm, esWater, esSunrise, esSunset, esTelevision, esBrokenLamp,
    esPolice, esBreathe, esStars, esDisco);
  TEffectShapes = set of TEffectShape;

  TPathPoint = record
    X, Y: Double; // -1..1
    class function Create(AX, AY: Double): TPathPoint; static;
  end;

  /// In welcher Reihenfolge ein Effekt über die Geräte und Pixel läuft
  TEffectOrder = (eoList, eoAcross, eoDepth, eoHeight);

  TEffect = class(TShowItem)
  public
    Target: TEffectTarget;
    Shape: TEffectShape;
    FixtureIds: TArray<string>;
    Points: TArray<TPathPoint>; // eigene Figur
    SizePan, SizeTilt: Double;  // Anteil am ganzen Bereich, 0..1
    FixedCenter: Boolean;       // sonst um die Position der laufenden Szene
    CenterPan, CenterTilt: Double;
    Low, High: Double;          // Helligkeitswelle; Stimmung: Low = Anteil, der immer leuchtet
    Color1, Color2: Integer;    // $RRGGBB
    LightOn: Boolean;           // Dimmer und Shutter öffnen (nur Farbe)
    Spread: Double;             // Versatz über alle Geräte, 1 = ein ganzer Umlauf
    Wings: Boolean;             // von beiden Seiten gespiegelt
    Backwards: Boolean;
    Pixels: Boolean;            // jeder Pixel für sich, sonst das ganze Gerät
    Order: TEffectOrder;
    Width: Double;              // Lauflicht: so viel der Strecke leuchtet zugleich
    CycleMs: Integer;           // Dauer eines Umlaufs
    OnBeat: Boolean;
    CycleBeats: Double;
    Speed: Double;
    constructor Create; override;
    /// Stellt eine Stimmung so ein, dass sie ohne weitere Handgriffe gut aussieht
    procedure SetMood(AShape: TEffectShape);
    class function Kind: TItemKind; override;
    procedure Save(O: TJSONObject); override;
    procedure Load(O: TJSONObject); override;
    function KeepFixtures(const Exists: TPredicate<string>): Integer; override;
  end;

  { --- Knotensteuerung: Lichtpunkte auf der Bühne färben umliegende Geräte --- }

  TLightNode = record
    Name: string;
    X, Y, Radius: Double; // Meter
    Color: Integer;       // $RRGGBB
    White, Amber: Double;
    Level: Double;
  end;

  TNodeSet = class(TShowItem)
  public
    Nodes: TArray<TLightNode>;
    FixtureIds: TArray<string>; // leer = alle
    constructor Create; override;
    class function Kind: TItemKind; override;
    procedure Save(O: TJSONObject); override;
    procedure Load(O: TJSONObject); override;
    function KeepFixtures(const Exists: TPredicate<string>): Integer; override;
  end;

  { --- Cueliste: jeder Cue beschreibt, was dann auf der Bühne läuft --- }

  TCue = record
    Name, Comment: string;
    ItemIds: TArray<string>;
    FadeMs: Integer;   // -1 = Zeiten der einzelnen Elemente
    FollowMs: Integer; // -1 = auf GO warten
    class function Create(const AName: string): TCue; static;
  end;

  TCueList = class(TShowItem)
  public
    Cues: TArray<TCue>;
    Wrap: Boolean; // nach dem letzten Cue wieder von vorn
    class function Kind: TItemKind; override;
    procedure Save(O: TJSONObject); override;
    procedure Load(O: TJSONObject); override;
    function KeepItems(const Exists: TPredicate<string>): Integer; override;
  end;

  { --- Zeitleiste (früher Audioeffektplayer und Timecodeplayer) --- }

  /// Ein Block auf der Zeitleiste: ein Element der Lichtsteuerung oder ein Stück Musik
  TClip = record
    Id: string;
    ItemId: string;    // Lichtspur: Szene, Sequenz, Effekt oder Lichtpunkte
    FileName: string;  // Musikspur
    StartMs, LengthMs: Integer;
    FadeInMs, FadeOutMs: Integer; // liegen innerhalb der Länge
    OffsetMs: Integer; // Musik: so viel vom Anfang der Datei auslassen
    Volume: Double;
    class function Create(AStartMs, ALengthMs: Integer): TClip; static;
    function EndMs: Integer;
    procedure LimitFades;
    /// Verschiebt den Anfang, das Ende bleibt
    procedure CutStart(NewStartMs: Integer);
  end;

  TTrack = record
    Name: string;
    Audio: Boolean;
    Muted: Boolean;
    Volume: Double;  // nur Musik
    Height: Integer; // Höhe in der Anzeige, 96 dpi
    Clips: TArray<TClip>;
    class function Create(const AName: string; AAudio: Boolean): TTrack; static;
  end;

  TMarker = record
    TimeMs: Integer;
    Name: string;
  end;

  TTimeline = class(TShowItem)
  public
    Tracks: TArray<TTrack>; // die oberste Spur hat Vorrang
    Markers: TArray<TMarker>;
    Loop: Boolean;
    LoopFromMs, LoopToMs: Integer; // gleich = die ganze Zeitleiste
    Bpm: Double;            // 0 = kein eigener Takt
    BeatOffsetMs: Integer;  // Zeitpunkt des ersten Schlags
    BeatsPerBar: Integer;
    Timecode: Boolean;      // folgt MIDI-Timecode statt selbst zu laufen
    TimecodeOffsetMs: Integer; // Timecode am Anfang der Zeitleiste
    Volume: Double;
    constructor Create; override;
    class function Kind: TItemKind; override;
    procedure Save(O: TJSONObject); override;
    procedure Load(O: TJSONObject); override;
    function KeepItems(const Exists: TPredicate<string>): Integer; override;
    /// Übernimmt Spuren und Marken als unabhängige Kopie
    procedure CopyContent(Source: TTimeline);
    /// Ende des letzten Blocks
    function LengthMs: Integer;
    function HasAudio: Boolean;
    function FindClip(const ClipId: string; out Track, Index: Integer): Boolean;
    function GetClip(const ClipId: string; out Clip: TClip): Boolean;
    procedure SetClip(const Clip: TClip);
    /// Fügt den Block ein und macht ihm Platz
    procedure AddClip(Track: Integer; const Clip: TClip; Cut: Boolean = False);
    procedure DeleteClips(const Ids: TArray<string>);
    /// Verschiebt Blöcke gemeinsam, auf Wunsch auf andere Spuren derselben Art.
    /// Begrenzt die Verschiebung so, dass alle auf der Zeitleiste bleiben.
    procedure MoveClips(const Ids: TArray<string>; DeltaMs, DeltaTracks: Integer);
    /// Macht den genannten Blöcken Platz: Wer teilweise überlappt, wird übergeblendet
    /// (Cut: abgeschnitten), wer ganz verdeckt ist, entfällt.
    procedure Settle(const Ids: TArray<string>; Cut: Boolean = False);
    /// Teilt die Blöcke an dieser Stelle; liefert die Ids der rechten Hälften
    function SplitClips(const Ids: TArray<string>; AtMs: Integer): TArray<string>;
    /// Kopiert Blöcke um die Zeit versetzt; liefert die Ids der Kopien
    function DuplicateClips(const Ids: TArray<string>; DeltaMs: Integer): TArray<string>;
    procedure SetMarker(TimeMs: Integer; const AName: string);
    procedure DeleteMarker(TimeMs: Integer);
  end;

  { --- Audioszene --- }

  /// Spielt eine Datei ab und verändert kein Licht. FadeMs und ReleaseMs gelten für den Ton
  TAudioScene = class(TShowItem)
  public
    FileName: string;
    Volume: Double; // 0..1
    Pan: Double;    // -1 = links, 0 = Mitte, 1 = rechts
    constructor Create; override;
    class function Kind: TItemKind; override;
    procedure Save(O: TJSONObject); override;
    procedure Load(O: TJSONObject); override;
  end;

  { --- Zeitsteuerung --- }

  TScheduleMode = (smOnce, smDaily, smWeekly);

  /// Startet und beendet ein Element zu festen Zeiten. "Läuft", solange sie eingeschaltet
  /// ist; das wird mitgespeichert und gilt damit auch nach dem nächsten Programmstart
  TSchedule = class(TShowItem)
  public
    Enabled: Boolean;
    ItemId: string;
    Mode: TScheduleMode;
    Days: Byte;                 // Bit 0 = Montag, nur bei smWeekly
    StartOn, StopOn: Boolean;
    StartAt, StopAt: TDateTime; // Ortszeit; das Datum gilt nur bei smOnce
    constructor Create; override;
    class function Kind: TItemKind; override;
    procedure Save(O: TJSONObject); override;
    procedure Load(O: TJSONObject); override;
    function KeepItems(const Exists: TPredicate<string>): Integer; override;
    /// Letzter Zeitpunkt bis einschließlich Now; False = es gab noch keinen
    function LastEvent(Now: TDateTime; out At: TDateTime; out Start: Boolean): Boolean;
    /// Nächster Zeitpunkt nach Now
    function NextEvent(Now: TDateTime; out At: TDateTime; out Start: Boolean): Boolean;
    /// Jetzt ist zwischen Start und Ende
    function Inside(Now: TDateTime): Boolean;
    /// Alles, was für das Schalten zählt, als Text
    function Signature: string;
  private
    function Events(Now: TDateTime): TArray<TPair<TDateTime, Boolean>>;
  end;

  { --- Kontrollpanel --- }

  TPanelAction = (paToggle, paFlash, paSolo, paFader, paGo, paBack, paBlackout,
    paStopAll, paTap, paMaster);

  TPanelButton = record
    Column, Row: Integer;
    Action: TPanelAction;
    ItemId: string;
    Title: string;  // leer = Name des Elements
    Color: Integer; // $RRGGBB oder -1
  end;

  /// Zuordnung eines MIDI-Reglers oder einer freien Taste am Bedienpult
  TRemoteBinding = record
    Source: string;    // "midi:cc:1:7", "midi:note:1:60", "pult:62"
    Action: TPanelAction;
    ItemId: string;
    Attribute: string; // nicht leer: Eigenschaft von Geräten statt einer Aktion
    GroupId: string;   // leer = die gerade ausgewählten Geräte
    Relative: Boolean; // Endlosregler, der nur Schritte meldet
    procedure Save(O: TJSONObject);
    function Load(O: TJSONObject): Boolean;
  end;

  TPanelPage = class(TProjectItem)
  public
    Columns, Rows: Integer;
    Buttons: TArray<TPanelButton>;
    constructor Create; override;
    procedure Save(O: TJSONObject);
    procedure Load(O: TJSONObject);
    function KeepItems(const Exists: TPredicate<string>): Integer;
    /// Index des Feldes oder -1
    function ButtonAt(Column, Row: Integer): Integer;
    procedure SetButton(const B: TPanelButton);
    procedure DeleteButton(Column, Row: Integer);
  end;

const
  MaxPanelColumns = 12;
  MaxPanelRows = 10;
  MinStepMs = 25; // ein Schritt des Kernels
  MinClipMs = 50;
  MaxTimelineMs = 24 * 3600 * 1000;
  MinTrackHeight = 30;
  MaxTrackHeight = 240;

  ItemKindKeys: array [TItemKind] of string = ('scene', 'sequence', 'effect', 'nodes', 'cuelist', 'timeline', 'audio', 'schedule');
  ItemKindNames: array [TItemKind] of string = ('Szene', 'Sequenz', 'Effekt', 'Knotensteuerung', 'Cueliste', 'Zeitleiste', 'Audioszene', 'Zeitsteuerung');
  EffectShapeNames: array [TEffectShape] of string = ('Kreis', 'Acht', 'Seitwärts', 'Auf und ab',
    'Quadrat', 'Eigene Figur', 'Welle', 'Abklingen', 'Aufblenden', 'Blitz', 'Funkeln', 'Regenbogen',
    'Zwei Farben', 'Lauflicht', 'Feuer', 'Kerze', 'Gewitter', 'Wasser', 'Sonnenaufgang', 'Sonnenuntergang',
    'Fernseher', 'Defekte Lampe', 'Blaulicht', 'Atmen', 'Sterne', 'Disco');
  EffectOrderNames: array [TEffectOrder] of string = ('Reihenfolge der Liste', 'von links nach rechts', 'von hinten nach vorne',
    'von unten nach oben');
  EffectOrderKeys: array [TEffectOrder] of string = ('list', 'leftToRight', 'backToFront', 'bottomToTop');
  EffectShapesFor: array [TEffectTarget] of TEffectShapes = ([esCircle .. esCustom],
    [esWave .. esSparkle], [esRainbow .. esChase], [esFire .. esDisco]);
  /// Laufen einmal durch und bleiben dann stehen
  OneShotMoods = [esSunrise, esSunset];
type
  TMoodInfo = record
    Hint: string;
    ColorCount: Integer;
    Color1, Color2: Integer;
    Low: Double;
    CycleMs: Integer;
    Separate: Boolean; // jedes Gerät für sich
    OnBeat: Boolean;
    FadeMs: Integer;
  end;

const
  Moods: array [esFire .. esDisco] of TMoodInfo = (
    (Hint: 'Lodernde Flammen'; ColorCount: 2; Color1: $FF2800; Color2: $FF8C14; Low: 0.15; CycleMs: 1000; Separate: True; FadeMs: 1000),
    (Hint: 'Ruhig, ab und zu Zugluft'; ColorCount: 1; Color1: $FF7A1E; Color2: $FF7A1E; Low: 0.4; CycleMs: 1000; Separate: True; FadeMs: 1000),
    (Hint: 'Blitze in der Nacht'; ColorCount: 2; Color1: $0A1E78; Color2: $E1EBFF; Low: 0.1; CycleMs: 6000; Separate: True; FadeMs: 500),
    (Hint: 'Wellen und Lichtreflexe'; ColorCount: 2; Color1: $0028FF; Color2: $00D2C8; Low: 0.4; CycleMs: 6000; Separate: True; FadeMs: 1500),
    (Hint: 'Wird langsam hell'; ColorCount: 2; Color1: $FF2800; Color2: $FFC88C; Low: 0; CycleMs: 60000; Separate: False; FadeMs: 0),
    (Hint: 'Wird langsam dunkel'; ColorCount: 2; Color1: $FF2800; Color2: $FFC88C; Low: 0; CycleMs: 60000; Separate: False; FadeMs: 500),
    (Hint: 'Flackert im Wohnzimmer'; ColorCount: 2; Color1: $1E50FF; Color2: $C8DCFF; Low: 0.1; CycleMs: 1000; Separate: False; FadeMs: 300),
    (Hint: 'Wackelkontakt, Neonröhre'; ColorCount: 1; Color1: $FFFFFF; Color2: $FFFFFF; Low: 0; CycleMs: 3000; Separate: True; FadeMs: 0),
    (Hint: 'Polizei oder Rettungswagen'; ColorCount: 2; Color1: $0014FF; Color2: $0014FF; Low: 0; CycleMs: 1000; Separate: True; FadeMs: 0),
    (Hint: 'Sanft heller und dunkler'; ColorCount: 1; Color1: $FFA050; Color2: $FFA050; Low: 0.15; CycleMs: 6000; Separate: False; FadeMs: 1000),
    (Hint: 'Einzelne Sterne funkeln'; ColorCount: 2; Color1: $0A1478; Color2: $E6F0FF; Low: 0.08; CycleMs: 3000; Separate: True; FadeMs: 1500),
    (Hint: 'Bunte Farben im Takt'; ColorCount: 0; Color1: $FF0000; Color2: $0000FF; Low: 0.3; CycleMs: 500; Separate: True; OnBeat: True; FadeMs: 0));

  /// Diese Aktionen brauchen ein Element
  ItemActions = [paToggle, paFlash, paSolo, paFader, paGo, paBack];
  FaderActions = [paFader, paMaster];
  /// Diese Arten können Blöcke auf einer Zeitleiste sein
  ClipKinds = [ikScene .. ikNodes];

function HasId(const List: TArray<string>; const Id: string): Boolean;
function ItemClass(Kind: TItemKind): TShowItemClass;
/// Schlüssel eines Effekts in der Projektdatei, z. B. "rainbow"
function EffectShapeKey(Shape: TEffectShape): string;
function EffectShapeFromKey(const Key: string; out Shape: TEffectShape): Boolean;
/// nil, wenn der Typ unbekannt ist
function ItemClassFromKey(const Key: string): TShowItemClass;

implementation

uses
  System.Math, System.DateUtils, PCD.Json;

const
  ModeKeys: array [TSequenceMode] of string = ('forward', 'backward', 'pingpong', 'random');
  TargetKeys: array [TEffectTarget] of string = ('position', 'dimmer', 'color', 'mood');
  ShapeKeys: array [TEffectShape] of string = ('circle', 'eight', 'horizontal', 'vertical', 'square',
    'custom', 'wave', 'fadeOut', 'fadeIn', 'pulse', 'sparkle', 'rainbow', 'twoColors', 'chase',
    'fire', 'candle', 'storm', 'water', 'sunrise', 'sunset', 'television', 'brokenLamp', 'police',
    'breathe', 'stars', 'disco');
  ActionKeys: array [TPanelAction] of string = ('toggle', 'flash', 'solo', 'fader', 'go', 'back',
    'blackout', 'stopAll', 'tap', 'master');
  MaxTimeMs = 24 * 3600 * 1000;
  BeatKeys: array [TBeatSource] of string = ('internal', 'audio', 'manual');
  ScheduleKeys: array [TScheduleMode] of string = ('once', 'daily', 'weekly');

function KeyIndex(const Keys: array of string; const Key: string; Default: Integer = 0): Integer;
begin
  for Result := 0 to High(Keys) do
    if SameText(Keys[Result], Key) then
      Exit;
  Result := Default;
end;

function HasId(const List: TArray<string>; const Id: string): Boolean;
var
  S: string;
begin
  for S in List do
    if S = Id then
      Exit(True);
  Result := False;
end;

function ItemClass(Kind: TItemKind): TShowItemClass;
const
  Classes: array [TItemKind] of TShowItemClass = (TScene, TSequence, TEffect, TNodeSet, TCueList, TTimeline, TAudioScene, TSchedule);
begin
  Result := Classes[Kind];
end;

function ItemClassFromKey(const Key: string): TShowItemClass;
var
  I: Integer;
begin
  I := KeyIndex(ItemKindKeys, Key, -1);
  if I < 0 then
    Result := nil
  else
    Result := ItemClass(TItemKind(I));
end;

{ --- JSON-Hilfen --- }

procedure PutList(O: TJSONObject; const Name: string; const List: TArray<string>);
var
  A: TJSONArray;
  S: string;
begin
  A := TJSONArray.Create;
  O.AddPair(Name, A);
  for S in List do
    A.Add(S);
end;

function GetList(O: TJSONObject; const Name: string): TArray<string>;
var
  A: TJSONArray;
  V: TJSONValue;
begin
  Result := nil;
  A := O.Arr(Name);
  if A <> nil then
    for V in A do
      if V.Value <> '' then
        Result := Result + [V.Value];
end;

procedure PutColor(O: TJSONObject; const Name: string; Color: Integer);
begin
  O.PutStr(Name, '#' + IntToHex(Color and $FFFFFF, 6));
end;

function GetColor(O: TJSONObject; const Name: string; Default: Integer): Integer;
begin
  Result := StrToIntDef(O.Str(Name).Replace('#', '$'), Default);
  if (Result < 0) or (Result > $FFFFFF) then
    Result := Default;
end;

function GetTime(O: TJSONObject; const Name: string; Default: Integer; Lowest: Integer = 0): Integer;
begin
  Result := EnsureRange(O.Int(Name, Default), Lowest, MaxTimeMs);
end;

procedure PutValues(O: TJSONObject; const Values: TArray<TSceneValue>);
var
  A: TJSONArray;
  VO: TJSONObject;
  V: TSceneValue;
begin
  A := TJSONArray.Create;
  O.AddPair('values', A);
  for V in Values do
  begin
    VO := TJSONObject.Create;
    A.AddElement(VO);
    VO.PutStr('fixture', V.FixtureId);
    VO.PutStr('attribute', V.Attribute);
    VO.PutNum('value', V.Value);
    if V.FadeMs >= 0 then
      VO.PutInt('fadeMs', V.FadeMs);
    if V.DelayMs > 0 then
      VO.PutInt('delayMs', V.DelayMs);
  end;
end;

function GetValues(O: TJSONObject): TArray<TSceneValue>;
var
  A: TJSONArray;
  V: TJSONValue;
  S: TSceneValue;
  N: Integer;
  Room: Double;
begin
  Result := nil;
  A := O.Arr('values');
  if A = nil then
    Exit;
  SetLength(Result, A.Count);
  N := 0;
  for V in A do
    if V is TJSONObject then
    begin
      S.FixtureId := TJSONObject(V).Str('fixture');
      S.Attribute := TJSONObject(V).Str('attribute');
      S.Value := TJSONObject(V).Num('value', -9);
      S.FadeMs := GetTime(TJSONObject(V), 'fadeMs', -1, -1);
      S.DelayMs := GetTime(TJSONObject(V), 'delayMs', 0);
      // Ungültige Werte bekommen kein Gerät und fallen bei KeepFixtures heraus
      Room := MaxExtra * Ord(IsAimKey(S.Attribute));
      if (S.Attribute = '') or not InRange(S.Value, -Room, 1 + Room) then
        S.FixtureId := '';
      Result[N] := S;
      Inc(N);
    end;
  SetLength(Result, N);
end;

function FilterValues(var Values: TArray<TSceneValue>; const Exists: TPredicate<string>): Integer;
var
  I, N: Integer;
begin
  N := 0;
  for I := 0 to High(Values) do
    if (Values[I].FixtureId <> '') and Exists(Values[I].FixtureId) then
    begin
      Values[N] := Values[I];
      Inc(N);
    end;
  Result := Length(Values) - N;
  SetLength(Values, N);
end;

function FilterList(var List: TArray<string>; const Exists: TPredicate<string>): Integer;
var
  I, N: Integer;
begin
  N := 0;
  for I := 0 to High(List) do
    if Exists(List[I]) then
    begin
      List[N] := List[I];
      Inc(N);
    end;
  Result := Length(List) - N;
  SetLength(List, N);
end;

{ TProjectItem }

constructor TProjectItem.Create;
begin
  inherited;
  Id := NewId;
end;

{ TShowItem }

constructor TShowItem.Create;
begin
  inherited;
  FadeMs := 1000;
  ReleaseMs := 1000;
end;

procedure TShowItem.Save(O: TJSONObject);
begin
  O.PutStr('id', Id);
  O.PutStr('name', Name);
  O.PutStr('category', Category);
  O.PutInt('fadeMs', FadeMs);
  O.PutInt('releaseMs', ReleaseMs);
end;

procedure TShowItem.Load(O: TJSONObject);
begin
  Id := O.Str('id');
  Name := O.Str('name');
  Category := O.Str('category');
  FadeMs := GetTime(O, 'fadeMs', FadeMs);
  ReleaseMs := GetTime(O, 'releaseMs', ReleaseMs);
end;

procedure TShowItem.RemoveFixture(const FixtureId: string);
begin
  KeepFixtures(
    function(Other: string): Boolean
    begin
      Result := Other <> FixtureId;
    end);
end;

function TShowItem.KeepItems(const Exists: TPredicate<string>): Integer;
begin
  Result := 0;
end;

function TShowItem.KeepFixtures(const Exists: TPredicate<string>): Integer;
begin
  Result := 0;
end;

{ TScene }

class function TScene.Kind: TItemKind;
begin
  Result := ikScene;
end;

procedure TScene.Save(O: TJSONObject);
begin
  inherited;
  PutValues(O, Values);
end;

procedure TScene.Load(O: TJSONObject);
begin
  inherited;
  Values := GetValues(O);
end;

function TScene.KeepFixtures(const Exists: TPredicate<string>): Integer;
begin
  Result := FilterValues(Values, Exists);
end;

procedure TScene.SetValue(const FixtureId, Attribute: string; Value: Double;
  FadeMs, DelayMs: Integer);
var
  V: TSceneValue;
  I: Integer;
begin
  V.FixtureId := FixtureId;
  V.Attribute := Attribute;
  if IsAimKey(Attribute) then
    V.Value := ClampAim(Value)
  else
    V.Value := Clamp01(Value);
  V.FadeMs := FadeMs;
  V.DelayMs := DelayMs;
  for I := 0 to High(Values) do
    if (Values[I].FixtureId = FixtureId) and SameText(Values[I].Attribute, Attribute) then
    begin
      Values[I] := V;
      Exit;
    end;
  Values := Values + [V];
end;

{ TSequenceStep }

class function TSequenceStep.Create(AFadeMs, AHoldMs: Integer): TSequenceStep;
begin
  Result := Default(TSequenceStep);
  Result.FadeMs := AFadeMs;
  Result.HoldMs := AHoldMs;
  Result.Beats := 1;
end;

{ TSequence }

constructor TSequence.Create;
begin
  inherited;
  Speed := 1;
  ReleaseMs := 500;
end;

class function TSequence.Kind: TItemKind;
begin
  Result := ikSequence;
end;

procedure TSequence.Save(O: TJSONObject);
var
  A: TJSONArray;
  SO: TJSONObject;
  S: TSequenceStep;
begin
  inherited;
  O.PutStr('mode', ModeKeys[Mode]);
  O.PutInt('loops', Loops);
  O.PutNum('speed', Speed);
  O.PutBool('onBeat', OnBeat);
  A := TJSONArray.Create;
  O.AddPair('steps', A);
  for S in Steps do
  begin
    SO := TJSONObject.Create;
    A.AddElement(SO);
    SO.PutStr('name', S.Name);
    SO.PutInt('fadeMs', S.FadeMs);
    SO.PutInt('holdMs', S.HoldMs);
    SO.PutNum('beats', S.Beats);
    if S.SceneIds <> nil then
      PutList(SO, 'scenes', S.SceneIds);
    if S.Values <> nil then
      PutValues(SO, S.Values);
  end;
end;

procedure TSequence.Load(O: TJSONObject);
var
  A: TJSONArray;
  V: TJSONValue;
  S: TSequenceStep;
begin
  inherited;
  Mode := TSequenceMode(KeyIndex(ModeKeys, O.Str('mode')));
  Loops := EnsureRange(O.Int('loops'), 0, 100000);
  Speed := EnsureRange(O.Num('speed', 1), 0.05, 20);
  OnBeat := O.Bool('onBeat');
  Steps := nil;
  A := O.Arr('steps');
  if A <> nil then
    for V in A do
      if V is TJSONObject then
      begin
        S := TSequenceStep.Create(GetTime(TJSONObject(V), 'fadeMs', 0), GetTime(TJSONObject(V), 'holdMs', 1000));
        S.Name := TJSONObject(V).Str('name');
        S.Beats := EnsureRange(TJSONObject(V).Num('beats', 1), 0.125, 256);
        S.SceneIds := GetList(TJSONObject(V), 'scenes');
        S.Values := GetValues(TJSONObject(V));
        Steps := Steps + [S];
      end;
end;

function TSequence.KeepItems(const Exists: TPredicate<string>): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Steps) do
    Inc(Result, FilterList(Steps[I].SceneIds, Exists));
end;

function TSequence.KeepFixtures(const Exists: TPredicate<string>): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Steps) do
    Inc(Result, FilterValues(Steps[I].Values, Exists));
end;

{ TPathPoint }

class function TPathPoint.Create(AX, AY: Double): TPathPoint;
begin
  Result.X := AX;
  Result.Y := AY;
end;

function EffectShapeKey(Shape: TEffectShape): string;
begin
  Result := ShapeKeys[Shape];
end;

function EffectShapeFromKey(const Key: string; out Shape: TEffectShape): Boolean;
var
  S: TEffectShape;
begin
  Shape := Low(S);
  for S := Low(S) to High(S) do
    if SameText(ShapeKeys[S], Key) then
    begin
      Shape := S;
      Exit(True);
    end;
  Result := False;
end;

{ TEffect }

constructor TEffect.Create;
begin
  inherited;
  SizePan := 0.1;
  SizeTilt := 0.15;
  CenterPan := 0.5;
  CenterTilt := 0.5;
  High := 1;
  Color1 := $FF0000;
  Color2 := $0000FF;
  LightOn := True;
  Spread := 1;
  Pixels := True;
  Width := 0.15;
  CycleMs := 4000;
  CycleBeats := 4;
  Speed := 1;
end;

procedure TEffect.SetMood(AShape: TEffectShape);
var
  M: TMoodInfo;
begin
  M := Moods[AShape];
  Target := etMood;
  Shape := AShape;
  Color1 := M.Color1;
  Color2 := M.Color2;
  Low := M.Low;
  High := 1;
  Spread := Ord(M.Separate);
  Wings := False;
  Backwards := False;
  CycleMs := M.CycleMs;
  OnBeat := M.OnBeat;
  CycleBeats := 1;
  Speed := 1;
  FadeMs := M.FadeMs;
  ReleaseMs := 1000;
end;

class function TEffect.Kind: TItemKind;
begin
  Result := ikEffect;
end;

procedure TEffect.Save(O: TJSONObject);
var
  A, PA: TJSONArray;
  P: TPathPoint;
begin
  inherited;
  O.PutStr('target', TargetKeys[Target]);
  O.PutStr('shape', ShapeKeys[Shape]);
  PutList(O, 'fixtures', FixtureIds);
  if Points <> nil then
  begin
    A := TJSONArray.Create;
    O.AddPair('points', A);
    for P in Points do
    begin
      PA := TJSONArray.Create;
      A.AddElement(PA);
      PA.AddElement(TJSONNumber.Create(FloatToStr(RoundTo(P.X, -4), TFormatSettings.Invariant)));
      PA.AddElement(TJSONNumber.Create(FloatToStr(RoundTo(P.Y, -4), TFormatSettings.Invariant)));
    end;
  end;
  O.PutNum('sizePan', SizePan);
  O.PutNum('sizeTilt', SizeTilt);
  O.PutBool('fixedCenter', FixedCenter);
  O.PutNum('centerPan', CenterPan);
  O.PutNum('centerTilt', CenterTilt);
  O.PutNum('low', Low);
  O.PutNum('high', High);
  PutColor(O, 'color1', Color1);
  PutColor(O, 'color2', Color2);
  O.PutBool('lightOn', LightOn);
  O.PutNum('spread', Spread);
  O.PutBool('wings', Wings);
  O.PutBool('backwards', Backwards);
  O.PutBool('pixels', Pixels);
  O.PutStr('order', EffectOrderKeys[Order]);
  O.PutNum('width', Width);
  O.PutInt('cycleMs', CycleMs);
  O.PutBool('onBeat', OnBeat);
  O.PutNum('cycleBeats', CycleBeats);
  O.PutNum('speed', Speed);
end;

procedure TEffect.Load(O: TJSONObject);
var
  A: TJSONArray;
  V: TJSONValue;
begin
  inherited;
  Target := TEffectTarget(KeyIndex(TargetKeys, O.Str('target')));
  Shape := TEffectShape(KeyIndex(ShapeKeys, O.Str('shape')));
  if not(Shape in EffectShapesFor[Target]) then
    case Target of
      etPosition: Shape := esCircle;
      etDimmer: Shape := esWave;
      etColor: Shape := esRainbow;
      etMood: Shape := esFire;
    end;
  FixtureIds := GetList(O, 'fixtures');
  Points := nil;
  A := O.Arr('points');
  if A <> nil then
    for V in A do
      if (V is TJSONArray) and (TJSONArray(V).Count = 2) and (TJSONArray(V).Items[0] is TJSONNumber) and
        (TJSONArray(V).Items[1] is TJSONNumber) then
        Points := Points + [TPathPoint.Create(
          EnsureRange(TJSONNumber(TJSONArray(V).Items[0]).AsDouble, -1, 1),
          EnsureRange(TJSONNumber(TJSONArray(V).Items[1]).AsDouble, -1, 1))];
  SizePan := Clamp01(O.Num('sizePan', SizePan));
  SizeTilt := Clamp01(O.Num('sizeTilt', SizeTilt));
  FixedCenter := O.Bool('fixedCenter');
  CenterPan := ClampAim(O.Num('centerPan', 0.5));
  CenterTilt := ClampAim(O.Num('centerTilt', 0.5));
  Low := Clamp01(O.Num('low', 0));
  High := Clamp01(O.Num('high', 1));
  Color1 := GetColor(O, 'color1', Color1);
  Color2 := GetColor(O, 'color2', Color2);
  LightOn := O.Bool('lightOn', True);
  Spread := EnsureRange(O.Num('spread', 1), 0, 10);
  Wings := O.Bool('wings');
  Backwards := O.Bool('backwards');
  Pixels := O.Bool('pixels', True);
  Order := TEffectOrder(KeyIndex(EffectOrderKeys, O.Str('order')));
  Width := EnsureRange(O.Num('width', Width), 0.01, 1);
  CycleMs := Max(100, GetTime(O, 'cycleMs', CycleMs));
  OnBeat := O.Bool('onBeat');
  CycleBeats := EnsureRange(O.Num('cycleBeats', 4), 0.25, 256);
  Speed := EnsureRange(O.Num('speed', 1), 0.05, 20);
end;

function TEffect.KeepFixtures(const Exists: TPredicate<string>): Integer;
begin
  Result := FilterList(FixtureIds, Exists);
end;

{ TNodeSet }

constructor TNodeSet.Create;
begin
  inherited;
  FadeMs := 500;
end;

class function TNodeSet.Kind: TItemKind;
begin
  Result := ikNodes;
end;

procedure TNodeSet.Save(O: TJSONObject);
var
  A: TJSONArray;
  NO: TJSONObject;
  N: TLightNode;
begin
  inherited;
  PutList(O, 'fixtures', FixtureIds);
  A := TJSONArray.Create;
  O.AddPair('nodes', A);
  for N in Nodes do
  begin
    NO := TJSONObject.Create;
    A.AddElement(NO);
    NO.PutStr('name', N.Name);
    NO.PutNum('x', N.X);
    NO.PutNum('y', N.Y);
    NO.PutNum('radius', N.Radius);
    PutColor(NO, 'color', N.Color);
    NO.PutNum('white', N.White);
    NO.PutNum('amber', N.Amber);
    NO.PutNum('level', N.Level);
  end;
end;

procedure TNodeSet.Load(O: TJSONObject);
var
  A: TJSONArray;
  V: TJSONValue;
  NO: TJSONObject;
  N: TLightNode;
begin
  inherited;
  FixtureIds := GetList(O, 'fixtures');
  Nodes := nil;
  A := O.Arr('nodes');
  if A <> nil then
    for V in A do
      if V is TJSONObject then
      begin
        NO := TJSONObject(V);
        N.Name := NO.Str('name');
        N.X := EnsureRange(NO.Num('x'), -10000, 10000);
        N.Y := EnsureRange(NO.Num('y'), -10000, 10000);
        N.Radius := EnsureRange(NO.Num('radius', 3), 0.1, 1000);
        N.Color := GetColor(NO, 'color', $FFFFFF);
        N.White := Clamp01(NO.Num('white'));
        N.Amber := Clamp01(NO.Num('amber'));
        N.Level := Clamp01(NO.Num('level', 1));
        Nodes := Nodes + [N];
      end;
end;

function TNodeSet.KeepFixtures(const Exists: TPredicate<string>): Integer;
begin
  Result := FilterList(FixtureIds, Exists);
end;

{ TCue }

class function TCue.Create(const AName: string): TCue;
begin
  Result := Default(TCue);
  Result.Name := AName;
  Result.FadeMs := -1;
  Result.FollowMs := -1;
end;

{ TCueList }

class function TCueList.Kind: TItemKind;
begin
  Result := ikCueList;
end;

procedure TCueList.Save(O: TJSONObject);
var
  A: TJSONArray;
  CO: TJSONObject;
  C: TCue;
begin
  inherited;
  O.PutBool('wrap', Wrap);
  A := TJSONArray.Create;
  O.AddPair('cues', A);
  for C in Cues do
  begin
    CO := TJSONObject.Create;
    A.AddElement(CO);
    CO.PutStr('name', C.Name);
    if C.Comment <> '' then
      CO.PutStr('comment', C.Comment);
    PutList(CO, 'items', C.ItemIds);
    if C.FadeMs >= 0 then
      CO.PutInt('fadeMs', C.FadeMs);
    if C.FollowMs >= 0 then
      CO.PutInt('followMs', C.FollowMs);
  end;
end;

procedure TCueList.Load(O: TJSONObject);
var
  A: TJSONArray;
  V: TJSONValue;
  C: TCue;
begin
  inherited;
  Wrap := O.Bool('wrap');
  Cues := nil;
  A := O.Arr('cues');
  if A <> nil then
    for V in A do
      if V is TJSONObject then
      begin
        C := TCue.Create(TJSONObject(V).Str('name'));
        C.Comment := TJSONObject(V).Str('comment');
        C.ItemIds := GetList(TJSONObject(V), 'items');
        C.FadeMs := GetTime(TJSONObject(V), 'fadeMs', -1, -1);
        C.FollowMs := GetTime(TJSONObject(V), 'followMs', -1, -1);
        Cues := Cues + [C];
      end;
end;

function TCueList.KeepItems(const Exists: TPredicate<string>): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(Cues) do
    Inc(Result, FilterList(Cues[I].ItemIds, Exists));
end;

{ TClip }

class function TClip.Create(AStartMs, ALengthMs: Integer): TClip;
begin
  Result := Default(TClip);
  Result.Id := NewId;
  Result.StartMs := AStartMs;
  Result.LengthMs := Max(MinClipMs, ALengthMs);
  Result.Volume := 1;
end;

function TClip.EndMs: Integer;
begin
  Result := StartMs + LengthMs;
end;

procedure TClip.LimitFades;
begin
  FadeInMs := EnsureRange(FadeInMs, 0, LengthMs);
  FadeOutMs := EnsureRange(FadeOutMs, 0, LengthMs - FadeInMs);
end;

procedure TClip.CutStart(NewStartMs: Integer);
begin
  if FileName <> '' then
    OffsetMs := Max(0, OffsetMs + NewStartMs - StartMs);
  LengthMs := Max(MinClipMs, EndMs - NewStartMs);
  StartMs := NewStartMs;
  LimitFades;
end;

{ TTrack }

class function TTrack.Create(const AName: string; AAudio: Boolean): TTrack;
begin
  Result := Default(TTrack);
  Result.Name := AName;
  Result.Audio := AAudio;
  Result.Volume := 1;
  Result.Height := IfThen(AAudio, 76, 54);
end;

{ TTimeline }

constructor TTimeline.Create;
begin
  inherited;
  Volume := 1;
  BeatsPerBar := 4;
end;

{ TAudioScene }

constructor TAudioScene.Create;
begin
  inherited;
  FadeMs := 0;
  ReleaseMs := 1000;
  Volume := 1;
end;

class function TAudioScene.Kind: TItemKind;
begin
  Result := ikAudio;
end;

procedure TAudioScene.Save(O: TJSONObject);
begin
  inherited;
  O.PutStr('file', FileName);
  O.PutNum('volume', Volume);
  O.PutNum('pan', Pan);
end;

procedure TAudioScene.Load(O: TJSONObject);
begin
  inherited;
  FileName := O.Str('file');
  Volume := Clamp01(O.Num('volume', 1));
  Pan := EnsureRange(O.Num('pan'), -1, 1);
end;

{ TBeatSettings }

class function TBeatSettings.Default: TBeatSettings;
begin
  Result.Source := bsInternal;
  Result.LowHz := 40;
  Result.HighHz := 120;
  Result.Sensitivity := 0.5;
end;

procedure TBeatSettings.Limit;
begin
  LowHz := EnsureRange(LowHz, 20, 10000);
  HighHz := EnsureRange(HighHz, LowHz * 1.25, 16000);
  Sensitivity := Clamp01(Sensitivity);
end;

procedure TBeatSettings.Save(O: TJSONObject);
begin
  O.PutStr('source', BeatKeys[Source]);
  O.PutNum('lowHz', LowHz);
  O.PutNum('highHz', HighHz);
  O.PutNum('sensitivity', Sensitivity);
end;

procedure TBeatSettings.Load(O: TJSONObject);
begin
  Source := TBeatSource(KeyIndex(BeatKeys, O.Str('source')));
  LowHz := O.Num('lowHz', LowHz);
  HighHz := O.Num('highHz', HighHz);
  Sensitivity := O.Num('sensitivity', Sensitivity);
  Limit;
end;

{ TSchedule }

constructor TSchedule.Create;
begin
  inherited;
  FadeMs := 0;
  ReleaseMs := 0;
  Days := $1F;
  StartOn := True;
  StopOn := True;
  // Die nächste volle Stunde
  StartAt := RecodeTime(IncHour(Now, 1), HourOf(IncHour(Now, 1)), 0, 0, 0);
  StopAt := IncHour(StartAt, 1);
end;

class function TSchedule.Kind: TItemKind;
begin
  Result := ikSchedule;
end;

procedure TSchedule.Save(O: TJSONObject);

  procedure Put(const Name: string; Used: Boolean; At: TDateTime);
  begin
    O.PutBool(Name + 'On', Used);
    O.PutStr(Name, FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss', At, TFormatSettings.Invariant));
  end;

begin
  inherited;
  O.PutBool('enabled', Enabled);
  O.PutStr('item', ItemId);
  O.PutStr('mode', ScheduleKeys[Mode]);
  O.PutInt('days', Days);
  Put('start', StartOn, StartAt);
  Put('stop', StopOn, StopAt);
end;

procedure TSchedule.Load(O: TJSONObject);

  procedure Get(const Name: string; var Used: Boolean; var At: TDateTime);
  var
    T: string;
    V: TDateTime;
    N: array [0 .. 5] of Integer;
    I: Integer;
  begin
    Used := O.Bool(Name + 'On', Used);
    T := O.Str(Name);
    if Length(T) < 19 then
      Exit;
    for I := 0 to 5 do
      N[I] := StrToIntDef(Copy(T, IfThen(I = 0, 1, 3 + I * 3), IfThen(I = 0, 4, 2)), -1);
    if TryEncodeDateTime(Word(N[0]), Word(N[1]), Word(N[2]), Word(N[3]), Word(N[4]), Word(N[5]), 0, V) then
      At := V;
  end;

begin
  inherited;
  Enabled := O.Bool('enabled');
  ItemId := O.Str('item');
  Mode := TScheduleMode(KeyIndex(ScheduleKeys, O.Str('mode')));
  Days := O.Int('days', Days) and $7F;
  Get('start', StartOn, StartAt);
  Get('stop', StopOn, StopAt);
end;

function TSchedule.KeepItems(const Exists: TPredicate<string>): Integer;
begin
  Result := Ord((ItemId <> '') and not Exists(ItemId));
  if Result > 0 then
    ItemId := '';
end;

function TSchedule.Events(Now: TDateTime): TArray<TPair<TDateTime, Boolean>>;
var
  D: Integer;
  Next: Integer;

  procedure Add(At: TDateTime; Start: Boolean);
  begin
    Result := Result + [TPair<TDateTime, Boolean>.Create(RecodeMilliSecond(At, 0), Start)];
  end;

begin
  Result := nil;
  if Mode = smOnce then
  begin
    if StopOn then
      Add(StopAt, False);
    if StartOn then
      Add(StartAt, True);
    Exit;
  end;
  // Endet das Licht nach Mitternacht, gehört das Ende zum Vortag
  Next := Ord(StartOn and (CompareTime(StopAt, StartAt) <= 0));
  for D := Trunc(Now) - 9 to Trunc(Now) + 9 do
    if (Mode = smDaily) or (Days and (1 shl (DayOfTheWeek(D) - 1)) <> 0) then
    begin
      if StopOn then
        Add(D + Next + Frac(StopAt), False);
      if StartOn then
        Add(D + Frac(StartAt), True);
    end;
end;

function TSchedule.LastEvent(Now: TDateTime; out At: TDateTime; out Start: Boolean): Boolean;
var
  E: TPair<TDateTime, Boolean>;
begin
  Result := False;
  for E in Events(Now) do
    // Gleichzeitig Ende und Start: der Start zählt
    if (CompareDateTime(E.Key, Now) <= 0) and (not Result or (CompareDateTime(E.Key, At) > 0) or
      (E.Value and (CompareDateTime(E.Key, At) = 0))) then
    begin
      Result := True;
      At := E.Key;
      Start := E.Value;
    end;
end;

function TSchedule.NextEvent(Now: TDateTime; out At: TDateTime; out Start: Boolean): Boolean;
var
  E: TPair<TDateTime, Boolean>;
begin
  Result := False;
  for E in Events(Now) do
    if (CompareDateTime(E.Key, Now) > 0) and (not Result or (CompareDateTime(E.Key, At) < 0) or
      (E.Value and (CompareDateTime(E.Key, At) = 0))) then
    begin
      Result := True;
      At := E.Key;
      Start := E.Value;
    end;
end;

function TSchedule.Inside(Now: TDateTime): Boolean;
var
  At: TDateTime;
begin
  Result := StartOn and StopOn and LastEvent(Now, At, Result) and Result and
    ((Mode <> smOnce) or (CompareDateTime(StopAt, StartAt) > 0));
end;

function TSchedule.Signature: string;
begin
  Result := Format('%s|%d|%d|%d|%d|%.6f|%.6f', [ItemId, Ord(Mode), Days, Ord(StartOn), Ord(StopOn),
    Double(StartAt), Double(StopAt)]);
end;

class function TTimeline.Kind: TItemKind;
begin
  Result := ikTimeline;
end;

procedure TTimeline.Save(O: TJSONObject);
var
  A, CA: TJSONArray;
  TrackO, CO: TJSONObject;
  T: TTrack;
  C: TClip;
  M: TMarker;
begin
  inherited;
  O.PutNum('volume', Volume);
  O.PutBool('loop', Loop);
  O.PutInt('loopFromMs', LoopFromMs);
  O.PutInt('loopToMs', LoopToMs);
  O.PutNum('bpm', Bpm);
  O.PutInt('beatOffsetMs', BeatOffsetMs);
  O.PutInt('beatsPerBar', BeatsPerBar);
  O.PutBool('timecode', Timecode);
  O.PutInt('timecodeOffsetMs', TimecodeOffsetMs);
  A := TJSONArray.Create;
  O.AddPair('tracks', A);
  for T in Tracks do
  begin
    TrackO := TJSONObject.Create;
    A.AddElement(TrackO);
    TrackO.PutStr('name', T.Name);
    if T.Audio then
    begin
      TrackO.PutBool('audio', True);
      TrackO.PutNum('volume', T.Volume);
    end;
    if T.Muted then
      TrackO.PutBool('muted', True);
    TrackO.PutInt('height', T.Height);
    CA := TJSONArray.Create;
    TrackO.AddPair('clips', CA);
    for C in T.Clips do
    begin
      CO := TJSONObject.Create;
      CA.AddElement(CO);
      CO.PutStr('id', C.Id);
      if T.Audio then
      begin
        CO.PutStr('file', C.FileName);
        CO.PutInt('offsetMs', C.OffsetMs);
        CO.PutNum('volume', C.Volume);
      end
      else
        CO.PutStr('item', C.ItemId);
      CO.PutInt('startMs', C.StartMs);
      CO.PutInt('lengthMs', C.LengthMs);
      CO.PutInt('fadeInMs', C.FadeInMs);
      CO.PutInt('fadeOutMs', C.FadeOutMs);
    end;
  end;
  if Markers <> nil then
  begin
    A := TJSONArray.Create;
    O.AddPair('markers', A);
    for M in Markers do
    begin
      CO := TJSONObject.Create;
      A.AddElement(CO);
      CO.PutInt('timeMs', M.TimeMs);
      CO.PutStr('name', M.Name);
    end;
  end;
end;

procedure SortClips(var Clips: TArray<TClip>);
var
  I, K: Integer;
  C: TClip;
begin
  // Fast immer schon sortiert, dafür ist Einfügen am schnellsten
  for I := 1 to High(Clips) do
  begin
    C := Clips[I];
    K := I;
    while (K > 0) and (Clips[K - 1].StartMs > C.StartMs) do
    begin
      Clips[K] := Clips[K - 1];
      Dec(K);
    end;
    if K <> I then
      Clips[K] := C;
  end;
end;

procedure TTimeline.Load(O: TJSONObject);
var
  A, CA: TJSONArray;
  V, CV: TJSONValue;
  TrackO, CO: TJSONObject;
  T: TTrack;
  C: TClip;
  Known: TDictionary<string, Boolean>;
begin
  inherited;
  Volume := Clamp01(O.Num('volume', 1));
  Loop := O.Bool('loop');
  LoopFromMs := GetTime(O, 'loopFromMs', 0);
  LoopToMs := GetTime(O, 'loopToMs', 0);
  Bpm := O.Num('bpm');
  if Bpm <> 0 then
    Bpm := EnsureRange(Bpm, 20, 400);
  BeatOffsetMs := GetTime(O, 'beatOffsetMs', 0);
  BeatsPerBar := EnsureRange(O.Int('beatsPerBar', 4), 1, 16);
  Timecode := O.Bool('timecode');
  TimecodeOffsetMs := GetTime(O, 'timecodeOffsetMs', 0);
  Tracks := nil;
  Markers := nil;
  Known := TDictionary<string, Boolean>.Create;
  try
    A := O.Arr('tracks');
    if A <> nil then
      for V in A do
        if V is TJSONObject then
        begin
          TrackO := TJSONObject(V);
          T := TTrack.Create(TrackO.Str('name'), TrackO.Bool('audio'));
          T.Muted := TrackO.Bool('muted');
          T.Volume := Clamp01(TrackO.Num('volume', 1));
          T.Height := EnsureRange(TrackO.Int('height', T.Height), MinTrackHeight, MaxTrackHeight);
          CA := TrackO.Arr('clips');
          if CA <> nil then
            for CV in CA do
              if CV is TJSONObject then
              begin
                CO := TJSONObject(CV);
                C := TClip.Create(GetTime(CO, 'startMs', 0), GetTime(CO, 'lengthMs', 1000));
                if (CO.Str('id') <> '') and not Known.ContainsKey(CO.Str('id')) then
                  C.Id := CO.Str('id');
                if T.Audio then
                  C.FileName := CO.Str('file')
                else
                  C.ItemId := CO.Str('item');
                if (C.FileName = '') and (C.ItemId = '') then
                  Continue;
                C.OffsetMs := GetTime(CO, 'offsetMs', 0);
                C.Volume := Clamp01(CO.Num('volume', 1));
                C.FadeInMs := GetTime(CO, 'fadeInMs', 0);
                C.FadeOutMs := GetTime(CO, 'fadeOutMs', 0);
                C.LimitFades;
                Known.Add(C.Id, True);
                T.Clips := T.Clips + [C];
              end;
          SortClips(T.Clips);
          Tracks := Tracks + [T];
        end;
  finally
    Known.Free;
  end;
  A := O.Arr('markers');
  if A <> nil then
    for V in A do
      if V is TJSONObject then
        SetMarker(GetTime(TJSONObject(V), 'timeMs', 0), TJSONObject(V).Str('name'));
end;

function TTimeline.KeepItems(const Exists: TPredicate<string>): Integer;
var
  T, I, N: Integer;
begin
  Result := 0;
  for T := 0 to High(Tracks) do
  begin
    N := 0;
    for I := 0 to High(Tracks[T].Clips) do
      if (Tracks[T].Clips[I].ItemId = '') or Exists(Tracks[T].Clips[I].ItemId) then
      begin
        Tracks[T].Clips[N] := Tracks[T].Clips[I];
        Inc(N);
      end;
    Inc(Result, Length(Tracks[T].Clips) - N);
    SetLength(Tracks[T].Clips, N);
  end;
end;

procedure TTimeline.CopyContent(Source: TTimeline);
var
  I: Integer;
begin
  Tracks := Copy(Source.Tracks);
  for I := 0 to High(Tracks) do
    Tracks[I].Clips := Copy(Tracks[I].Clips);
  Markers := Copy(Source.Markers);
end;

function TTimeline.LengthMs: Integer;
var
  T: TTrack;
  C: TClip;
begin
  Result := 0;
  for T in Tracks do
    for C in T.Clips do
      Result := Max(Result, C.EndMs);
end;

function TTimeline.HasAudio: Boolean;
var
  T: TTrack;
begin
  for T in Tracks do
    if T.Audio and (T.Clips <> nil) then
      Exit(True);
  Result := False;
end;

function TTimeline.FindClip(const ClipId: string; out Track, Index: Integer): Boolean;
var
  T, I: Integer;
begin
  for T := 0 to High(Tracks) do
    for I := 0 to High(Tracks[T].Clips) do
      if Tracks[T].Clips[I].Id = ClipId then
      begin
        Track := T;
        Index := I;
        Exit(True);
      end;
  Track := -1;
  Index := -1;
  Result := False;
end;

function TTimeline.GetClip(const ClipId: string; out Clip: TClip): Boolean;
var
  T, I: Integer;
begin
  Result := FindClip(ClipId, T, I);
  if Result then
    Clip := Tracks[T].Clips[I]
  else
    Clip := Default(TClip);
end;

procedure TTimeline.SetClip(const Clip: TClip);
var
  T, I: Integer;
begin
  if not FindClip(Clip.Id, T, I) then
    Exit;
  Tracks[T].Clips[I] := Clip;
  Tracks[T].Clips[I].LimitFades;
  SortClips(Tracks[T].Clips);
end;

procedure TTimeline.AddClip(Track: Integer; const Clip: TClip; Cut: Boolean);
begin
  if not InRange(Track, 0, High(Tracks)) then
    Exit;
  Tracks[Track].Clips := Tracks[Track].Clips + [Clip];
  Settle([Clip.Id], Cut);
end;

procedure TTimeline.DeleteClips(const Ids: TArray<string>);
var
  Id: string;
  T, I: Integer;
begin
  for Id in Ids do
    if FindClip(Id, T, I) then
      Delete(Tracks[T].Clips, I, 1);
end;

procedure TTimeline.MoveClips(const Ids: TArray<string>; DeltaMs, DeltaTracks: Integer);
var
  Id: string;
  T, I, Target: Integer;
  Moved: TArray<TClip>;
  Targets: TArray<Integer>;

  /// Nächste Spur derselben Art in dieser Richtung oder -1
  function Shift(From, Steps: Integer): Integer;
  begin
    Result := From;
    while Steps <> 0 do
    begin
      Inc(Result, Sign(Steps));
      if not InRange(Result, 0, High(Tracks)) then
        Exit(-1);
      if Tracks[Result].Audio = Tracks[From].Audio then
        Dec(Steps, Sign(Steps));
    end;
  end;

  function Fits(Steps: Integer): Boolean;
  var
    Id: string;
  begin
    for Id in Ids do
      if FindClip(Id, T, I) and (Shift(T, Steps) < 0) then
        Exit(False);
    Result := True;
  end;

begin
  while (DeltaTracks <> 0) and not Fits(DeltaTracks) do
    Dec(DeltaTracks, Sign(DeltaTracks));
  for Id in Ids do
    if FindClip(Id, T, I) then
    begin
      DeltaMs := EnsureRange(DeltaMs, -Tracks[T].Clips[I].StartMs, MaxTimelineMs - Tracks[T].Clips[I].EndMs);
      Moved := Moved + [Tracks[T].Clips[I]];
      Targets := Targets + [Shift(T, DeltaTracks)];
    end;
  DeleteClips(Ids);
  for I := 0 to High(Moved) do
  begin
    Target := Targets[I];
    Inc(Moved[I].StartMs, DeltaMs);
    Tracks[Target].Clips := Tracks[Target].Clips + [Moved[I]];
  end;
  Settle(Ids);
end;

procedure TTimeline.Settle(const Ids: TArray<string>; Cut: Boolean);
var
  T, I, K, N, Overlap: Integer;
  Moved, Rest, Kept: TArray<TClip>;
  C, Part: TClip;
begin
  for T := 0 to High(Tracks) do
  begin
    Moved := nil;
    Rest := nil;
    for C in Tracks[T].Clips do
      if HasId(Ids, C.Id) then
        Moved := Moved + [C]
      else
        Rest := Rest + [C];
    if Moved = nil then
      Continue;
    for I := 0 to High(Moved) do
    begin
      Kept := nil;
      for K := 0 to High(Rest) do
      begin
        C := Rest[K];
        if (C.EndMs <= Moved[I].StartMs) or (C.StartMs >= Moved[I].EndMs) then
          Kept := Kept + [C]
        else if (C.StartMs >= Moved[I].StartMs) and (C.EndMs <= Moved[I].EndMs) then
          Continue // ganz verdeckt
        else if (C.StartMs < Moved[I].StartMs) and (C.EndMs > Moved[I].EndMs) then
        begin
          // Der neue Block liegt mitten in einem längeren
          Part := C;
          Part.Id := NewId;
          Part.CutStart(Moved[I].EndMs);
          C.LengthMs := Max(MinClipMs, Moved[I].StartMs - C.StartMs);
          C.LimitFades;
          Kept := Kept + [C, Part];
        end
        else if C.StartMs < Moved[I].StartMs then
        begin
          Overlap := C.EndMs - Moved[I].StartMs;
          if Cut then
          begin
            C.LengthMs := Max(MinClipMs, Moved[I].StartMs - C.StartMs);
            C.LimitFades;
          end
          else
          begin
            Moved[I].FadeInMs := Overlap;
            Moved[I].LimitFades;
            if Tracks[T].Audio then
            begin
              C.FadeOutMs := Overlap;
              C.LimitFades;
            end;
          end;
          Kept := Kept + [C];
        end
        else
        begin
          Overlap := Moved[I].EndMs - C.StartMs;
          if Cut then
            C.CutStart(Moved[I].EndMs)
          else
          begin
            C.FadeInMs := Overlap;
            C.LimitFades;
            if Tracks[T].Audio then
            begin
              Moved[I].FadeOutMs := Overlap;
              Moved[I].LimitFades;
            end;
          end;
          Kept := Kept + [C];
        end;
      end;
      Rest := Kept;
    end;
    N := Length(Rest);
    SetLength(Rest, N + Length(Moved));
    for I := 0 to High(Moved) do
      Rest[N + I] := Moved[I];
    SortClips(Rest);
    Tracks[T].Clips := Rest;
  end;
end;

function TTimeline.SplitClips(const Ids: TArray<string>; AtMs: Integer): TArray<string>;
var
  Id: string;
  T, I: Integer;
  Right: TClip;
begin
  Result := nil;
  for Id in Ids do
    if FindClip(Id, T, I) and (AtMs >= Tracks[T].Clips[I].StartMs + MinClipMs) and
      (AtMs <= Tracks[T].Clips[I].EndMs - MinClipMs) then
    begin
      Right := Tracks[T].Clips[I];
      Right.Id := NewId;
      Right.CutStart(AtMs);
      Right.FadeInMs := 0; // an der Schnittstelle soll nichts zu sehen sein
      Tracks[T].Clips[I].LengthMs := AtMs - Tracks[T].Clips[I].StartMs;
      Tracks[T].Clips[I].FadeOutMs := 0;
      Tracks[T].Clips[I].LimitFades;
      Tracks[T].Clips := Tracks[T].Clips + [Right];
      SortClips(Tracks[T].Clips);
      Result := Result + [Right.Id];
    end;
end;

function TTimeline.DuplicateClips(const Ids: TArray<string>; DeltaMs: Integer): TArray<string>;
var
  Id: string;
  T, I: Integer;
  C: TClip;
begin
  Result := nil;
  for Id in Ids do
    if FindClip(Id, T, I) then
    begin
      C := Tracks[T].Clips[I];
      C.Id := NewId;
      C.StartMs := EnsureRange(C.StartMs + DeltaMs, 0, MaxTimelineMs - C.LengthMs);
      Tracks[T].Clips := Tracks[T].Clips + [C];
      Result := Result + [C.Id];
    end;
  Settle(Result);
end;

procedure TTimeline.SetMarker(TimeMs: Integer; const AName: string);
var
  M: TMarker;
  I: Integer;
begin
  DeleteMarker(TimeMs);
  M.TimeMs := TimeMs;
  M.Name := AName;
  I := 0;
  while (I < Length(Markers)) and (Markers[I].TimeMs < TimeMs) do
    Inc(I);
  Insert(M, Markers, I);
end;

procedure TTimeline.DeleteMarker(TimeMs: Integer);
var
  I: Integer;
begin
  for I := High(Markers) downto 0 do
    if Markers[I].TimeMs = TimeMs then
      Delete(Markers, I, 1);
end;

{ TPanelPage }

constructor TPanelPage.Create;
begin
  inherited;
  Columns := 5;
  Rows := 5;
end;

{ TRemoteBinding }

procedure TRemoteBinding.Save(O: TJSONObject);
begin
  O.PutStr('source', Source);
  if Attribute <> '' then
  begin
    O.PutStr('attribute', Attribute);
    if GroupId <> '' then
      O.PutStr('group', GroupId);
  end
  else
  begin
    O.PutStr('action', ActionKeys[Action]);
    if Action in ItemActions then
      O.PutStr('item', ItemId);
  end;
  if Relative then
    O.PutBool('relative', True);
end;

function TRemoteBinding.Load(O: TJSONObject): Boolean;
var
  I: Integer;
begin
  Self := Default(TRemoteBinding);
  Source := O.Str('source');
  Attribute := O.Str('attribute');
  GroupId := O.Str('group');
  ItemId := O.Str('item');
  Relative := O.Bool('relative');
  I := KeyIndex(ActionKeys, O.Str('action'), -1);
  if I >= 0 then
    Action := TPanelAction(I);
  Result := (Source <> '') and ((I >= 0) or (Attribute <> ''));
end;

procedure TPanelPage.Save(O: TJSONObject);
var
  A: TJSONArray;
  BO: TJSONObject;
  B: TPanelButton;
begin
  O.PutStr('id', Id);
  O.PutStr('name', Name);
  O.PutInt('columns', Columns);
  O.PutInt('rows', Rows);
  A := TJSONArray.Create;
  O.AddPair('buttons', A);
  for B in Buttons do
  begin
    BO := TJSONObject.Create;
    A.AddElement(BO);
    BO.PutInt('column', B.Column + 1);
    BO.PutInt('row', B.Row + 1);
    BO.PutStr('action', ActionKeys[B.Action]);
    if B.ItemId <> '' then
      BO.PutStr('item', B.ItemId);
    if B.Title <> '' then
      BO.PutStr('title', B.Title);
    if B.Color >= 0 then
      PutColor(BO, 'color', B.Color);
  end;
end;

procedure TPanelPage.Load(O: TJSONObject);
var
  A: TJSONArray;
  V: TJSONValue;
  BO: TJSONObject;
  B: TPanelButton;
  I: Integer;
begin
  Id := O.Str('id');
  Name := O.Str('name');
  Columns := EnsureRange(O.Int('columns', 5), 1, MaxPanelColumns);
  Rows := EnsureRange(O.Int('rows', 5), 1, MaxPanelRows);
  Buttons := nil;
  A := O.Arr('buttons');
  if A <> nil then
    for V in A do
      if V is TJSONObject then
      begin
        BO := TJSONObject(V);
        B.Column := BO.Int('column') - 1;
        B.Row := BO.Int('row') - 1;
        I := KeyIndex(ActionKeys, BO.Str('action'), -1);
        if (I < 0) or not InRange(B.Column, 0, MaxPanelColumns - 1) or not InRange(B.Row, 0, MaxPanelRows - 1) then
          Continue;
        B.Action := TPanelAction(I);
        B.ItemId := BO.Str('item');
        B.Title := BO.Str('title');
        B.Color := GetColor(BO, 'color', -1);
        SetButton(B);
      end;
end;

function TPanelPage.KeepItems(const Exists: TPredicate<string>): Integer;
var
  I, N: Integer;
begin
  N := 0;
  for I := 0 to High(Buttons) do
    if not(Buttons[I].Action in ItemActions) or Exists(Buttons[I].ItemId) then
    begin
      Buttons[N] := Buttons[I];
      Inc(N);
    end;
  Result := Length(Buttons) - N;
  SetLength(Buttons, N);
end;

function TPanelPage.ButtonAt(Column, Row: Integer): Integer;
begin
  for Result := 0 to High(Buttons) do
    if (Buttons[Result].Column = Column) and (Buttons[Result].Row = Row) then
      Exit;
  Result := -1;
end;

procedure TPanelPage.SetButton(const B: TPanelButton);
begin
  DeleteButton(B.Column, B.Row);
  Buttons := Buttons + [B];
end;

procedure TPanelPage.DeleteButton(Column, Row: Integer);
var
  I: Integer;
begin
  I := ButtonAt(Column, Row);
  if I >= 0 then
    Delete(Buttons, I, 1);
end;

end.
