#!/usr/bin/env python3
"""Baut die kleinen Datendateien fuer die Sternbild-App.

Quelle: d3-celestial (github.com/ofrohn/d3-celestial, BSD-3), das seinerseits
Hipparcos (ESA), die IAU-Sternbilder und IAU-Sternnamen aufbereitet.
Aufruf:  python3 -I sternbilder/tools/daten_bauen.py
"""
import json
import os
import urllib.request

BASE = "https://raw.githubusercontent.com/ofrohn/d3-celestial/master/data/"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "data")


def holen(name):
    with urllib.request.urlopen(BASE + name) as r:
        return json.load(r)


def ra_grad(lon):
    return lon % 360.0


# Auswahl: Sternbilder, die man in Norddeutschland gut sieht.
# Text: Sage/Erklaerung (kindgerecht), tipp: wie man es findet, zeit: wann gut sichtbar.
AUSWAHL = {
    "UMa": ("Großer Bär",
            "Sieben helle Sterne bilden den Großen Wagen, das bekannteste Sternbild bei uns. Er ist eigentlich der Rücken und Schwanz eines riesigen Bären. In Deutschland geht er nie unter.",
            "Sieh nach Norden und such einen großen Wagen mit Deichsel, wie ein Schöpflöffel.",
            "das ganze Jahr"),
    "UMi": ("Kleiner Bär",
            "Am Ende der Deichsel des Kleinen Wagens sitzt der Polarstern. Er steht fast genau im Norden und bewegt sich kaum, deshalb hat er Seefahrern den Weg gezeigt.",
            "Verlängere die hinteren zwei Sterne vom Großen Wagen fünfmal nach oben, dann findest du den Polarstern.",
            "das ganze Jahr"),
    "Cas": ("Kassiopeia",
            "Kassiopeia war eine stolze Königin aus der griechischen Sage. Am Himmel sitzt sie auf ihrem Thron, und der sieht aus wie ein großes W.",
            "Such im Norden ein W oder M. Es steht gegenüber vom Großen Wagen.",
            "das ganze Jahr"),
    "Ori": ("Orion",
            "Orion ist ein riesiger Jäger. Seinen Gürtel erkennst du an drei Sternen in einer Reihe. Die Schulter Beteigeuze leuchtet rötlich, der Fuß Rigel bläulich-weiß.",
            "Such im Süden drei helle Sterne in einer geraden Reihe, das ist der Gürtel.",
            "Winter"),
    "Tau": ("Stier",
            "Der Stier hat ein rotes, funkelndes Auge: den Stern Aldebaran. Gleich daneben liegt ein kleiner Sternhaufen, das Siebengestirn.",
            "Folge dem Gürtel von Orion nach oben rechts, dann kommst du zum roten Auge des Stiers.",
            "Winter"),
    "Gem": ("Zwillinge",
            "Die Zwillinge Kastor und Pollux sind zwei Brüder aus der Sage. Ihre beiden hellen Sterne stehen dicht nebeneinander, wie zwei Köpfe.",
            "Such über Orion zwei helle Sterne nebeneinander, das sind die Köpfe der Zwillinge.",
            "Winter und Frühling"),
    "Aur": ("Fuhrmann",
            "Der Fuhrmann lenkt einen Wagen. Sein hellster Stern heißt Capella, das bedeutet Ziege. Die Sterne bilden ein schiefes Fünfeck.",
            "Such hoch am Himmel einen sehr hellen gelblichen Stern, das ist Capella.",
            "Winter"),
    "CMa": ("Großer Hund",
            "Der Große Hund läuft hinter Orion her. Sein Stern Sirius ist der hellste Stern am ganzen Nachthimmel und funkelt in vielen Farben.",
            "Folge dem Gürtel von Orion nach links unten, dann kommst du zu Sirius.",
            "Winter"),
    "Leo": ("Löwe",
            "Der Löwe liegt am Himmel wie eine große Katze. Vorne hat er eine Sichel, die aussieht wie ein Fragezeichen, und sein Herz ist der Stern Regulus.",
            "Such im Süden ein spiegelverkehrtes Fragezeichen, das ist die Mähne des Löwen.",
            "Frühling"),
    "Boo": ("Bärenhüter",
            "Der Bärenhüter läuft hinter dem Großen Bären her. Sein heller orangefarbener Stern Arktur ist leicht zu finden. Das Sternbild sieht aus wie ein Drachen.",
            "Folge dem Bogen der Deichsel vom Großen Wagen, dann stößt du auf einen orangefarbenen Stern.",
            "Frühling und Sommer"),
    "Lyr": ("Leier",
            "Die Leier ist ein Musikinstrument aus der Sage. Ihr Stern Wega leuchtet bläulich-weiß und ist einer der hellsten Sterne im Sommer. Er ist nur 25 Lichtjahre entfernt, das ist für einen Stern ganz nah.",
            "Such im Sommer hoch oben einen sehr hellen Stern mit einem kleinen Parallelogramm daneben.",
            "Sommer"),
    "Cyg": ("Schwan",
            "Der Schwan fliegt mit ausgebreiteten Flügeln entlang der Milchstraße. Man nennt ihn auch das Kreuz des Nordens. Sein Schwanzstern heißt Deneb.",
            "Such ein großes Kreuz, das genau durch das Band der Milchstraße fliegt.",
            "Sommer und Herbst"),
    "Aql": ("Adler",
            "Der Adler trägt in der Sage die Blitze des Göttervaters Zeus. Sein heller Stern Atair bildet mit Wega und Deneb das berühmte Sommerdreieck.",
            "Such den hellen Stern Wega, dann zwei Handbreit nach unten links den Adler Atair.",
            "Sommer"),
    "Dra": ("Drache",
            "Der Drache windet sich zwischen dem Großen und dem Kleinen Bären hindurch, als wollte er den Himmelsnordpol bewachen. Sein Kopf besteht aus vier Sternen.",
            "Such zwischen den beiden Wagen eine lange, gewundene Sternenkette.",
            "das ganze Jahr"),
    "Peg": ("Pegasus",
            "Pegasus ist ein fliegendes Pferd aus der Sage. Sein Körper ist das große Herbstviereck aus vier Sternen.",
            "Such im Herbst im Süden ein großes, fast quadratisches Viereck.",
            "Herbst"),
}

# Namen heller Sterne, die auf dem Himmel beschriftet werden (HIP-Nummer -> deutscher Name).
STERNE = {
    11767: "Polarstern", 32349: "Sirius", 91262: "Wega", 102098: "Deneb",
    97649: "Atair", 69673: "Arktur", 27989: "Beteigeuze", 24436: "Rigel",
    21421: "Aldebaran", 24608: "Capella", 49669: "Regulus", 37826: "Pollux",
    36850: "Kastor", 37279: "Prokyon",
    54061: "Dubhe", 53910: "Merak",   # die "Hinterachse" des Großen Wagens
}


def main():
    sterne = holen("stars.6.json")["features"]
    namen = holen("constellations.json")["features"]
    linien = holen("constellations.lines.json")["features"]

    # Eckpunkte aller ausgewaehlten Sternbilder: diese Sterne werden immer gezeigt
    lin = {f["id"]: f["geometry"]["coordinates"] for f in linien}
    ecken = []
    for sid in AUSWAHL:
        for kette in lin[sid]:
            ecken.extend((ra_grad(p[0]), p[1]) for p in kette)

    def ist_ecke(ra, dec):
        return any(abs(ra - e[0]) < 0.03 and abs(dec - e[1]) < 0.03 for e in ecken)

    stern_liste = []
    benannt = []
    for f in sterne:
        lon, lat = f["geometry"]["coordinates"]
        mag = f["properties"]["mag"]
        bv = float(f["properties"]["bv"] or 0.6)
        ra = ra_grad(lon)
        # eff: Sortierwert. Figuren-Sterne zaehlen wie helle Sterne (immer sichtbar).
        eff = min(mag, 3.4) if ist_ecke(ra, lat) else mag
        stern_liste.append([round(ra, 3), round(lat, 3), round(mag, 2), round(bv, 2), round(eff, 2)])
        if f["id"] in STERNE:
            benannt.append({"name": STERNE[f["id"]], "ra": round(ra, 3),
                            "dec": round(lat, 3), "mag": mag})
    assert len(benannt) == len(STERNE), "Nicht alle Sternnamen gefunden"
    stern_liste.sort(key=lambda e: e[4])

    mitte = {f["id"]: f["geometry"]["coordinates"] for f in namen}
    bilder = []
    for sid, (name, text, tipp, zeit) in AUSWAHL.items():
        ketten = [[[round(ra_grad(p[0]), 3), round(p[1], 3)] for p in kette] for kette in lin[sid]]
        bilder.append({"id": sid, "name": name, "text": text, "tipp": tipp, "zeit": zeit, "linien": ketten})

    with open(os.path.join(OUT, "sterne.json"), "w") as f:
        json.dump(stern_liste, f, separators=(",", ":"))
    with open(os.path.join(OUT, "sternbilder.json"), "w") as f:
        json.dump({"bilder": bilder, "sterne": benannt}, f, ensure_ascii=False, separators=(",", ":"))
    for g in (3.5, 4.6, 6.5):
        print("  eff <=", g, ":", sum(1 for e in stern_liste if e[4] <= g))
    print(len(stern_liste), "Sterne,", len(bilder), "Sternbilder,", len(benannt), "benannte Sterne")


if __name__ == "__main__":
    main()
