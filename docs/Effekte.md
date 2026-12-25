# Fertige Effekte und Handbedienung

## Fertige Effekte

Geräte auf der Bühne auswählen, unter „Programmieren“ rechts auf „Fertiger Effekt …“ klicken
(oder unter „Abläufe“ auf „Neu“) und eine Kachel anklicken. Der Effekt läuft sofort. Ist nichts
ausgewählt, gilt er unter „Abläufe“ für alle Lampen.

| Effekt | Wirkung |
|---|---|
| Feuer, Kerze | flackern, jede Lampe für sich |
| Gewitter | dunkles Nachtblau, alle Lampen blitzen zusammen und verschieden hell |
| Wasser | wandernde Blau- und Türkistöne |
| Sonnenaufgang, Sonnenuntergang | laufen einmal durch (eine Minute, einstellbar) und bleiben dann stehen |
| Fernseher | harte Bildwechsel, alle Lampen gleich |
| Defekte Lampe | Wackelkontakt in unregelmäßigen Abständen |
| Blaulicht | Doppelblitze, benachbarte Lampen im Wechsel |
| Atmen | sanft heller und dunkler |
| Sterne | einzelne Lampen oder Pixel funkeln auf |
| Disco | jeder Schlag eine neue Farbe, folgt dem Takt |

Reine Dimmer spielen nur die Helligkeit, LED-Leisten jeden Pixel einzeln. Einstellbar sind Farben,
Helligkeit, Stärke (wie weit es dunkler wird), Tempo und ob alle Geräte gleich laufen.

Technik: Ein fertiger Effekt ist ein `TEffect` mit `Target = etMood`. Voreinstellungen stehen in
`Moods` (`PCD.Items`), der Verlauf in `MoodValue` (`PCD.Flow`). Ein neuer Effekt braucht nur einen
Eintrag in `TEffectShape`, `EffectShapeNames`, `ShapeKeys` und `Moods` sowie einen Zweig in
`MoodValue`. Zufall kommt aus `Noise` und hängt nur von Gerät und Zeit ab, damit Zeitleisten an
jeder Stelle dasselbe zeigen.

## Von Hand eingestellte Geräte

Was von Hand eingestellt ist, hat Vorrang vor allen Szenen und Abläufen. Auf der Bühne ist das
am Gerät zu sehen:

- Rotes Schloss: Eine laufende Szene oder ein Ablauf will das Gerät steuern und kommt nicht durch.
- Graue Hand: Das Gerät ist von Hand eingestellt, im Moment hält das nichts auf.

Ein Klick auf das Zeichen gibt das Gerät frei. Sind Geräte blockiert, erscheint über der Bühne ein
Hinweis; ein Klick darauf gibt alle blockierten Geräte frei. Freigeben verwirft die Einstellungen
von Hand. Die Szene, die gerade bearbeitet wird, zählt nicht als blockiert. Ein neuer fertiger
Effekt gibt die Werte, die er braucht, von selbst frei.

Technik: `TKernel.GetManual`, `TController.ManualStates`, Zeichnung in `App.StageView`.
