# Bewegung kalibrieren, Bühne in 3D, einzelne Pixel, Geräte aus Szenen entfernen, Kanalübersicht, Audioszenen

## Bewegung kalibrieren

Grenzt den Bewegungsbereich eines Scheinwerfers auf fünf Punkte ein, zum Beispiel auf die vier Ecken
und die Mitte der Bühne. Ersetzt die „Scannerkalibrierung“.

Unter „Einrichten“ den Scheinwerfer anklicken und rechts „Kalibrieren …“ wählen. In der Liste stehen immer:

| Eintrag | Bedeutung |
|---|---|
| Ohne Kalibrierung | ganzer Bewegungsbereich des Geräts |
| Bühnenkalibrierung | die fünf Punkte der Bühne; fest vorhanden, nicht löschbar |
| + Zusatzpunkte | freiwillig: dieselben Punkte auf der anderen Fläche, siehe unten |
| eigene Bereiche | beliebig viele, mit „Neu“ angelegt, zum Beispiel für eine Wand oder eine Tanzfläche |

1. Eintrag markieren. Bei der Bühnenkalibrierung schlägt das Programm die Punkte aus Lage und Höhe des
   Geräts vor. Der Vorschlag nimmt übliche Drehwinkel an und muss am Gerät nachgestellt werden.
2. Die vier Ecken mit der Maus ziehen. Der Scheinwerfer fährt sofort mit und leuchtet dabei weiß.
   Im Viereck ziehen verschiebt alle Ecken zusammen. Pfeiltasten verschieben ganz fein, mit
   Umschalt noch zehnmal feiner. Pan und Tilt lassen sich auch als Prozentwert eintippen.
   Punkt 5 bestimmt, wohin das Gerät in der Mitte leuchtet. Er wandert mit den Ecken, deshalb zuletzt
   einstellen.
3. Rechts mit der Probefahrt prüfen.
4. „Übernehmen“. Danach fährt das Gerät dorthin zurück, wo es vorher war.

Solange das Fenster offen ist, bekommt das Gerät die eingestellten Punkte unverändert, als wäre es „Ohne
Kalibrierung“. Auch die Bühnenansicht zeigt dann diese Stellung.

Der markierte Bereich gilt. Umschalten geht auch ohne das Fenster, unter „Einrichten“ bei
„Bewegungsbereich“, dort auch für mehrere Geräte zugleich. „Kopieren“ und „Einfügen“ übertragen die
Ecken auf ein anderes Gerät.

### Bühnenkalibrierung

Den Lichtkegel nacheinander auf hinten links, hinten rechts, vorne rechts, vorne links und die Mitte
stellen, vom Publikum aus gesehen:

- **hängende** Geräte (Höhe ab 1 m) auf den **Bühnenboden**,
- **stehende** Geräte auf die **Bühnendecke**. Gibt es keine, eine gedachte Fläche in der Höhe benutzen, die
  unter „Einrichten“ (kein Gerät ausgewählt) als Höhe der Bühne eingetragen ist.

KI und andere Programme richten Scheinwerfer nur mit der Bühnenkalibrierung aus
(`docs\Schnittstellen.md`). Aus den fünf Punkten, Lage und Höhe bestimmt PC_DIMMER die wirklichen Drehwinkel
und trifft damit auch Stellen zwischen den Punkten, an Wänden und im Publikum. Lage und Höhe müssen nur
ungefähr stimmen (auf etwa einen Meter), auch ein leicht schräg hängendes Gerät wird ausgeglichen. Passen die
Punkte nicht zusammen, steht das rechts im Fenster; dann gilt ersatzweise die gerade Verbindung zwischen den
Ecken.

### Zusatzpunkte (10 statt 5 Punkte)

Dieselben Punkte noch einmal auf der anderen Fläche: bei hängenden Geräten an der Bühnendecke, bei stehenden
am Bühnenboden. Das Programm schlägt sie aus den ersten fünf vor. Ist das Gerät fast so hoch wie die Fläche,
sind es nur die vier Ecken. „Punkte zurücksetzen“ entfernt sie wieder.

Berechnet mit 165 zufälligen Geräten, Lage auf 50 cm und Punkte auf 15 cm genau, mittlerer Abstand vom Ziel:

| | Bühne und Rückwand | Publikum |
|---|---|---|
| 5 Punkte | 14 cm | 18 cm |
| 10 Punkte | 9 cm | 11 cm |

Fünf Punkte genügen also meistens. Die Zusatzpunkte verbessern das Zielen durch KI, die 3D-Ansicht und die Umgebung
der Bühne. Innerhalb des Rahmens der Pan/Tilt-Fläche ändern sie nichts, dort gelten die ersten fünf Punkte.

Haken „Punkte 1 bis 4 sind die Ecken der Bühne“ aus früheren Fassungen: Der Bereich wird beim Laden zur
Bühnenkalibrierung.

### Über die Ecken hinaus

Der Regler erlaubt dem Gerät, 0 bis 100 % über die Ecken hinauszufahren. Bei der Bühnenkalibrierung stehen
75 % voreingestellt, bei eigenen Bereichen 0 %: Sie bleiben hart begrenzt, bis man es ändert. Früher
eingestellte Geräte behalten ihren Wert (höchstens 50 %), für das Publikum dort den Regler höher stellen.

Bei der Bühnenkalibrierung ist die Fläche außerhalb des Rahmens wie ein aufgeklappter Raum:

| Richtung | hängende Geräte | stehende Geräte |
|---|---|---|
| nach oben | die Rückwand hinauf | die Rückwand herab |
| nach links, rechts | die Seitenwand hinauf | die Seitenwand herab |
| nach unten | ins Publikum, in Kopfhöhe (1,2 m) | ebenso |

75 % sind bei 8 m Bühnentiefe also 6 m ins Publikum. In der Mitte einer der vier Seiten liegt eine Naht: Dort muss
das Gerät umschwenken, weil es sich nicht endlos im Kreis drehen kann. Eigene Bereiche gehen gerade weiter.

Unter „Programmieren“ wird die Pan/Tilt-Fläche dann größer, der Rahmen darin sind die Ecken. Farbe von
Fläche und Punkt:

| Farbe | Bedeutung |
|---|---|
| grün | alle ausgewählten Bewegtscheinwerfer erreichen die Stelle |
| orange | mehrere, aber nicht alle |
| rot | nur einer |
| keine | keiner |

Wer die Stelle nicht erreicht, bleibt am Rand seines Bereichs stehen.

### So wird gerechnet

Szenen, Bewegungen und Bedienfeld arbeiten mit 0 bis 100 % im Viereck, außerhalb mit −100 bis 200 %; erst die
Ausgabe rechnet um. Eine geänderte Kalibrierung wirkt also sofort auf alle vorhandenen Szenen. Pan und
Tilt werden gemeinsam verrechnet (bilineare Interpolation, 16 Bit), danach folgt „Pan/Tilt umkehren“:

    Ecke 1 = oben links, 2 = oben rechts, 3 = unten rechts, 4 = unten links
    Pan  = (1-p)(1-t)·P1 + p(1-t)·P2 + p·t·P3 + (1-p)·t·P4 + 16·M·p(1-p)·t(1-t)      Tilt entsprechend
    M    = Abstand des fünften Punktes vom Mittelwert der vier Ecken, an den Rändern und außerhalb ohne Wirkung

Auf der Pan/Tilt-Fläche stimmen deshalb nur die fünf Punkte genau, dazwischen ist es eine Näherung. Am
gröbsten ist sie bei Geräten, die mitten über der Bühne hängen.

Unter „Programmieren“ zeigt unten rechts ein kleines Bild das Viereck im gesamten Bewegungsbereich und wo
das Gerät gerade steht, daneben stehen Bereichsname und tatsächliche Stellung („am Gerät“). Sind mehrere
Geräte ausgewählt und nicht alle kalibriert, steht dort zum Beispiel „1 von 2 ohne Bereich“.

## Bühne in 3D

Oben rechts in der Bühnenansicht schaltet „2D | 3D“ um.

| Maus in 3D | Wirkung |
|---|---|
| links | Gerät anklicken oder mehrere mit einem Rahmen auswählen, mit Strg oder Umschalt dazu |
| rechts ziehen | Ansicht drehen |
| Mitte ziehen | Bühne verschieben |
| Mausrad | vergrößern |
| Doppelklick ins Leere | Ansicht zurückstellen |

Verschoben werden Geräte nur in der Draufsicht. Beim ausgewählten Gerät zeigt eine Linie die Stelle
senkrecht darunter.

Der Strahl zeigt das gewählte Gobo, auch von zwei Goborädern zugleich, und seine Drehung. Grundlage ist das Bild
des Gobos in der Gerätedatei; ohne Bild erscheint der volle Lichtkegel. Die Drehgeschwindigkeit ist geschätzt.

| Gerät | Richtung des Strahls |
|---|---|
| Deckenlicht, Effektlicht, ohne Aufgabe | senkrecht nach unten; stehend nach oben |
| Gegenlicht | schräg zum Publikum |
| Vorderlicht, Seitenlicht | auf die Bühne |
| Bewegtscheinwerfer mit Bühnenkalibrierung | wie in Wirklichkeit |
| andere Bewegtscheinwerfer | ungefähr, mit üblichen Drehwinkeln gerechnet |

Genauer geht es unter „Einrichten“ mit „Strahl und Winkel …“, auch für mehrere Geräte zugleich: Neigung
(0 = senkrecht nach unten, 90 = waagerecht, 180 = nach oben), Richtung (0 = Publikum, 90 = rechts, 180 =
hinten, 270 = links), Öffnungswinkel und bei Bewegtscheinwerfern der Drehbereich. Am Licht ändert das nichts;
3D-Ansicht und KI rechnen damit. Es ist eine grobe Vorschau ohne Schatten, Prisma und Zoom.

In der Draufsicht zeigt der Lichtkegel mit aktiver Bühnenkalibrierung auf die Stelle, die er trifft. Sonst
wandert er in einem gedachten Quadrat um das Gerät, genau wie der Punkt auf der Pan/Tilt-Fläche.

## Einzelne Pixel (Pixelbars, Matrizen)

Unter „Programmieren“ gilt eine Einstellung zunächst für das ganze Gerät. Einzelne Pixel wählen:

- In der Bühnenansicht **Alt** gedrückt halten und einen Pixel anklicken oder über mehrere ziehen.
  Mit Strg+Alt kommen Pixel dazu, ein Klick auf einen gewählten nimmt ihn wieder heraus.
- Oder rechts im Pixelfeld klicken oder ziehen, mit Strg kommen weitere dazu. Sind mehrere Geräte
  ausgewählt, gilt die Wahl für alle (Pixel 3 heißt Pixel 3 jeder Leiste).

Farbe und Regler wirken dann nur auf die gewählten Pixel, Szenen speichern sie einzeln. „ganzes
Gerät“, Esc oder ein Klick ohne Alt heben die Pixelwahl auf. Hat das Gerät keinen Dimmer, gilt der Regler
für jeden Pixel einzeln. Teilen sich alle Pixel einen echten Dimmer,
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
