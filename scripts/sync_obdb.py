#!/usr/bin/env python3
"""Baut aus den OBDb-Repositories die Scanner-Vorlagen der App.

Läuft im Workflow "Sync OBDb". Geschrieben werden je Marke eine Datei
``BoostMonitor/Resources/OBDb/<marke>.json`` und eine ``report.md``.
Es werden ausschließlich lesende Abfragen (Dienst 21 und 22) übernommen. Alles,
was sich nicht sicher umrechnen lässt, wird übersprungen und gezählt.

Daten: OBDb (https://github.com/OBDb), Lizenz CC BY-SA 4.0.
Nur Standardbibliothek, ``GITHUB_TOKEN`` erhöht das API-Limit.
Zum Testen ohne Netz: ``--local ORDNER`` mit geklonten Repositories.
"""

import argparse
import collections
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ORG = "OBDb"
DEFAULT_BRANDS = "Audi,BMW,Mercedes-Benz,Volkswagen,Skoda,Seat,Porsche,MINI"
BRAND_ALIASES = {"mercedes": "mercedes-benz", "vw": "volkswagen"}
# Weitere Repository-Präfixe je Marke.
REPO_PREFIXES = {"volkswagen": ["volkswagen", "vw"]}

# Reine Elektromodelle (Teil des Repository-Namens hinter der Marke).
ELECTRIC_MODELS = {
    "audi": r"(q\d-|rs-)?e-tron(-gt)?",
    "bmw": r"i3s?|i4|i5|i7|ix\d?|\d-series-edrive",
    "mercedes-benz": r"eq[a-z](-.*)?",
    "mini": r"cooper-se",
    "volkswagen": r"id[.\-]?.*|e-golf|e-up",
    "skoda": r"enyaq|elroq|citigo-e-iv",
    "seat": r"mii-electric",
    "cupra": r"born|tavascan",
    "porsche": r"taycan|macan-electric",
    "ford": r"mustang-mach-e|f-150-lightning|e-transit",
    "opel": r".*-e|ampera(-e)?",
    "volvo": r"ex\d+|c40|ec40",
    "hyundai": r"ioniq-?\d.*|.*electric|.*-ev|nexo",
    "kia": r"ev\d.*|.*-ev|niro-ev",
}

# Anzahl Kandidaten je Modell und Messwert, damit die Suche kurz bleibt. Signale hinter
# Byte E oder mit erschlossener Einheit zählen getrennt und verdrängen so keinen anderen Code.
CANDIDATE_LIMIT = 4

CATEGORIES = {
    "oilTemp": "Motoröl-Temperatur",
    "transmissionTemp": "Getriebeöl-Temperatur",
    "oilPressure": "Öldruck",
    "boost": "Ladedruck",
    "lambdaActual1": "Lambda/AFR",
    "lambdaActual2": "Lambda/AFR",
    "knockRetard": "Klopfen/Zündung",
    "timingAdvance": "Klopfen/Zündung",
    "misfireCount": "Zündaussetzer",
    "railPressure": "Rail-/Kraftstoffdruck",
    "actualTorque": "Drehmoment",
    "demandTorque": "Drehmoment",
    "catalystTemp": "Kat-/Abgastemperatur",
    "exhaustGasTemp1": "Kat-/Abgastemperatur",
    "exhaustGasTemp2": "Kat-/Abgastemperatur",
    "dpfSootMass": "Partikelfilter",
    "dpfLoadPercent": "Partikelfilter",
    "dpfDiffPressure": "Partikelfilter",
    "dpfTemp": "Partikelfilter",
    "dpfRegenDistance": "Partikelfilter",
    "dpfRegenTime": "Partikelfilter",
    "dpfRegenActive": "Partikelfilter",
}

# Gültiger Bereich je Messwert in der Einheit der App.
RANGES = {
    "oilTemp": (-39, 200),
    "transmissionTemp": (-39, 200),
    "oilPressure": (0, 15),
    "lambdaActual1": (0.5, 2),
    "lambdaActual2": (0.5, 2),
    "knockRetard": (-30, 30),
    "timingAdvance": (-30, 60),
    # Ab 65000 beginnt der Bereich der 16-Bit-Ersatzwerte (0xFFFF = ungültig).
    "misfireCount": (0, 64999),
    "railPressure": (0, 3500),
    "actualTorque": (-125, 130),
    "demandTorque": (-125, 130),
    "catalystTemp": (-39, 1300),
    "exhaustGasTemp1": (-39, 1300),
    "exhaustGasTemp2": (-39, 1300),
    "dpfSootMass": (0, 200),
    "dpfLoadPercent": (0, 255),
    "dpfDiffPressure": (-100, 1500),
    "dpfTemp": (-39, 1300),
    "dpfRegenDistance": (0, 100000),
    "dpfRegenTime": (0, 1000000),
    "dpfRegenActive": (0, 1),
}

APP_UNITS = {
    "oilTemp": "°C", "transmissionTemp": "°C", "catalystTemp": "°C", "exhaustGasTemp1": "°C",
    "exhaustGasTemp2": "°C", "dpfTemp": "°C", "oilPressure": "bar", "boost": "bar",
    "railPressure": "bar", "lambdaActual1": "λ", "lambdaActual2": "λ", "knockRetard": "°",
    "timingAdvance": "°", "misfireCount": "", "actualTorque": "%", "demandTorque": "%",
    "dpfSootMass": "g", "dpfLoadPercent": "%", "dpfDiffPressure": "hPa", "dpfRegenDistance": "km",
    "dpfRegenTime": "min", "dpfRegenActive": "",
}

PSI_IN_BAR = 0.0689475729

# Umrechnung je Einheitenfamilie: OBDb-Einheit -> (Faktor, Versatz).
KELVIN_OFFSET = -273.15
TEMPERATURE = {"celsius": (1, 0), "kelvin": (1, KELVIN_OFFSET), "fahrenheit": (5 / 9, -160 / 9)}
BAR = {
    "bars": (1, 0), "kilopascal": (0.01, 0), "psi": (PSI_IN_BAR, 0), "megapascal": (10, 0),
    "hectopascal": (0.001, 0), "millibars": (0.001, 0),
}
HPA = {"hectopascal": (1, 0), "millibars": (1, 0), "kilopascal": (10, 0), "bars": (1000, 0)}
UNITS = {
    "oilTemp": TEMPERATURE, "transmissionTemp": TEMPERATURE, "catalystTemp": TEMPERATURE,
    "exhaustGasTemp1": TEMPERATURE, "exhaustGasTemp2": TEMPERATURE, "dpfTemp": TEMPERATURE,
    "oilPressure": BAR, "boost": BAR, "railPressure": BAR,
    "lambdaActual1": {"scalar": (1, 0), "lambda": (1, 0)},
    "lambdaActual2": {"scalar": (1, 0), "lambda": (1, 0)},
    "knockRetard": {"degrees": (1, 0)},
    "timingAdvance": {"degrees": (1, 0)},
    "misfireCount": {"scalar": (1, 0), None: (1, 0)},
    "actualTorque": {"percent": (1, 0)},
    "demandTorque": {"percent": (1, 0)},
    "dpfSootMass": {"grams": (1, 0), "milligrams": (0.001, 0)},
    "dpfLoadPercent": {"percent": (1, 0)},
    "dpfDiffPressure": HPA,
    "dpfRegenDistance": {"kilometers": (1, 0), "miles": (1.609344, 0)},
    "dpfRegenTime": {"minutes": (1, 0), "seconds": (1 / 60, 0), "hours": (60, 0)},
    "dpfRegenActive": {"offon": (1, 0), "noyes": (1, 0), "yesno": (1, 0), "scalar": (1, 0)},
}

# Abweichende Schreibweisen derselben Einheit.
UNIT_ALIASES = {
    "c": "celsius", "°c": "celsius", "degc": "celsius", "centigrade": "celsius",
    "k": "kelvin", "°k": "kelvin", "degk": "kelvin", "kelvins": "kelvin",
    "f": "fahrenheit", "°f": "fahrenheit", "degf": "fahrenheit",
    "g": "grams", "gram": "grams", "mg": "milligrams", "milligram": "milligrams",
    "bar": "bars", "bara": "bars", "barg": "bars",
    "hpa": "hectopascal", "hectopascals": "hectopascal", "mbar": "millibars", "millibar": "millibars",
    "kpa": "kilopascal", "kilopascals": "kilopascal", "mpa": "megapascal", "megapascals": "megapascal",
    "h": "hours", "hour": "hours", "min": "minutes", "minute": "minutes",
    "s": "seconds", "sec": "seconds", "second": "seconds",
    "km": "kilometers", "kilometer": "kilometers", "%": "percent",
}
# So kennzeichnet OBDb Signale ohne bekannte Einheit.
NO_UNIT = (None, "unknown", "scalar")

# Datenbytes, die der Formel-Auswerter der App kennt.
BYTE_NAMES = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"

# Wörter, die einen Sollwert, eine Anpassung oder einen Zähler statt eines Messwerts anzeigen.
NOT_A_READING = re.compile(
    r"target|specified|commanded|set ?point|desired|adapt|threshold|limit|switch|voltage|"
    r"\braw\b|offset|difference|deviation|learn|reference|statistic|histor|replace|between|"
    r"number of|exceed|warning|lifetime|maximum|minimum|\bmax\b|\bmin\b|duty|position|actuator|"
    r"\bvalve\b|controller|regulator|component|calibration|error|fault|plausib|\btest\b"
)


class Skip(Exception):
    """Relevantes Signal, das nicht übernommen werden kann."""


def unit_of(signal):
    """Einheit in OBDb-Schreibweise, abweichende Schreibweisen vereinheitlicht."""
    unit = signal.get("fmt", {}).get("unit")
    if not isinstance(unit, str):
        return None
    lowered = unit.strip().lower()
    return UNIT_ALIASES.get(lowered, lowered)


def is_kelvin_offset(value):
    return -273.2 <= value <= -273.0


def scaling_of(signal):
    """Faktor und Versatz je Rohwert-Bit in der Einheit des Signals."""
    fmt = signal.get("fmt", {})
    try:
        multiplier, divisor = float(fmt.get("mul", 1)), float(fmt.get("div", 1))
        summand = float(fmt.get("add", 0))
    except (TypeError, ValueError):
        raise Skip("Unvollständige Formel")
    if divisor == 0 or multiplier == 0:
        raise Skip("Unvollständige Formel")
    return multiplier / divisor, summand


def is_close(first, second):
    return abs(first - second) <= max(abs(first), abs(second)) * 1e-3


class Evidence:
    """Was alle geladenen Fahrzeuge zusammen über eine Abfrage aussagen.

    OBDb beschreibt dieselbe Abfrage in mehreren Repositories, teils ohne Einheit oder mit
    vergessener Kelvin-Umrechnung. Eine vollständige Angabe zu exakt denselben Bytes
    klärt solche Lücken.
    """

    def __init__(self):
        self.scalings = collections.defaultdict(set)
        self.units = collections.defaultdict(set)

    @staticmethod
    def key(signal, command):
        fmt = signal.get("fmt", {})
        return (
            json.dumps(command.get("cmd"), sort_keys=True), str(command.get("hdr", "")).upper(),
            str(command.get("eax", "")).upper(), fmt.get("bix", 0), fmt.get("len"),
        )

    def add(self, signal, command):
        unit = unit_of(signal)
        if unit in NO_UNIT:
            return
        key = self.key(signal, command)
        self.units[key].add(unit)
        try:
            metric = classify(signal, command)
            if metric is None or unit not in UNITS[metric]:
                return
            scale, summand = scaling_of(signal)
        except Skip:
            return
        factor, offset = UNITS[metric][unit]
        self.scalings[key, APP_UNITS[metric]].add(
            (scale * factor, summand * factor + offset, bool(signal["fmt"].get("sign"))))

    def has_kelvin_twin(self, metric, signal, command):
        """Dieselben Bytes mit gleicher Teilung sind anderswo als Kelvin belegt."""
        scale, _ = scaling_of(signal)
        known = self.scalings.get((self.key(signal, command), APP_UNITS[metric]), ())
        return any(is_close(scale, other) and is_kelvin_offset(offset) for other, offset, _ in known)

    def missing_unit(self, metric, signal, command):
        """Einheit eines Signals ohne Angabe, ``None`` wenn sie nicht eindeutig ist."""
        name = str(signal.get("name", "")).lower()
        units = UNITS[metric]
        scale, summand = scaling_of(signal)
        # Die Einheit steht im Namen: "…, h, bank 1" oder "…, grams".
        if "hours" in units and re.search(r", (h|hours)(,|$)", name):
            return "hours"
        if "grams" in units and re.search(r", (g|grams)(,|$)", name):
            return "grams"
        # Ein Versatz von -273,1 rechnet bereits von Kelvin in °C um.
        if units is TEMPERATURE and is_kelvin_offset(summand):
            return "celsius"
        # Gleiche Bytes, gleiche Umrechnung, anderswo mit Einheit. Nur wenn sich alle Angaben einig sind.
        known = self.scalings.get((self.key(signal, command), APP_UNITS[metric]), set())
        if len({(round(scale, 9), round(offset, 1), signed) for scale, offset, signed in known}) == 1:
            known_scale, known_offset, signed = next(iter(known))
            for unit, (factor, offset) in units.items():
                if unit not in NO_UNIT and signed == bool(signal["fmt"].get("sign")) \
                        and is_close(scale * factor, known_scale) \
                        and abs(summand * factor + offset - known_offset) < 0.1:
                    return unit
        # Rußmasse als 16-Bit-Wert mit 0,01 je Bit: Nur Gramm ergibt einen möglichen Bereich.
        # Nicht, wenn dieselben Bytes anderswo etwas anderes bedeuten.
        if metric == "dpfSootMass" and unit_of(signal) == "unknown" and "soot mass" in name \
                and signal.get("fmt", {}).get("len") == 16 and is_close(scale, 0.01) and summand == 0 \
                and self.units.get(self.key(signal, command), set()) <= {"grams"}:
            return "grams"
        return None


def classify(signal, command):
    """Messwert der App zu einem OBDb-Signal, ``None`` wenn es nicht gesucht wird.

    Wirft ``Skip``, wenn das Signal zu einer gesuchten Kategorie gehört, die App es
    aber nicht darstellen kann.
    """
    name = " ".join(str(signal.get("name", "")).lower().split())
    path = str(signal.get("path", "")).lower()
    suggested = signal.get("suggestedMetric")
    unit = unit_of(signal)
    is_gearbox = str(command.get("hdr", "")).upper() == "7E1" or path.startswith("transmission")
    bank2 = re.search(r"\bbank ?2\b|\bb2\b", name) is not None
    usable = NOT_A_READING.search(name) is None

    if suggested == "gear" or re.search(r"^(current |engaged )?gear$|^current gear\b", name):
        raise Skip("Gang: wird in der App berechnet")

    if re.search(r"dpf|gpf|particulate|particle filter|\bsoot\b", name) or "dpf" in path:
        if re.search(r"\bash\b", name):
            raise Skip("Partikelfilter-Asche: kein passender Messwert in der App")
        if re.search(r"regenerat", name):
            if re.search(r"distance|\bkm\b|mileage", name) and "since" in name:
                return "dpfRegenDistance"
            if re.search(r"time", name) and "since" in name:
                return "dpfRegenTime"
            if re.search(r"\bactive\b|in progress", name):
                return "dpfRegenActive"
            return None
        if not usable or "water" in name:
            return None
        if re.search(r"soot (mass|load)", name) and unit != "percent":
            return "dpfSootMass"
        if re.search(r"soot|load|fill", name) and unit == "percent":
            return "dpfLoadPercent"
        if "differential pressure" in name:
            return "dpfDiffPressure"
        if "temperature" in name:
            return "dpfTemp"
        return None

    if "misfire" in name:
        if re.search(r"per ?1000|/ ?1000|acceleration|status|monitor|learn|reference|torque|threshold|enable", name):
            return None
        return "misfireCount"

    if re.search(r"knock.*(retard|correction)|(ignition|timing).*retard|retard.*(knock|ignition|timing)", name):
        return "knockRetard" if usable else None
    if re.search(r"ignition (timing|advance|angle)|timing advance", name):
        return "timingAdvance" if usable and not re.search(r"delay|adjust", name) else None

    if suggested == "o2Lambda" or re.search(r"lambda|air.?fuel ratio|\bafr\b", name):
        actual = suggested == "o2Lambda" or re.search(r"actual|measured", name)
        downstream = re.search(r"sensor 2|probe 2|downstream|after|behind|post", name)
        if actual and usable and not downstream and not re.search(r"total|integrator|trim|heater|status", name):
            return "lambdaActual2" if bank2 else "lambdaActual1"
        return None

    if suggested == "absoluteBoostPressure" or re.search(r"\b(boost|charge( air)?) pressure\b", name):
        return "boost" if usable else None

    if re.search(r"torque", name):
        if re.search(r"actual", name) and usable:
            return "actualTorque"
        if re.search(r"driver.*demand|demand.*driver|driver.*request", name):
            return "demandTorque"
        return None

    if not usable:
        return None

    gearbox_name = re.search(r"transmission|gearbox|\batf\b|\bdsg\b|gear ?oil", name)
    if suggested == "transmissionFluidTemperature" or (gearbox_name and "temperature" in name):
        return None if "clutch" in name else "transmissionTemp"
    if suggested == "engineOilTemperature" or re.search(r"\boil temp", name):
        other = re.search(r"clutch|centrifugal|axle|differential|transfer|brake|hydraulic|steering", name)
        return None if other or is_gearbox else "oilTemp"
    if "oil pressure" in name:
        if is_gearbox:
            raise Skip("Getriebe-Öldruck: kein passender Messwert in der App")
        return None if "absolute" in name else "oilPressure"
    if re.search(r"(rail|fuel) pressure", name):
        return "railPressure"
    if re.search(r"cat(alyst|alytic|\.)?\b.*temp", name):
        return "catalystTemp"
    if re.search(r"exhaust (gas )?temp|\begt\b", name):
        return "exhaustGasTemp2" if bank2 else "exhaustGasTemp1"
    return None


def decimal(value):
    """Zahl ohne Exponent, der Formel-Auswerter der App kennt keinen."""
    text = f"{value:.12f}".rstrip("0").rstrip(".")
    if value != 0 and abs(float(text or 0) - value) > abs(value) * 1e-6:
        raise Skip("Skalierung zu klein für die App-Formel")
    return text or "0"


def request_of(command):
    """Abfrage und Header eines OBDb-Befehls, nur lesend und mit 11-Bit-CAN."""
    cmd = command.get("cmd")
    if not isinstance(cmd, dict) or len(cmd) != 1:
        raise Skip("Unbekannte Befehlsform")
    mode, pid = next(iter(cmd.items()))
    if mode not in ("21", "22"):
        raise Skip("Kein lesender Herstellerdienst (21/22)")
    request = (mode + str(pid)).upper()
    if not re.fullmatch(r"(?:[0-9A-F]{2}){2,6}", request):
        raise Skip("Unbekannte Befehlsform")
    if command.get("din"):
        raise Skip("Braucht eine Diagnose-Sitzung (kein reiner Lesebefehl)")
    if command.get("pri") or command.get("tst") or command.get("proto"):
        raise Skip("29-Bit- oder Sonder-Header")

    header = str(command.get("hdr", "")).upper()
    response = str(command.get("rax", "")).upper() or None
    address = str(command.get("eax", "")).upper() or None
    if not re.fullmatch(r"[0-7][0-9A-F]{2}", header):
        raise Skip("29-Bit- oder Sonder-Header")
    if response is not None and not re.fullmatch(r"[0-7][0-9A-F]{2}", response):
        raise Skip("29-Bit- oder Sonder-Header")
    if address is not None and (not re.fullmatch(r"[0-9A-F]{2}", address) or response is None):
        raise Skip("Erweiterte Adresse ohne gültige Antwortadresse")
    return request, header, response, address


def conversions(metric, signal, command, evidence):
    """Alle Formeln eines Signals als Paare (Zusatzpunkte, Vorlage), meist genau eine.

    OBDb gibt manche Kelvin-Werte als °C ohne Umrechnung aus. Solche Rohwerte sind
    vorzeichenlos und haben keinen Versatz, sonst ließe sich kein Frost darstellen.
    """
    fmt = signal.get("fmt", {})
    scale, summand = scaling_of(signal)
    suspicious = (
        UNITS[metric] is TEMPERATURE and unit_of(signal) == "celsius" and summand == 0
        and not fmt.get("sign") and fmt.get("len") == 16
    )
    if not suspicious:
        return [(0, convert(metric, signal, command, evidence))]
    is_kelvin = evidence.has_kelvin_twin(metric, signal, command)
    if RANGES[metric][1] > 200:
        # Bei Abgas- und Filterwerten wäre ein falscher Wert plausibel, also nur mit Beleg.
        if is_kelvin:
            return [(0, convert(metric, signal, command, evidence, is_kelvin=True))]
        if is_close(scale, 0.1):
            raise Skip("Temperatur: Kelvin oder °C unklar")
        return [(0, convert(metric, signal, command, evidence))]
    # Öltemperaturen enden bei 200, dort passt immer nur eine der beiden Lesarten.
    result = [(0, convert(metric, signal, command, evidence))]
    if is_kelvin:
        result.append((1, convert(metric, signal, command, evidence, is_kelvin=True)))
    return result


def convert(metric, signal, command, evidence, is_kelvin=False):
    """Formel in App-Schreibweise (Bytes A…Z) samt Einheit und gültigem Bereich."""
    fmt = signal.get("fmt", {})
    unit = unit_of(signal)
    name = str(signal.get("name", "")).lower()

    bix = fmt.get("bix", 0)
    length = fmt.get("len")
    if not isinstance(bix, int) or not isinstance(length, int) or bix % 8 or length not in (8, 16, 24, 32):
        raise Skip("Bit-Feld nicht darstellbar")
    first, count = bix // 8, length // 8
    if first < 0 or first + count > len(BYTE_NAMES):
        raise Skip("Hinter Byte Z, nicht darstellbar")
    if "map" in fmt:
        raise Skip("Aufzählung statt Zahlenwert")
    if unit not in UNITS[metric] and unit in NO_UNIT:
        unit = evidence.missing_unit(metric, signal, command) or unit
    if unit not in UNITS[metric]:
        label = "in OBDb nicht angegeben" if unit in NO_UNIT else fmt["unit"]
        raise Skip(f"Einheit passt nicht ({label} statt {APP_UNITS[metric] or 'Zähler'})")

    try:
        multiplier = float(fmt.get("mul", 1))
        divisor = float(fmt.get("div", 1))
        summand = float(fmt.get("add", 0))
        maximum = float(fmt["max"])
        minimum = float(fmt.get("min", 0))
    except (KeyError, TypeError, ValueError):
        raise Skip("Unvollständige Formel")
    if divisor == 0 or multiplier == 0:
        raise Skip("Unvollständige Formel")
    if UNITS[metric] is TEMPERATURE:
        if is_kelvin_offset(summand) and unit in ("celsius", "kelvin"):
            # Gerundete Versätze wie -273,1 vereinheitlichen.
            unit, summand = "celsius", KELVIN_OFFSET
        elif is_kelvin:
            unit = "kelvin"

    factor, offset = UNITS[metric][unit]
    signed = bool(fmt.get("sign"))

    if metric in ("lambdaActual1", "lambdaActual2"):
        if re.search(r"air.?fuel ratio|\bafr\b", name) and maximum > 5:
            factor = 1 / 14.7
        elif maximum > 20:
            raise Skip("Lambda-Skalierung unklar")

    low, high = sorted((minimum * factor + offset, maximum * factor + offset))
    for key in ("nullmin", "nullmax"):
        if isinstance(fmt.get(key), (int, float)):
            bound = fmt[key] * factor + offset
            if key == "nullmin":
                low = max(low, bound)
            else:
                high = min(high, bound)

    absolute = False
    if metric == "boost":
        if signal.get("suggestedMetric") == "absoluteBoostPressure" or "absolute" in name:
            absolute = True
        elif str(fmt.get("unit", "")).lower() == "bara":
            absolute = True
        elif "relative" in name or "gauge" in name or minimum < 0 or str(fmt.get("unit", "")).lower() == "barg":
            absolute = False
        elif high >= 2.5:
            absolute = True
        else:
            raise Skip("Ladedruck: absolut oder relativ unklar")
        allowed = (0.3, 5) if absolute else (-1, 3.5)
    else:
        allowed = RANGES[metric]
    if metric == "railPressure" and "rail" not in name and (high <= 50 or re.search(r"\blow\b", name)):
        raise Skip("Niederdruck-Kraftstoffpumpe statt Raildruck")

    low, high = max(low, allowed[0]), min(high, allowed[1])
    if not low < high:
        raise Skip("Wertebereich passt nicht zum Messwert")

    letters = list(BYTE_NAMES[first:first + count])
    if fmt.get("blsb"):
        letters.reverse()
    if count == 1:
        raw = letters[0]
    else:
        terms = [f"{256 ** (count - 1 - i)}*{letter}" if i < count - 1 else letter
                 for i, letter in enumerate(letters)]
        raw = "(" + "+".join(terms) + ")"

    formula = raw
    if multiplier != 1:
        formula += f"*{decimal(multiplier)}" if multiplier > 0 else f"*({decimal(multiplier)})"
    if divisor != 1:
        formula += f"/{decimal(divisor)}" if divisor > 0 else f"/({decimal(divisor)})"
    if summand:
        formula += ("+" if summand > 0 else "-") + decimal(abs(summand))
    if factor != 1:
        formula = f"({formula})*{decimal(factor)}"
    if offset:
        formula += ("+" if offset > 0 else "-") + decimal(abs(offset))

    result = {
        "formula": formula,
        "unit": APP_UNITS[metric],
        "bytes": first + count,
        "min": round(low, 4),
        "max": round(high, 4),
    }
    if signed:
        # Vorzeichen sitzt im höchstwertigen Byte.
        result["signedByte"] = BYTE_NAMES.index(letters[0])
    if absolute:
        result["absolutePressure"] = True
    return result


def years_of(command, file_years):
    """Modelljahre nur, wenn Anfang und Ende bekannt sind."""
    filters = command.get("filter")
    if isinstance(filters, dict):
        start, end = filters.get("from"), filters.get("to")
        if isinstance(start, int) and isinstance(end, int) and not filters.get("years"):
            return (min(start, end), max(start, end))
        return None
    return file_years


def templates_of_repo(signalsets, stats, evidence):
    """Alle übernehmbaren Vorlagen eines Repositorys, beste Kandidaten zuerst."""
    found = {}
    for file_name, data in signalsets:
        span = re.fullmatch(r"(\d{4})-(\d{4})\.json", file_name)
        file_years = (int(span[1]), int(span[2])) if span else None
        for command in data.get("commands", []):
            for signal in command.get("signals", []):
                try:
                    metric = classify(signal, command)
                    if metric is None:
                        stats["irrelevant"] += 1
                        continue
                    request, header, response, address = request_of(command)
                    entry = {"metric": metric, "command": request, "canHeader": header}
                    if response:
                        entry["responseHeader"] = response
                    if address:
                        entry["extendedAddress"] = address
                    variants = conversions(metric, signal, command, evidence)
                except Skip as reason:
                    key = str(reason)
                    stats["skipped"][key] += 1
                    examples = stats["examples"][key]
                    name = str(signal.get("name", "?"))
                    if len(examples) < 3 and name not in examples:
                        examples.append(name)
                    continue
                entry["name"] = " ".join(str(signal.get("name", metric)).split())[:80]
                lowered = entry["name"].lower()
                score = (
                    2 * ("cylinder" in lowered)
                    + bool(re.search(r"model|calculat|variant|alternat|sensor 2| 2$", lowered))
                    + bool(command.get("dbg"))
                )
                years = years_of(command, file_years)
                for extra_score, converted in variants:
                    candidate = {**entry, **converted}
                    identity = tuple(candidate.get(k) for k in (
                        "metric", "command", "canHeader", "responseHeader", "extendedAddress",
                        "formula", "signedByte", "absolutePressure"))
                    is_extra = converted["bytes"] > 5 or (
                        unit_of(signal) in NO_UNIT and unit_of(signal) not in UNITS[metric])
                    if identity in found:
                        found[identity]["years"] = merge_years(found[identity]["years"], years)
                        found[identity]["is_extra"] &= is_extra
                    else:
                        found[identity] = {
                            "entry": candidate, "score": score + extra_score, "years": years, "is_extra": is_extra,
                        }

    per_metric = collections.defaultdict(list)
    for identity, item in sorted(found.items(), key=lambda pair: (pair[1]["score"], str(pair[0]))):
        per_metric[item["entry"]["metric"], item["is_extra"]].append((identity, item))
    result = []
    for items in per_metric.values():
        dropped = len(items) - CANDIDATE_LIMIT
        if dropped > 0:
            stats["skipped"][f"Mehr als {CANDIDATE_LIMIT} Kandidaten je Modell und Messwert"] += dropped
        result += items[:CANDIDATE_LIMIT]
    return result


def merge_years(first, second):
    """Ohne Angabe auf einer Seite gilt keine Einschränkung."""
    if first is None or second is None:
        return None
    return (min(first[0], second[0]), max(first[1], second[1]))


def open_url(url, token=None):
    headers = {"User-Agent": "obdb-sync", "Accept": "application/vnd.github+json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    for attempt in range(4):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=60) as reply:
                return reply.read()
        except urllib.error.HTTPError as error:
            if error.code == 404 or attempt == 3:
                raise
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            if attempt == 3:
                raise
        time.sleep(2 ** (attempt + 1))
    raise RuntimeError("unreachable")


class GitHubSource:
    def __init__(self, token):
        self.token = token

    def repositories(self):
        result, page = {}, 1
        while True:
            url = f"https://api.github.com/orgs/{ORG}/repos?per_page=100&page={page}&type=public"
            batch = json.loads(open_url(url, self.token))
            for repo in batch:
                result[repo["name"]] = repo.get("default_branch", "main")
            if len(batch) < 100:
                return result
            page += 1

    def signalsets(self, name, branch):
        repo = urllib.parse.quote(name)
        ref = urllib.parse.quote(branch)
        url = f"https://api.github.com/repos/{ORG}/{repo}/contents/signalsets/v3?ref={ref}"
        try:
            listing = json.loads(open_url(url, self.token))
        except urllib.error.HTTPError as error:
            if error.code == 404:
                return []
            raise
        files = sorted(
            item["name"] for item in listing
            if re.fullmatch(r"default\.json|\d{4}-\d{4}\.json", item["name"])
        )
        raw = f"https://raw.githubusercontent.com/{ORG}/{repo}/{ref}/signalsets/v3/"
        return [(file, open_url(raw + file)) for file in files]


class LocalSource:
    def __init__(self, folder):
        self.folder = Path(folder)

    def repositories(self):
        return {path.name: "main" for path in self.folder.iterdir() if (path / "signalsets").is_dir()}

    def signalsets(self, name, branch):
        folder = self.folder / name / "signalsets" / "v3"
        return [(path.name, path.read_bytes()) for path in sorted(folder.glob("*.json"))]


def parse_brands(text):
    brands = []
    for part in text.split(","):
        name = part.strip()
        if not name:
            continue
        slug = name.lower().replace(" ", "-")
        slug = BRAND_ALIASES.get(slug, slug)
        if not re.fullmatch(r"[a-z0-9\-]+", slug):
            sys.exit(f"Ungültiger Markenname: {name}")
        if slug not in brands:
            brands.append(slug)
    return brands


def repos_of_brand(brand, repositories):
    """Marken-Repository (Modell ``None``) und alle Einzelmodelle, ohne reine Elektroautos."""
    prefixes = REPO_PREFIXES.get(brand, [brand])
    selected, electric = [], []
    for name in sorted(repositories, key=str.lower):
        lowered = name.lower()
        for prefix in prefixes:
            if lowered == prefix:
                selected.append((name, None))
                break
            if lowered.startswith(prefix + "-"):
                model = name[len(prefix) + 1:]
                pattern = ELECTRIC_MODELS.get(brand)
                if pattern and re.fullmatch(pattern, model.lower()):
                    electric.append(name)
                else:
                    selected.append((name, model))
                break
    return selected, electric


def load_brand(brand, source, repositories):
    """Lädt alle Repositories einer Marke: ``(Statistik, [(Modell, Dateien)])``."""
    stats = {
        "irrelevant": 0, "skipped": collections.Counter(), "examples": collections.defaultdict(list),
        "repos": 0, "failed": [], "empty": 0,
    }
    selected, stats["electric"] = repos_of_brand(brand, repositories)
    loaded = []
    for name, model in selected:
        try:
            loaded.append((name, model, [
                (file, json.loads(raw.decode("utf-8-sig")))
                for file, raw in source.signalsets(name, repositories[name])
            ]))
        except Exception as error:  # Ein kaputtes Repository stoppt nicht den ganzen Lauf.
            print(f"::warning::{name}: {error}")
            stats["failed"].append(name)
    return stats, loaded


def collect_evidence(brands):
    evidence = Evidence()
    for _, loaded in brands:
        for name, _, signalsets in loaded:
            try:
                for _, data in signalsets:
                    for command in data.get("commands", []):
                        for signal in command.get("signals", []):
                            evidence.add(signal, command)
            except Exception as error:  # Wird beim Umrechnen als Fehler gezählt.
                print(f"::warning::{name}: {error}")
    return evidence


def sync_brand(stats, loaded, evidence):
    merged = {}
    for name, model, signalsets in loaded:
        try:
            items = templates_of_repo(signalsets, stats, evidence)
        except Exception as error:
            print(f"::warning::{name}: {error}")
            stats["failed"].append(name)
            continue
        stats["repos"] += 1
        stats["empty"] += not items
        for identity, item in items:
            target = merged.setdefault(identity, {
                "entry": item["entry"], "score": item["score"], "years": item["years"],
                "models": set(), "fallback": False,
            })
            target["years"] = merge_years(target["years"], item["years"])
            if model is None:
                target["fallback"] = True
            else:
                target["models"].add(model)

    templates = []
    for identity, item in sorted(merged.items(), key=lambda pair: (
            pair[1]["entry"]["metric"], pair[1]["score"], str(pair[0]))):
        entry = dict(item["entry"])
        entry["id"] = hashlib.sha1(json.dumps(identity).encode()).hexdigest()[:12]
        if not item["fallback"]:
            entry["models"] = sorted(item["models"])
        if item["years"]:
            entry["yearFrom"], entry["yearTo"] = item["years"]
        templates.append(entry)
    return templates, stats


def report_section(brand, templates, stats):
    lines = [f"## {brand}", ""]
    lines.append(
        f"Repositories gelesen: {stats['repos']} (ohne übernehmbare Signale: {stats['empty']}), "
        f"als Elektroauto ausgelassen: {len(stats['electric'])}, fehlgeschlagen: {len(stats['failed'])}."
    )
    lines.append(f"Vorlagen nach Zusammenfassen gleicher Abfragen: {len(templates)}.")
    lines.append("")
    if templates:
        counts = collections.Counter(CATEGORIES[entry["metric"]] for entry in templates)
        lines += ["| Kategorie | übernommen |", "| --- | ---: |"]
        lines += [f"| {category} | {count} |" for category, count in sorted(counts.items())]
        lines.append("")
    if stats["skipped"]:
        lines += ["| übersprungen, weil | Anzahl | Beispiele |", "| --- | ---: | --- |"]
        for reason, count in sorted(stats["skipped"].items(), key=lambda pair: (-pair[1], pair[0])):
            examples = "; ".join(stats["examples"].get(reason, [])).replace("|", "/")
            lines.append(f"| {reason} | {count} | {examples} |")
        lines.append("")
    lines.append(f"Nicht gesuchte Signale: {stats['irrelevant']}.")
    if stats["failed"]:
        lines.append(f"Fehlgeschlagen: {', '.join(stats['failed'])}.")
    lines.append("")
    return lines


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--brands", default=DEFAULT_BRANDS)
    parser.add_argument("--out", default="BoostMonitor/Resources/OBDb")
    parser.add_argument("--local", help="Ordner mit geklonten OBDb-Repositories statt GitHub")
    args = parser.parse_args()

    brands = parse_brands(args.brands or DEFAULT_BRANDS)
    source = LocalSource(args.local) if args.local else GitHubSource(os.environ.get("GITHUB_TOKEN"))
    repositories = source.repositories()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    report = [
        "# OBDb-Sync", "",
        "Quelle: [OBDb](https://github.com/OBDb), Lizenz CC BY-SA 4.0. OBDb bittet darum, sich vor dem "
        "Veröffentlichen eines Produkts mit diesen Daten unter obdb@clutch.engineering zu melden.", "",
        "Alle Vorlagen sind ungeprüfte Community-Codes. Die Suche in der App übernimmt nur, was das "
        "eigene Auto plausibel beantwortet.", "",
    ]
    total, failed = 0, 0
    everything = [load_brand(brand, source, repositories) for brand in brands]
    evidence = collect_evidence(everything)
    for brand, (stats, loaded) in zip(brands, everything):
        templates, stats = sync_brand(stats, loaded, evidence)
        report += report_section(brand, templates, stats)
        failed += len(stats["failed"])
        total += len(templates)
        print(f"{brand}: {stats['repos']} Repositories, {len(templates)} Vorlagen")

        path = out / f"{brand}.json"
        if stats["failed"]:
            # Lieber den alten Stand behalten als eine lückenhafte Datei schreiben.
            print(f"::warning::{brand}: unvollständig, {path.name} bleibt unverändert")
            report += [f"**{brand}.json wurde wegen der Fehler nicht geändert.**", ""]
            continue
        if not templates:
            path.unlink(missing_ok=True)
            continue
        entries = ",\n".join("    " + json.dumps(entry, ensure_ascii=False, sort_keys=True) for entry in templates)
        path.write_text(
            "{\n"
            f'  "schema": 1,\n  "brand": {json.dumps(brand)},\n'
            '  "source": "OBDb (CC BY-SA 4.0), https://github.com/OBDb",\n'
            f'  "templates": [\n{entries}\n  ]\n'
            "}\n",
            encoding="utf-8",
        )

    (out / "report.md").write_text("\n".join(report), encoding="utf-8")
    if total == 0 and failed:
        sys.exit("Kein Repository ließ sich lesen.")


if __name__ == "__main__":
    main()
