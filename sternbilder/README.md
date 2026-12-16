# Sternbilder (Meta Quest 3S)

VR-Lernspiel für Kinder (ab ca. 7 Jahren), stehend gespielt: Den Nachthimmel über
Norddeutschland erkunden und 15 Sternbilder finden. Godot 4.8, OpenXR.

## Bedienung

| Taste | Funktion |
|---|---|
| Auslöser | auswählen / weiter (Entdecken: Geschichte vorlesen). Über der Tafel gedrückt halten = Tafel verschieben |
| Grip (seitlich) | nächstes Spiel |
| A / X | Jahreszeit weiter, der Himmel dreht sich (Winter → Frühling → Sommer → Herbst) |
| B / Y | Hilfslinien und Sternnamen an/aus |
| Stick hoch / runter | mehr / weniger Sterne (wenige, mittlere Menge, alle) |
| Stick links / rechts | Himmel drehen (Zeitraffer, nur beim Entdecken) |
| Stick drücken | Tafel wieder vor mich holen |

Die Tafel schwebt vor dir und zeigt Aufgabe, Geschichte und die Tastenbelegung. Unten steht die zuletzt gedrückte Taste.

## Spiele

- **Sternen-Jagd (Standard, für Kinder):** Die App nennt ein Sternbild und zeigt auf der Tafel ein Suchbild davon. Mit dem Controller zeigen und den Auslöser ziehen. Heiß-Kalt-Spiel: Zielkreis, Vibration und Text werden "heißer", je näher man ist. Nach 12 s kommt die Himmelsrichtung, nach 30 s ein Hinweiskreis. Gefunden gibt Feuerwerk, Klang und die Figur leuchtet auf. Fünf Sternbilder füllen die Sterne-Leiste, dann dreht sich der Himmel zur nächsten Jahreszeit. Nach 20 Sternbildern (vier Jahreszeiten) ist man Sternen-Meister.
- **Entdecken:** auf den Himmel zeigen, die Figur leuchtet auf, Name und Geschichte erscheinen.
- **Verbinden:** Die Sterne eines Sternbilds leuchten als Ringe. Alle antippen, dann erscheint die Figur.
- **Polarstern:** Lehrpfad in vier Schritten: Großer Wagen finden, Merak und Dubhe, Abstand fünfmal anlegen, Polarstern.

Grip schaltet zwischen den Spielen um (für Große oder Lehrkräfte). Kinder brauchen nur Zeigen und Auslöser.

Standardmäßig sieht man nur wenige Sterne (362), damit die Figuren erkennbar sind. Die Sterne der 15 Sternbilder sind immer dabei.
Es werden nur Sternbilder gefragt, die in der gewählten Jahreszeit hoch genug am Himmel stehen.

Am PC zum Testen: Maus zeigen, rechte Maustaste halten und ziehen = umschauen, Linksklick = Auslöser, M / J / H / S = Spiel / Jahreszeit / Hilfslinien / Sternmenge.

## Daten

`data/sterne.json` (5.044 Sterne bis Helligkeit 6, nach Sichtbarkeit sortiert) und `data/sternbilder.json` (Linien, deutsche Namen, Geschichten)
werden von `tools/daten_bauen.py` aus [d3-celestial](https://github.com/ofrohn/d3-celestial) erzeugt
(Hipparcos-Katalog der ESA, IAU-Sternbilder). Die Texte (Geschichten, Tipps) stehen im Skript unter `AUSWAHL`;
dort lassen sich weitere Sternbilder aus den 88 ergänzen.

```bash
python3 -I sternbilder/tools/daten_bauen.py
```

## APK

Wird bei jedem Push nach `main` gebaut, der `sternbilder/` ändert (GitHub → Actions → Artefakt `sternbilder-apk`).
Installation wie beim Körper-Puzzle über den Meta Quest Developer Hub.
