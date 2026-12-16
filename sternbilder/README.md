# Sternbilder (Meta Quest 3S)

VR-Lernspiel für Kinder (ab ca. 7 Jahren), stehend gespielt: Den Nachthimmel über
Norddeutschland erkunden und 15 Sternbilder finden. Godot 4.8, OpenXR.

## Bedienung

| Taste | Funktion |
|---|---|
| Auslöser | Suchen: Sternbild auswählen, danach nächstes Sternbild |
| Grip | Spielart wechseln: Entdecken ⇄ Suchen |
| A / X | Jahreszeit weiter, der Himmel dreht sich (Winter → Frühling → Sommer → Herbst) |
| B / Y | Hilfslinien und Sternnamen an/aus |

- **Entdecken:** auf den Himmel zeigen. Die Figur leuchtet auf, Name und kurze Geschichte stehen auf der Tafel am linken Controller.
- **Suchen:** "Finde das Sternbild X". Nach 20 s kommt ein Tipp, nach 45 s ein Hinweiskreis.
- Es werden nur Sternbilder gefragt, die in der gewählten Jahreszeit hoch genug am Himmel stehen.

Am PC zum Testen: Maus zeigen, rechte Maustaste halten und ziehen = umschauen, Linksklick = Auslöser, M / J / H = Spielart / Jahreszeit / Hilfslinien.

## Daten

`data/sterne.json` (5.044 Sterne bis Helligkeit 6) und `data/sternbilder.json` (Linien, deutsche Namen, Geschichten)
werden von `tools/daten_bauen.py` aus [d3-celestial](https://github.com/ofrohn/d3-celestial) erzeugt
(Hipparcos-Katalog der ESA, IAU-Sternbilder). Die Texte (Geschichten, Tipps) stehen im Skript unter `AUSWAHL`;
dort lassen sich weitere Sternbilder aus den 88 ergänzen.

```bash
python3 -I sternbilder/tools/daten_bauen.py
```

## APK

Wird bei jedem Push nach `main` gebaut, der `sternbilder/` ändert (GitHub → Actions → Artefakt `sternbilder-apk`).
Installation wie beim Körper-Puzzle über den Meta Quest Developer Hub.
