# DMX-Interfaces

Oben auf **Kein Ausgang** klicken und das Interface unter "Hinzufügen" wählen.

| Auswahl | Verbindung |
|---|---|
| Art-Net | Netzwerk, beliebig viele Universen |
| DE-Interface (auch FX5), Nodle U1 (auch R4S) | USB, ohne zusätzlichen Treiber |
| DMX4ALL | COM-Anschluss, 38400 Baud |
| Enttec Pro | COM-Anschluss; auch baugleiche Geräte mit demselben Protokoll |
| Enttec Open | COM-Anschluss; auch einfache USB-DMX-Kabel mit FTDI-Chip |
| Eurolite Pro, Eurolite Pro 2 | COM-Anschluss mit 115200 bzw. 250000 Baud |
| MiniDMX | COM-Anschluss, 115200 Baud |

Die Interfaces mit COM-Anschluss brauchen nur den Windows-Treiber des USB-Chips (meist FTDI, kommt über
Windows Update). Bei einem einzigen Interface genügt "Automatisch". Bei mehreren zeigt die Liste alle
Anschlüsse mit Namen. Wird das Kabel gezogen, verbindet sich das Programm danach von selbst neu.

Erscheint ein FTDI-Interface nicht als COM-Anschluss: Geräte-Manager → "USB Serial Converter" →
Eigenschaften → Erweitert → "VCP laden" ankreuzen und neu einstecken.

**Enttec Open** und die Kabel dieser Art haben keinen eigenen Prozessor, der PC erzeugt das Signal
selbst. Für Vorstellungen ist ein Interface mit Prozessor zuverlässiger.

## DE-Interface, FX5 und Nodle

Windows erkennt diese Interfaces ohne Treiber als HID-Gerät. PC_DIMMER spricht sie direkt an
(`PCD.Output.Usb`), Grundlage ist die Firmware 1.10 des DE-Interfaces.

| Gerät | VID | PID |
|---|---|---|
| DE-Interface | 04B4 | 0F1F |
| FX5 | 16C0 | 088B |
| Nodle U1 | 16D0 | 0830 |
| Nodle R4S | 16D0 | 0833 |

Es kann immer nur ein Programm ein Interface benutzen. Meldet PC_DIMMER "wird schon von einem anderen
Programm oder Ausgang benutzt", das andere Programm schließen; die Verbindung kommt dann von selbst.
Beim Beenden schaltet PC_DIMMER das DMX-Signal ab. Die im Interface gespeicherten Signalzeiten
bleiben unverändert.

## Neuer Treiber

Klasse von `TOutputDriver` ableiten (bei COM-Anschluss von `TSerialDriver` in `PCD.Output.Serial`),
`Send` überschreiben, mit `TOutputManager.RegisterDriver` anmelden und in `DriverInfos`
(`App.Dialogs`) eintragen.
