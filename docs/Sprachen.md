# Sprachen

PC_DIMMER gibt es auf Deutsch, Englisch und Französisch.

- Beim ersten Start gilt die Sprache von Windows. Kennt das Programm sie nicht, erscheint Englisch.
- Umstellen: oben links auf das **Logo** klicken und die Sprache auswählen. Sie gilt nach einem
  Neustart, den das Programm anbietet. Weboberfläche, Stream Deck und X-Touch stellen sich mit um.
- Namen, die du selbst vergibst (Geräte, Szenen, Abläufe), bleiben unverändert. Projekte lassen sich
  in jeder Sprache öffnen.
- Neu angelegte Elemente bekommen ihren vorgeschlagenen Namen in der eingestellten Sprache.
- Gängige Namen aus den Gerätedateien („Rot“, „Offen“) werden beim Anzeigen übersetzt, andere
  erscheinen so, wie sie in der Datei stehen.

## Texte ändern oder eine Sprache ergänzen

Alle Texte stehen in `src\lang\Texte.txt`, eine Zeile je Text:

    Speichern | Save | Enregistrer

- Die erste Spalte ist der deutsche Text und zugleich der Schlüssel. Er steht genauso im Quelltext.
- Steht nur der deutsche Text da, ist er in allen Sprachen gleich.
- Platzhalter wie `%d` und `%s` müssen in derselben Reihenfolge vorkommen.
- Eine weitere Sprache ist eine weitere Spalte: Kürzel in die erste Zeile (`de | en | fr | it`), Name in die
  zweite. Dann muss jede mehrspaltige Zeile diese Spalte bekommen.
- Danach `build.ps1` ausführen. `Tests.Lang` meldet fehlende Texte und falsche Platzhalter.

Im Quelltext übersetzt `Tr('Speichern')`. In `src\web\index.html` übersetzt das Programm `T("…")` und
`{{…}}` beim Start. Der Oberflächentest läuft in jeder Sprache und meldet zu lange Beschriftungen:

    bin\UiTest.exe "examples\Kleine Bühne.pcd6" build\ui 1 fr

Die Beispielprojekte in den drei Sprachen erzeugt `tools\MakeDemo`.
