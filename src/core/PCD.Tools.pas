unit PCD.Tools;

{ Die Befehle für externe Programme und KI-Modelle: Name, Beschreibung und erlaubte
  Angaben. Ausgeführt werden sie von App.Api. Die Texte hier liest die KI; sie
  entscheiden mit, wie gut deren Ergebnisse werden. }

interface

uses
  System.JSON;

type
  /// Was ein externes Programm darf; jede Stufe schließt die vorige ein
  TApiLevel = (alRead, alControl, alProgram);

  TToolInfo = record
    Name, Title, Description: string;
    Level: TApiLevel;
    Destructive: Boolean;
    Schema: string; // Eigenschaften als JSON, ohne die äußere Klammer
    Required: string;
    function InputSchema: TJSONObject;
  end;

function Tools: TArray<TToolInfo>;
function FindTool(const Name: string; out T: TToolInfo): Boolean;
/// Anleitung, die eine KI beim Verbinden bekommt
function ToolInstructions: string;

implementation

uses
  System.SysUtils, PCD.Json;

const
  Targets = '"targets":{"type":"array","minItems":1,"items":{"type":"string"},"description":"Geräte: Ids oder Namen von ' +
    'Geräten oder Gruppen aus get_stage, außerdem all, heads (alle Bewegtscheinwerfer), heads_hanging, heads_standing, ' +
    'pixels (alle Geräte mit mehreren Pixeln), front, top, back, side, effect (nach Aufgabe des Scheinwerfers)"}';
  Order = '"order":{"type":"string","enum":["leftToRight","backToFront","bottomToTop","list"],"description":"%s"}';
  Color = '{"type":"string","description":"Farbe als #RRGGBB"}';
  Percent = '"type":"number","minimum":0,"maximum":100';
  Point = '{"type":"object","properties":{"x":{"type":"number"},"y":{"type":"number"}},"required":["x","y"],' +
    '"additionalProperties":false,"description":"%s"}';
  Lights = '{"type":"array","minItems":1,"items":{"type":"object","properties":{' + Targets + ',' +
    '"brightness":{' + Percent + ',"description":"Helligkeit in Prozent. Fehlt sie, gilt mit color 100"},' +
    '"color":' + Color + ',' +
    '"white":{' + Percent + ',"description":"eigene weiße LED in Prozent, nur wenn vorhanden"},' +
    '"pixels":{"type":"array","minItems":1,"items":{"type":"integer","minimum":1},"description":"nur diese Pixel der Geräte, ' +
    'gezählt ab 1. Wo der erste und der letzte liegen, steht in get_stage. Ohne Angabe gilt alles für das ganze Gerät"},' +
    '"colors":{"type":"array","minItems":2,"maxItems":16,"items":' + Color + ',"description":"statt color: Farbverlauf über alle ' +
    'Pixel und Geräte in targets zusammen"},' + 'ORDER' + ',' +
    '"aim":{"type":"object","properties":{"x":{"type":"number"},"y":{"type":"number"},"z":{"type":"number","description":' +
    '"Höhe über dem Boden. Fehlt sie, gilt bei hängenden Geräten der Boden, bei stehenden die Decke"}},"required":["x","y"],' +
    '"additionalProperties":false,"description":"Bewegtscheinwerfer so richten, dass der Strahl durch diesen Punkt im Raum geht, ' +
    'in Metern von der Bühnenmitte. Auch Wände und Decke sind möglich, siehe surfaces in get_stage. Nur bei Geräten mit ' +
    'aim=true. Die Antwort nennt unter aimed, wo jeder Strahl auftrifft"},' +
    '"functions":{"type":"object","description":"weitere Funktionen des Gerätetyps aus get_stage: Zahl in Prozent oder Name ' +
    'einer Auswahl, zum Beispiel {\"zoom\":20,\"gobo1:select\":\"Sterne\"}"}},' +
    '"required":["targets"],"additionalProperties":false},"description":"Was welche Geräte tun. Spätere Einträge haben ' +
    'Vorrang vor früheren"}';
  Id = '"id":{"type":"string","description":"nur zum Ändern: Id eines Elements, das eine KI angelegt hat. Sein Inhalt wird ersetzt"}';
  Name = '"name":{"type":"string","description":"kurzer, verständlicher Name in der Sprache des Nutzers"}';
  Start = '"start":{"type":"boolean","default":true,"description":"gleich auf der Bühne zeigen"}';

function TToolInfo.InputSchema: TJSONObject;
var
  Text: string;
begin
  Text := '{"type":"object","properties":{' + Schema.Replace('ORDER', Order.Replace('%s', 'nur mit colors: Richtung des ' +
    'Verlaufs, Vorgabe leftToRight')) + '},"additionalProperties":false';
  if Required <> '' then
    Text := Text + ',"required":[' + Required + ']';
  Result := ParseJson(TEncoding.UTF8.GetBytes(Text + '}')) as TJSONObject;
end;

function Tool(Level: TApiLevel; const Name, Title, Description, Schema: string; const Required: string = '';
  Destructive: Boolean = False): TToolInfo;
begin
  Result.Name := Name;
  Result.Title := Title;
  Result.Description := Description;
  Result.Level := Level;
  Result.Schema := Schema;
  Result.Required := Required;
  Result.Destructive := Destructive;
end;

function Tools: TArray<TToolInfo>;
begin
  Result := [
    Tool(alRead, 'get_stage', 'Bühne und Scheinwerfer lesen',
      'Liefert Bühnengröße, alle Scheinwerfer mit Lage, Höhe, Aufgabe und Möglichkeiten, die Gruppen und was erlaubt ist. ' +
      'Immer zuerst aufrufen.', ''),
    Tool(alRead, 'get_look', 'Aktuelles Licht lesen',
      'Liefert, was die Scheinwerfer gerade tun (Helligkeit, Farbe, Richtung) und welche Szenen und Abläufe laufen. ' +
      'Damit nach einer Änderung und ihrer Überblendung das Ergebnis prüfen.', ''),
    Tool(alRead, 'list_items', 'Szenen und Abläufe auflisten',
      'Liefert alle Szenen, Sequenzen, Effekte, Cuelisten und übrigen Elemente des Projekts mit Id, Art und Zustand.', ''),
    Tool(alRead, 'get_item', 'Szene oder Ablauf lesen',
      'Liefert den ganzen Inhalt eines Elements, um es zu verstehen oder als Vorlage zu benutzen.',
      '"id":{"type":"string"}', '"id"'),
    Tool(alControl, 'set_light', 'Licht ausprobieren',
      'Stellt Scheinwerfer sofort ein, ohne etwas zu speichern. Hat Vorrang vor Szenen und Abläufen, bis clear_light ' +
      'aufgerufen wird. Zum Ausprobieren; zum Behalten create_scene benutzen.',
      '"lights":' + Lights + ',"fade_ms":{"type":"integer","minimum":0,"maximum":600000,"default":500}', '"lights"'),
    Tool(alControl, 'clear_light', 'Ausprobiertes zurücknehmen',
      'Lässt alles los, was mit set_light oder von Hand eingestellt wurde. Laufende Szenen sind dann wieder zu sehen.', ''),
    Tool(alControl, 'run', 'Szenen und Abläufe bedienen',
      'Bedient die Show. start, solo (alles andere beenden), stop, level (Stärke in value, Prozent) brauchen id. go, back und ' +
      'jump (Nummer in value, ab 1) schalten eine Cueliste. stop_all beendet alles. master stellt die Gesamthelligkeit ' +
      '(value in Prozent), tempo den Takt (value in Schlägen je Minute).',
      '"action":{"type":"string","enum":["start","solo","stop","level","go","back","jump","stop_all","blackout_on",' +
      '"blackout_off","master","tempo"]},"id":{"type":"string"},"value":{"type":"number"},' +
      '"fade_ms":{"type":"integer","minimum":0,"maximum":600000}', '"action"'),
    Tool(alProgram, 'create_scene', 'Szene anlegen',
      'Speichert ein stehendes Lichtbild als Szene. Geräte, die nicht genannt sind, bleiben von der Szene unberührt; wer ' +
      'dunkel sein soll, braucht brightness 0.',
      Name + ',"lights":' + Lights + ',"fade_ms":{"type":"integer","minimum":0,"maximum":600000,"default":1000},' + Start + ',' + Id,
      '"name","lights"'),
    Tool(alProgram, 'create_effect', 'Effekt anlegen',
      'Legt eine fortlaufende Bewegung, Helligkeits- oder Farbwelle oder eine fertige Stimmung an. ' +
      'Bewegung von Bewegtscheinwerfern: circle, eight, horizontal, vertical, square, custom (eigene Figur in points). Sie läuft ' +
      'um die Position der laufenden Szene oder um center und schaltet kein Licht ein: dazu gehört eine Szene. ' +
      'Helligkeit: wave, fadeOut, fadeIn, pulse, sparkle. Farbe: rainbow, twoColors, chase (Lauflicht: color1 läuft über ' +
      'color2, ohne color2 über Dunkel). Helligkeits- und Farbeffekte laufen von selbst Pixel für Pixel über alle Geräte in ' +
      'targets hinweg; per_pixel=false behandelt jedes Gerät als Ganzes. Ein Lauflicht über mehrere Pixelbars ist also ein ' +
      'einziger Effekt chase mit allen Pixelbars in targets. ' +
      'Fertige Stimmungen mit Licht und Farbe: fire, candle, storm, water, sunrise, sunset, television, brokenLamp, police, ' +
      'breathe, stars, disco. Bei Stimmungen möglichst nur name, effect und targets angeben, die Vorgaben passen.',
      Name + ',"effect":{"type":"string","enum":["circle","eight","horizontal","vertical","square","custom","wave","fadeOut",' +
      '"fadeIn","pulse","sparkle","rainbow","twoColors","chase","fire","candle","storm","water","sunrise","sunset","television",' +
      '"brokenLamp","police","breathe","stars","disco"]},' + Targets + ',' +
      '"size":{' + Percent + ',"description":"Größe der Bewegung in Prozent des Bewegungsbereichs, üblich sind 5 bis 25"},' +
      '"center":' + Point.Replace('%s', 'fester Mittelpunkt der Bewegung in Metern von der Bühnenmitte, bei hängenden Geräten auf dem Boden, ' +
      'bei stehenden auf der Decke') + ',' +
      '"points":{"type":"array","minItems":2,"maxItems":64,"items":{"type":"array","minItems":2,"maxItems":2,"items":' +
      '{"type":"number","minimum":-1,"maximum":1}},"description":"nur custom: Figur aus Punkten [x,y], je -1 bis 1"},' +
      '"low":{' + Percent + ',"description":"kleinste Helligkeit"},"high":{' + Percent + ',"description":"größte Helligkeit"},' +
      '"color1":' + Color + ',"color2":' + Color + ',' +
      '"cycle_ms":{"type":"integer","minimum":100,"maximum":600000,"description":"Dauer eines Umlaufs. Ruhig: 6000 bis 20000, ' +
      'lebhaft: 1500 bis 4000"},' +
      '"beats":{"type":"number","minimum":0.25,"maximum":64,"description":"statt cycle_ms: Dauer in Taktschlägen, folgt der Musik"},' +
      '"spread":{' + Percent + ',"description":"Versatz über alle Geräte und Pixel. 0 = alle gleich, 100 = wie eine Welle"},' +
      '"per_pixel":{"type":"boolean","default":true,"description":"true: jeder Pixel für sich, feiner. false: jedes Gerät als ' +
      'Ganzes, gröber und kräftiger"},' + Order.Replace('%s', 'Laufrichtung, backwards kehrt sie um. Vorgabe leftToRight') + ',' +
      '"width":{"type":"number","minimum":1,"maximum":100,"description":"nur chase: Länge des Lichts samt Schweif in Prozent der ' +
      'ganzen Strecke, Vorgabe 15"},' +
      '"mirror":{"type":"boolean","description":"von beiden Seiten gespiegelt"},"backwards":{"type":"boolean"},' + Start + ',' + Id,
      '"name","effect","targets"'),
    Tool(alProgram, 'create_sequence', 'Sequenz anlegen',
      'Legt eine Folge von Lichtbildern an, die von selbst weiterschaltet. Jeder Schritt nennt Szenen (scenes) oder eigene ' +
      'Werte (lights) oder beides.',
      Name + ',"steps":{"type":"array","minItems":1,"maxItems":200,"items":{"type":"object","properties":{"name":{"type":"string"},' +
      '"scenes":{"type":"array","items":{"type":"string"},"description":"Ids von Szenen"},"lights":' + Lights + ',' +
      '"fade_ms":{"type":"integer","minimum":0,"maximum":600000},"hold_ms":{"type":"integer","minimum":0,"maximum":3600000},' +
      '"beats":{"type":"number","minimum":0.25,"maximum":64}},"additionalProperties":false}},' +
      '"on_beat":{"type":"boolean","description":"Schritte folgen dem Takt, ihre Dauer steht dann in beats"},' +
      '"mode":{"type":"string","enum":["forward","backward","pingpong","random"]},' +
      '"loops":{"type":"integer","minimum":0,"description":"Anzahl der Durchläufe, 0 = endlos"},' + Start + ',' + Id, '"name","steps"'),
    Tool(alProgram, 'create_cuelist', 'Cueliste anlegen',
      'Legt den Ablauf eines Stücks oder Konzerts an. Jeder Cue nennt alles, was dann laufen soll, zum Beispiel eine Szene und ' +
      'dazu einen Bewegungseffekt. Was im nächsten Cue nicht mehr steht, blendet aus.',
      Name + ',"cues":{"type":"array","minItems":1,"maxItems":500,"items":{"type":"object","properties":{"name":{"type":"string"},' +
      '"comment":{"type":"string","description":"zum Beispiel das Stichwort im Text"},"items":{"type":"array","items":' +
      '{"type":"string"},"description":"Ids"},"fade_ms":{"type":"integer","minimum":0,"maximum":600000},' +
      '"follow_ms":{"type":"integer","minimum":0,"maximum":3600000,"description":"nach dieser Zeit von selbst weiter; ohne ' +
      'Angabe wartet der Cue auf GO"}},"required":["name","items"],"additionalProperties":false}},' +
      '"wrap":{"type":"boolean","description":"nach dem letzten Cue von vorn"},' + Id, '"name","cues"'),
    Tool(alProgram, 'delete_item', 'Element löschen',
      'Löscht ein Element, das eine KI angelegt hat. Elemente des Nutzers sind geschützt.', '"id":{"type":"string"}', '"id"', True),
    Tool(alProgram, 'undo', 'Letzte Änderung zurücknehmen',
      'Macht die letzte Änderung am Projekt rückgängig, sofern sie von einer KI stammt.', '', '', True)];
end;

function FindTool(const Name: string; out T: TToolInfo): Boolean;
var
  Tool: TToolInfo;
begin
  T := Default(TToolInfo);
  for Tool in Tools do
    if Tool.Name = Name then
    begin
      T := Tool;
      Exit(True);
    end;
  Result := False;
end;

function ToolInstructions: string;
begin
  Result :=
    'PC_DIMMER steuert echte Scheinwerfer auf einer Bühne. Änderungen sind sofort zu sehen.'#10 +
    'Vorgehen: 1. get_stage lesen. 2. Szenen und Effekte anlegen. 3. Mit get_look prüfen, ob das Gewünschte leuchtet.'#10 +
    'Lage: x in Metern von der Bühnenmitte, negativ = links, positiv = rechts, vom Publikum aus gesehen. ' +
    'y negativ = hinten, positiv = vorne beim Publikum. z und height sind die Höhe über dem Bühnenboden.'#10 +
    'Pixel: Geräte mit pixels (Pixelbars, Matrizen) lassen sich als Ganzes oder Pixel für Pixel benutzen. Für ruhige ' +
    'Flächen das ganze Gerät, für Lauflichter, Verläufe und feine Effekte die einzelnen Pixel. Bewegtes immer mit ' +
    'create_effect anlegen, nicht als Sequenz aus vielen Schritten.'#10 +
    'Bewegtscheinwerfer: Hängende (mounted) strahlen von oben auf den Bühnenboden, stehende von unten zur Decke. Mit aim ' +
    'lassen sich auch Wände, Decke und Publikum treffen. "Von unten nach oben" kann heißen: stehende Geräte strahlen hinauf ' +
    '(heads_standing), oder der Lichtfleck wandert eine Wand hinauf: dann create_sequence mit zwei Schritten, erst aim mit ' +
    'kleinem z, dann mit großem z an der Wand, und langem fade_ms. Nach dem Richten unter aimed prüfen, was getroffen wird. ' +
    'Nicht ins Publikum blenden, außer es ist gewünscht.'#10 +
    'Gestaltung: Vorderlicht macht Gesichter sichtbar, meist warmweiß und nicht bunt. Gegenlicht und Deckenlicht geben Farbe und ' +
    'Tiefe. Zwei bis drei Farben je Bild wirken besser als viele. Für Theater ruhige Überblendungen (2000 bis 5000 ms), für ' +
    'Musik kürzere. Bewegungen langsam und mit Versatz oder gespiegelt; schnelle nur für kurze Höhepunkte. Sprechende müssen ' +
    'ausreichend beleuchtet sein.'#10 +
    'Für eine Stimmung mit Bewegung: eine Szene mit Farbe, Helligkeit und Richtung anlegen, dazu einen Bewegungseffekt. Damit ' +
    'der Nutzer beides gemeinsam starten kann, beides in einen Cue einer Cueliste legen.'#10 +
    'Bewegtscheinwerfer ohne aim=true lassen sich nicht richten und nicht bewegen. Den Nutzer bitten, für sie unter ' +
    'Einrichten > Kalibrieren die Bühnenkalibrierung einzustellen.'#10 +
    'Fehlen Höhe oder Aufgabe der Scheinwerfer, den Nutzer danach fragen; er trägt sie unter Einrichten ein.';
end;

end.
