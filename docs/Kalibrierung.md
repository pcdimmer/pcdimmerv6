# Bewegung kalibrieren, einzelne Pixel, Geräte aus Szenen entfernen, Kanalübersicht, Audioszenen

## Bewegung kalibrieren

Grenzt den Bewegungsbereich eines Scheinwerfers auf vier Punkte ein, zum Beispiel auf die vier Ecken
der Bühne. Ersetzt die „Scannerkalibrierung“.

1. Unter „Einrichten“ den Scheinwerfer anklicken und rechts „Kalibrieren …“ wählen.
2. „Neu“ legt einen Bereich an. Jedes Gerät kann beliebig viele Bereiche haben.
3. Die vier Ecken mit der Maus ziehen. Der Scheinwerfer fährt sofort mit und leuchtet dabei weiß.
   Im Viereck ziehen verschiebt alle Ecken zusammen. Pfeiltasten verschieben ganz fein, mit
   Umschalt noch zehnmal feiner. Pan und Tilt lassen sich auch als Prozentwert eintippen.
4. Rechts mit der Probefahrt prüfen: Die ganze Fläche entspricht jetzt dem Viereck.
5. „Übernehmen“. Danach fährt das Gerät dorthin zurück, wo es vorher war.

Der in der Liste markierte Bereich gilt. Umschalten geht auch ohne das Fenster, unter „Einrichten“
bei „Bewegungsbereich“, dort auch für mehrere Geräte zugleich. „Kopieren“ und „Einfügen“ übertragen
die Ecken auf ein anderes Gerät.

Szenen, Bewegungen und Bedienfeld arbeiten weiter mit 0 bis 100 %; erst die Ausgabe rechnet um. Eine
geänderte Kalibrierung wirkt also sofort auf alle vorhandenen Szenen. Pan und Tilt werden gemeinsam
verrechnet (bilineare Interpolation, 16 Bit), danach folgt „Pan/Tilt umkehren“:

    Ecke 1 = oben links, 2 = oben rechts, 3 = unten rechts, 4 = unten links
    Pan  = (1-p)(1-t)·P1 + p(1-t)·P2 + p·t·P3 + (1-p)·t·P4      Tilt entsprechend

Unter „Programmieren“ entspricht die ganze Pan/Tilt-Fläche dem gewählten Bereich. Unten rechts zeigt
ein kleines Bild das Viereck im gesamten Bewegungsbereich und wo das Gerät gerade steht, daneben
stehen Bereichsname und tatsächliche Stellung („am Gerät“). Jedes Gerät hat eigene Bereiche: Sind
mehrere ausgewählt und nicht alle kalibriert, steht dort zum Beispiel „1 von 2 ohne Bereich“.

In der Bühnenansicht wandert der Lichtkegel in einem gedachten Quadrat um das Gerät, genau wie der
Punkt auf der Pan/Tilt-Fläche. Drehwinkel und Kalibrierung des Geräts spielen dort keine Rolle; die
unter „Einrichten“ eingestellte Drehung dreht das Quadrat mit.

## Einzelne Pixel (Pixelbars, Matrizen)

Unter „Programmieren“ gilt eine Einstellung zunächst für das ganze Gerät. Einzelne Pixel wählen:

- In der Bühnenansicht **Alt** gedrückt halten und einen Pixel anklicken oder über mehrere ziehen.
  Mit Strg+Alt kommen Pixel dazu, ein Klick auf einen gewählten nimmt ihn wieder heraus.
- Oder rechts im Pixelfeld klicken oder ziehen, mit Strg kommen weitere dazu. Sind mehrere Geräte
  ausgewählt, gilt die Wahl für alle (Pixel 3 heißt Pixel 3 jeder Leiste).

Farbe und Regler wirken dann nur auf die gewählten Pixel, Szenen speichern sie einzeln. „ganzes
Gerät“, Esc oder ein Klick ohne Alt heben die Pixelwahl auf. Teilen sich alle Pixel einen Dimmer,
steht am Regler „Dimmer (ganzes Gerät)“; die Helligkeit einzelner Pixel stellt dann der Balken unter
der Farbfläche ein.

## Nur ausgewählte Geräte speichern

Mit dem Haken „nur selektierte Geräte“ unter „Als Szene speichern“ kommen nur die gerade ausgewählten
Geräte in die Szene, auch bei „Das ganze sichtbare Bühnenbild speichern“. Das eingestellte Licht
bleibt stehen. Der Haken gilt ebenso für „aktualisieren“: Die ausgewählten Geräte werden übernommen,
alle anderen behalten in der Szene ihre bisherigen Werte.

## Geräte aus einer Szene entfernen

Unter „Programmieren“ die Szene markieren und mit dem Stift laden, die Geräte auswählen und rechts
unten „Aus Szene entfernen“ wählen. Die Szene ist sofort geändert, Strg+Z holt die Geräte zurück.
Beim Entfernen gilt immer das ganze Gerät, auch wenn nur einzelne Pixel gewählt sind. Ein grauer
Knopf bedeutet: Die ausgewählten Geräte kommen in der Szene nicht vor.

Ist keine Szene geladen, heißt der Knopf „Geräte loslassen“. Er verwirft die Einstellungen der
ausgewählten Geräte, damit sie nicht mit in eine neue Szene oder einen neuen Schritt kommen.

## Kanalübersicht

Öffnen mit F8 oder dem Kachelsymbol oben rechts. Jede Kachel zeigt Adresse, Kanalname, Gerät und den
Wert (0–255), der gerade wirklich ausgegeben wird. Die Reiter schalten das Universum um, das Suchfeld
findet Geräte, Kanäle und Adressen. Ein Klick wählt das Gerät im Hauptfenster aus. Ein roter Rahmen
bedeutet: Mehrere Geräte liegen auf derselben Adresse. Das Fenster darf offen bleiben.

## Audioszenen

Spielen eine Musik- oder Geräuschdatei ab und ändern kein Licht. Anlegen unter „Abläufe“, „Neu“,
„Audioszene (nur Ton) …“ oder Dateien aus dem Explorer in die Liste ziehen.

Einstellbar sind Datei, Grundlautstärke, Panorama (links/rechts), Einblenden beim Start und
Ausblenden beim Stopp. Starten lassen sie sich wie jede Szene: im Bereich „Show“, in Cuelisten, auf
dem Kontrollpanel und über die Fernbedienung. Mehrere können gleichzeitig laufen. Ist die Datei zu
Ende, endet die Szene von selbst. Auf Lichtspuren einer Zeitleiste passen sie nicht; dort gibt es
Musikspuren.
