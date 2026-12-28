# OBDb-Sync

Quelle: [OBDb](https://github.com/OBDb), Lizenz CC BY-SA 4.0. OBDb bittet darum, sich vor dem Veröffentlichen eines Produkts mit diesen Daten unter obdb@clutch.engineering zu melden.

Alle Vorlagen sind ungeprüfte Community-Codes. Die Suche in der App übernimmt nur, was das eigene Auto plausibel beantwortet.

## audi

Repositories gelesen: 28 (ohne übernehmbare Signale: 3), als Elektroauto ausgelassen: 6, fehlgeschlagen: 0.
Vorlagen nach Zusammenfassen gleicher Abfragen: 100.

| Kategorie | übernommen |
| --- | ---: |
| Getriebeöl-Temperatur | 9 |
| Kat-/Abgastemperatur | 25 |
| Klopfen/Zündung | 13 |
| Ladedruck | 3 |
| Lambda/AFR | 1 |
| Motoröl-Temperatur | 14 |
| Partikelfilter | 16 |
| Rail-/Kraftstoffdruck | 2 |
| Zündaussetzer | 12 |
| Öldruck | 5 |

| übersprungen, weil | Anzahl | Beispiele |
| --- | ---: | --- |
| Mehr als 4 Kandidaten je Modell und Messwert | 437 |  |
| 29-Bit- oder Sonder-Header | 101 | Transmission fluid temperature, calculated; Ignition timing angle retard, cylinder 1; Ignition timing angle retard, cylinder 2 |
| Braucht eine Diagnose-Sitzung (kein reiner Lesebefehl) | 94 | Oil temperature; Diesel particulate filter differential pressure variant 2; Soot mass measured |
| Gang: wird in der App berechnet | 93 | Current gear; Gear engaged; Engaged gear |
| Einheit passt nicht (unbekannt statt bar) | 92 | Charge air pressure, actual value; Boost pressure, actual; High pressure fuel pressure actual |
| Einheit passt nicht (newtonMeters statt %) | 54 | Driver torque requested #1; Driver torque requested #2; Driver demand torque |
| Partikelfilter-Asche: kein passender Messwert in der App | 43 | Diesel particulate filter oil ash volume; Gasoline particulate filter oil ash load calculated; Diesel particulate filter oil ash volume, bank 2 |
| Einheit passt nicht (unbekannt statt g) | 35 | Soot mass calculated; Diesel particulate filter soot mass, calculated; Diesel particulate filter soot mass measured, bank 2 |
| Niederdruck-Kraftstoffpumpe statt Raildruck | 31 | Low fuel pressure, actual; Fuel pressure, low actual |
| Einheit passt nicht (unbekannt statt °C) | 23 | Engine oil temperature; Correction factor of oil temperature for engine protection |
| Getriebe-Öldruck: kein passender Messwert in der App | 21 | Oil pressure actual; Oil pressure actual current |
| Einheit passt nicht (percent statt bar) | 18 | Charge air pressure |
| Einheit passt nicht (newtonMeters statt °) | 15 | Ignition angle current cylinder |
| Einheit passt nicht (unbekannt statt hPa) | 6 | Particulate filter differential pressure, filtered; Diesel particulate filter differential pressure; Diesel particulate filter differential pressure variant 2 |
| Einheit passt nicht (unbekannt statt min) | 6 | Diesel particulate filter time since last regeneration, h, bank 1; Diesel particulate filter time since last regeneration, h, bank 2 |
| Einheit passt nicht (celsius statt hPa) | 1 | Diesel particulate filter differential pressure sensor temperature |

Nicht gesuchte Signale: 21099.

## bmw

Repositories gelesen: 40 (ohne übernehmbare Signale: 12), als Elektroauto ausgelassen: 9, fehlgeschlagen: 0.
Vorlagen nach Zusammenfassen gleicher Abfragen: 73.

| Kategorie | übernommen |
| --- | ---: |
| Getriebeöl-Temperatur | 6 |
| Kat-/Abgastemperatur | 8 |
| Klopfen/Zündung | 9 |
| Ladedruck | 5 |
| Lambda/AFR | 7 |
| Motoröl-Temperatur | 14 |
| Partikelfilter | 9 |
| Rail-/Kraftstoffdruck | 6 |
| Zündaussetzer | 7 |
| Öldruck | 2 |

| übersprungen, weil | Anzahl | Beispiele |
| --- | ---: | --- |
| Mehr als 4 Kandidaten je Modell und Messwert | 478 |  |
| Partikelfilter-Asche: kein passender Messwert in der App | 80 | Estimated distance until the gasoline particulate filter is full of ash; Adapted ash mass in the gasoline particulate filter, bank 1; Adapted ash mass in the gasoline particulate filter, bank 2 |
| Einheit passt nicht (newtonMeters statt %) | 79 | Actual transmission input torque, combustion engine; Clutch motor torque actual value; Front axle, actual torque |
| Einheit passt nicht (unbekannt statt g) | 78 | Soot mass in the gasoline particulate filter, bank 1; Soot mass in the gasoline particulate filter, bank 2; Estimated soot loading factor |
| Einheit passt nicht (percent statt °C) | 69 | Engine oil temperature greater than 150 degrees; Transmission oil temperature less than 80 degrees; Transmission oil temperature greater than 129 degrees |
| Gang: wird in der App berechnet | 26 | Current gear; Gear |
| Niederdruck-Kraftstoffpumpe statt Raildruck | 25 | Low side fuel pressure |
| Einheit passt nicht (unbekannt statt bar) | 24 | Actual operating mode, oil pressure control; Oil pressure control operating mode |
| Einheit passt nicht (unbekannt statt °C) | 19 | Oil temperature valid; Particulate filter temperature, bank 1; Particulate filter temperature, bank 2 |
| Hinter Byte E, nicht darstellbar | 7 | Lambda 1, excess air ratio |
| Erweiterte Adresse ohne gültige Antwortadresse | 2 | Transmission fluid temperature; Front axle, actual torque |

Nicht gesuchte Signale: 17087.

## mercedes-benz

Repositories gelesen: 36 (ohne übernehmbare Signale: 13), als Elektroauto ausgelassen: 6, fehlgeschlagen: 0.
Vorlagen nach Zusammenfassen gleicher Abfragen: 15.

| Kategorie | übernommen |
| --- | ---: |
| Getriebeöl-Temperatur | 1 |
| Kat-/Abgastemperatur | 3 |
| Ladedruck | 1 |
| Motoröl-Temperatur | 4 |
| Partikelfilter | 3 |
| Rail-/Kraftstoffdruck | 3 |

| übersprungen, weil | Anzahl | Beispiele |
| --- | ---: | --- |
| Hinter Byte E, nicht darstellbar | 103 | Boost pressure; Diesel particulate filter differential pressure; Transmission fluid temperature, variant 1 |
| Gang: wird in der App berechnet | 22 | Current gear |

Nicht gesuchte Signale: 439.

## volkswagen

Repositories gelesen: 39 (ohne übernehmbare Signale: 12), als Elektroauto ausgelassen: 7, fehlgeschlagen: 0.
Vorlagen nach Zusammenfassen gleicher Abfragen: 101.

| Kategorie | übernommen |
| --- | ---: |
| Getriebeöl-Temperatur | 9 |
| Kat-/Abgastemperatur | 24 |
| Klopfen/Zündung | 11 |
| Ladedruck | 3 |
| Lambda/AFR | 1 |
| Motoröl-Temperatur | 17 |
| Partikelfilter | 16 |
| Rail-/Kraftstoffdruck | 2 |
| Zündaussetzer | 14 |
| Öldruck | 4 |

| übersprungen, weil | Anzahl | Beispiele |
| --- | ---: | --- |
| Mehr als 4 Kandidaten je Modell und Messwert | 417 |  |
| 29-Bit- oder Sonder-Header | 133 | Ignition timing angle retard, cylinder 4; Rear cat converter temperature, main catalytic converter model value; Exhaust gas temperature before the front catalytic converter, model value |
| Einheit passt nicht (unbekannt statt bar) | 108 | Charge air pressure, actual value; Boost pressure, actual; High pressure fuel pressure actual |
| Gang: wird in der App berechnet | 96 | Current gear; Gear engaged; Engaged gear |
| Braucht eine Diagnose-Sitzung (kein reiner Lesebefehl) | 90 | Oil temperature; Particulate filter surface temperature; Diesel particulate filter surface temperature |
| Einheit passt nicht (newtonMeters statt %) | 61 | Driver torque requested #1; Driver torque requested #2; Driver demand torque |
| Partikelfilter-Asche: kein passender Messwert in der App | 61 | Gasoline particulate filter oil ash load calculated; Diesel particulate filter oil ash volume; Diesel particulate filter oil ash volume, bank 2 |
| Einheit passt nicht (unbekannt statt g) | 36 | Soot mass calculated; Diesel particulate filter soot mass, calculated; Diesel particulate filter soot mass measured, bank 2 |
| Niederdruck-Kraftstoffpumpe statt Raildruck | 36 | Low fuel pressure, actual; Fuel pressure, low actual |
| Getriebe-Öldruck: kein passender Messwert in der App | 32 | Oil pressure actual; Oil pressure actual current |
| Einheit passt nicht (unbekannt statt °C) | 23 | Engine oil temperature; Correction factor of oil temperature for engine protection |
| Einheit passt nicht (percent statt bar) | 15 | Charge air pressure |
| Einheit passt nicht (newtonMeters statt °) | 11 | Ignition angle current cylinder |
| Einheit passt nicht (unbekannt statt hPa) | 11 | Particulate filter differential pressure, filtered; Diesel particulate filter differential pressure |
| Einheit passt nicht (celsius statt hPa) | 6 | Diesel particulate filter differential pressure sensor temperature |
| Einheit passt nicht (unbekannt statt min) | 2 | Diesel particulate filter time since last regeneration, h, bank 1; Diesel particulate filter time since last regeneration, h, bank 2 |

Nicht gesuchte Signale: 21893.

## skoda

Repositories gelesen: 10 (ohne übernehmbare Signale: 7), als Elektroauto ausgelassen: 3, fehlgeschlagen: 0.
Vorlagen nach Zusammenfassen gleicher Abfragen: 55.

| Kategorie | übernommen |
| --- | ---: |
| Getriebeöl-Temperatur | 4 |
| Kat-/Abgastemperatur | 13 |
| Klopfen/Zündung | 5 |
| Ladedruck | 3 |
| Lambda/AFR | 1 |
| Motoröl-Temperatur | 7 |
| Partikelfilter | 11 |
| Rail-/Kraftstoffdruck | 2 |
| Zündaussetzer | 5 |
| Öldruck | 4 |

| übersprungen, weil | Anzahl | Beispiele |
| --- | ---: | --- |
| Mehr als 4 Kandidaten je Modell und Messwert | 84 |  |
| 29-Bit- oder Sonder-Header | 30 | Ignition timing angle retard, cylinder 4; Rear cat converter temperature, main catalytic converter model value; Exhaust gas temperature before the front catalytic converter, model value |
| Braucht eine Diagnose-Sitzung (kein reiner Lesebefehl) | 25 | Oil temperature; Particulate filter surface temperature; Diesel particulate filter surface temperature |
| Gang: wird in der App berechnet | 14 | Current gear; Gear engaged; Engaged gear |
| Einheit passt nicht (unbekannt statt bar) | 13 | Charge air pressure, actual value; Boost pressure, actual; High pressure fuel pressure actual |
| Einheit passt nicht (unbekannt statt g) | 12 | Diesel particulate filter soot mass measured, bank 2; Diesel particulate filter soot mass calculated, bank 2; Diesel particulate filter soot mass calculated, bank 1 |
| Partikelfilter-Asche: kein passender Messwert in der App | 12 | Gasoline particulate filter oil ash load calculated; Diesel particulate filter oil ash volume; Diesel particulate filter oil ash volume, bank 2 |
| Einheit passt nicht (newtonMeters statt %) | 8 | Driver torque requested #1; Driver torque requested #2; Driver demand torque |
| Einheit passt nicht (unbekannt statt °C) | 4 | Engine oil temperature; Correction factor of oil temperature for engine protection |
| Niederdruck-Kraftstoffpumpe statt Raildruck | 4 | Low fuel pressure, actual; Fuel pressure, low actual |
| Einheit passt nicht (percent statt bar) | 2 | Charge air pressure |
| Einheit passt nicht (unbekannt statt hPa) | 2 | Particulate filter differential pressure, filtered; Diesel particulate filter differential pressure |
| Einheit passt nicht (unbekannt statt min) | 2 | Diesel particulate filter time since last regeneration, h, bank 1; Diesel particulate filter time since last regeneration, h, bank 2 |
| Getriebe-Öldruck: kein passender Messwert in der App | 2 | Oil pressure actual; Oil pressure actual current |
| Einheit passt nicht (celsius statt hPa) | 1 | Diesel particulate filter differential pressure sensor temperature |
| Einheit passt nicht (newtonMeters statt °) | 1 | Ignition angle current cylinder |

Nicht gesuchte Signale: 3893.

## seat

Repositories gelesen: 10 (ohne übernehmbare Signale: 2), als Elektroauto ausgelassen: 1, fehlgeschlagen: 0.
Vorlagen nach Zusammenfassen gleicher Abfragen: 80.

| Kategorie | übernommen |
| --- | ---: |
| Getriebeöl-Temperatur | 7 |
| Kat-/Abgastemperatur | 19 |
| Klopfen/Zündung | 10 |
| Ladedruck | 3 |
| Lambda/AFR | 1 |
| Motoröl-Temperatur | 11 |
| Partikelfilter | 15 |
| Rail-/Kraftstoffdruck | 2 |
| Zündaussetzer | 8 |
| Öldruck | 4 |

| übersprungen, weil | Anzahl | Beispiele |
| --- | ---: | --- |
| Mehr als 4 Kandidaten je Modell und Messwert | 146 |  |
| 29-Bit- oder Sonder-Header | 80 | Ignition timing angle retard, cylinder 4; Rear cat converter temperature, main catalytic converter model value; Exhaust gas temperature before the front catalytic converter, model value |
| Braucht eine Diagnose-Sitzung (kein reiner Lesebefehl) | 43 | Oil temperature; Diesel particulate filter surface temperature; Charge air pressure, actual value |
| Gang: wird in der App berechnet | 36 | Current gear; Gear engaged; Engaged gear |
| Partikelfilter-Asche: kein passender Messwert in der App | 33 | Gasoline particulate filter oil ash load calculated; Diesel particulate filter oil ash volume; Diesel particulate filter oil ash volume, bank 2 |
| Einheit passt nicht (unbekannt statt bar) | 31 | Charge air pressure, actual value; Boost pressure, actual; High pressure fuel pressure actual |
| Einheit passt nicht (newtonMeters statt %) | 20 | Driver torque requested #1; Driver torque requested #2; Driver demand torque |
| Einheit passt nicht (unbekannt statt g) | 20 | Soot mass calculated; Diesel particulate filter soot mass, calculated; Diesel particulate filter soot mass measured, bank 2 |
| Getriebe-Öldruck: kein passender Messwert in der App | 11 | Oil pressure actual; Oil pressure actual current |
| Niederdruck-Kraftstoffpumpe statt Raildruck | 10 | Low fuel pressure, actual; Fuel pressure, low actual |
| Einheit passt nicht (unbekannt statt hPa) | 8 | Particulate filter differential pressure, filtered; Diesel particulate filter differential pressure |
| Einheit passt nicht (percent statt bar) | 6 | Charge air pressure |
| Einheit passt nicht (newtonMeters statt °) | 5 | Ignition angle current cylinder |
| Einheit passt nicht (unbekannt statt °C) | 5 | Engine oil temperature; Correction factor of oil temperature for engine protection |
| Einheit passt nicht (celsius statt hPa) | 3 | Diesel particulate filter differential pressure sensor temperature |
| Einheit passt nicht (unbekannt statt min) | 2 | Diesel particulate filter time since last regeneration, h, bank 1; Diesel particulate filter time since last regeneration, h, bank 2 |

Nicht gesuchte Signale: 7998.

## porsche

Repositories gelesen: 9 (ohne übernehmbare Signale: 2), als Elektroauto ausgelassen: 2, fehlgeschlagen: 0.
Vorlagen nach Zusammenfassen gleicher Abfragen: 71.

| Kategorie | übernommen |
| --- | ---: |
| Getriebeöl-Temperatur | 6 |
| Kat-/Abgastemperatur | 17 |
| Klopfen/Zündung | 9 |
| Ladedruck | 3 |
| Lambda/AFR | 1 |
| Motoröl-Temperatur | 9 |
| Partikelfilter | 10 |
| Rail-/Kraftstoffdruck | 2 |
| Zündaussetzer | 9 |
| Öldruck | 5 |

| übersprungen, weil | Anzahl | Beispiele |
| --- | ---: | --- |
| Mehr als 4 Kandidaten je Modell und Messwert | 145 |  |
| 29-Bit- oder Sonder-Header | 39 | Ignition timing angle retard, cylinder 4; Rear cat converter temperature, main catalytic converter model value; Exhaust gas temperature at probe before the front catalytic converter, model value |
| Einheit passt nicht (unbekannt statt bar) | 28 | Charge air pressure, actual value; Boost pressure, actual; High pressure fuel pressure actual |
| Gang: wird in der App berechnet | 18 | Current gear; Gear engaged; Engaged gear |
| Braucht eine Diagnose-Sitzung (kein reiner Lesebefehl) | 17 | Oil temperature; Diesel particulate filter surface temperature; Soot mass measured |
| Einheit passt nicht (newtonMeters statt %) | 12 | Driver torque requested #1; Driver torque requested #2; Driver demand torque |
| Einheit passt nicht (unbekannt statt g) | 11 | Diesel particulate filter soot mass measured, bank 2; Diesel particulate filter soot mass calculated, bank 2; Diesel particulate filter soot mass calculated, bank 1 |
| Partikelfilter-Asche: kein passender Messwert in der App | 10 | Gasoline particulate filter oil ash load calculated; Diesel particulate filter oil ash volume; Diesel particulate filter oil ash volume, bank 2 |
| Einheit passt nicht (unbekannt statt °C) | 9 | Engine oil temperature; Correction factor of oil temperature for engine protection |
| Niederdruck-Kraftstoffpumpe statt Raildruck | 9 | Low fuel pressure, actual; Fuel pressure, low actual |
| Einheit passt nicht (newtonMeters statt °) | 5 | Ignition angle current cylinder |
| Getriebe-Öldruck: kein passender Messwert in der App | 4 | Oil pressure actual; Oil pressure actual current |
| Einheit passt nicht (unbekannt statt hPa) | 3 | Particulate filter differential pressure, filtered; Diesel particulate filter differential pressure variant 2; Diesel particulate filter differential pressure |
| Einheit passt nicht (unbekannt statt min) | 2 | Diesel particulate filter time since last regeneration, h, bank 1; Diesel particulate filter time since last regeneration, h, bank 2 |
| Einheit passt nicht (celsius statt hPa) | 1 | Diesel particulate filter differential pressure sensor temperature |
| Einheit passt nicht (percent statt bar) | 1 | Charge air pressure |

Nicht gesuchte Signale: 6340.

## mini

Repositories gelesen: 7 (ohne übernehmbare Signale: 2), als Elektroauto ausgelassen: 1, fehlgeschlagen: 0.
Vorlagen nach Zusammenfassen gleicher Abfragen: 55.

| Kategorie | übernommen |
| --- | ---: |
| Getriebeöl-Temperatur | 4 |
| Kat-/Abgastemperatur | 6 |
| Klopfen/Zündung | 7 |
| Ladedruck | 5 |
| Lambda/AFR | 7 |
| Motoröl-Temperatur | 7 |
| Partikelfilter | 7 |
| Rail-/Kraftstoffdruck | 6 |
| Zündaussetzer | 4 |
| Öldruck | 2 |

| übersprungen, weil | Anzahl | Beispiele |
| --- | ---: | --- |
| Mehr als 4 Kandidaten je Modell und Messwert | 70 |  |
| Einheit passt nicht (newtonMeters statt %) | 21 | Actual transmission input torque, combustion engine; Clutch motor torque, actual value; Front axle, actual torque |
| Partikelfilter-Asche: kein passender Messwert in der App | 13 | Estimated distance until the gasoline particulate filter is full of ash; Adapted ash mass in the gasoline particulate filter, bank 1; Adapted ash mass in the gasoline particulate filter, bank 2 |
| Einheit passt nicht (unbekannt statt g) | 9 | Soot mass in the gasoline particulate filter, bank 1; Soot mass in the gasoline particulate filter, bank 2; Estimated soot loading factor |
| Gang: wird in der App berechnet | 6 | Current gear |
| Einheit passt nicht (unbekannt statt bar) | 5 | Actual operating mode, oil pressure control |
| Hinter Byte E, nicht darstellbar | 5 | Lambda 1, excess air ratio |
| Niederdruck-Kraftstoffpumpe statt Raildruck | 5 | Low side fuel pressure |
| Einheit passt nicht (percent statt °C) | 3 | Engine oil temperature greater than 150 degrees; Transmission oil temperature less than 80 degrees; Transmission oil temperature greater than 129 degrees |
| Einheit passt nicht (unbekannt statt °C) | 3 | Oil temperature valid; Particulate filter temperature, bank 1; Particulate filter temperature, bank 2 |

Nicht gesuchte Signale: 3351.
