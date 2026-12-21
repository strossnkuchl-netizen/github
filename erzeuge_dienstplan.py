"""Erzeugt die Excel-Arbeitsmappe "Dienstplan_Gastro.xlsx".

Aufruf:  python3 erzeuge_dienstplan.py
Benötigt: openpyxl (pip install openpyxl)

Die Mappe kommt ohne Makros aus. Alle Prüfungen (Arbeitszeitgesetz,
Qualifikation, Ruhetage, Abwesenheiten, Mindestbesetzung) laufen über
normale Excel-Formeln.
"""

import datetime as dt

from openpyxl import Workbook
from openpyxl.formatting.rule import FormulaRule
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter as L
from openpyxl.workbook.defined_name import DefinedName
from openpyxl.worksheet.datavalidation import DataValidation

AUSGABE = "Dienstplan_Gastro.xlsx"

BETRIEBE = ["Bistro", "Cocktailbar"]
BEREICHE = ["Bar", "Service", "Service Hilfe", "Theke"]
WOCHENTAGE = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
VERTRAEGE = ["Vollzeit", "Teilzeit", "Minijob", "Aushilfe", "Azubi", "Werkstudent"]
ABW_ARTEN = ["Urlaub", "Krank", "Wunschfrei", "Berufsschule", "Sonstiges"]

MA_ZEILEN = 40          # Anzahl Mitarbeiter-Plätze
SCHICHT_ZEILEN = 36     # Anzahl Schicht-Plätze (Zeile 5..40)
ABW_ZEILEN = 100
BEDARF_ZEILEN = 24

# ---------------------------------------------------------------- Stile
DUNKEL = PatternFill("solid", fgColor="1F3864")
MITTEL = PatternFill("solid", fgColor="D9E1F2")
EINGABE = PatternFill("solid", fgColor="FFF2CC")
GRAU = PatternFill("solid", fgColor="EDEDED")
WEISS_FETT = Font(bold=True, color="FFFFFF")
FETT = Font(bold=True)
TITEL = Font(bold=True, size=16, color="1F3864")
DUENN = Side(style="thin", color="BFBFBF")
RAHMEN = Border(left=DUENN, right=DUENN, top=DUENN, bottom=DUENN)
MITTE = Alignment(horizontal="center", vertical="center", wrap_text=True)

ROT = PatternFill("solid", fgColor="F8CBAD")
GRUEN = PatternFill("solid", fgColor="C6EFCE")
ORANGE = PatternFill("solid", fgColor="FCE4D6")
BLAU = PatternFill("solid", fgColor="DDEBF7")
BISTRO_F = PatternFill("solid", fgColor="E2EFDA")
COCKTAIL_F = PatternFill("solid", fgColor="E4DFEC")
ABW_F = PatternFill("solid", fgColor="D9D9D9")

wb = Workbook()


def name(n, ref):
    wb.defined_names[n] = DefinedName(n, attr_text=ref)


def kopf(ws, zeile, texte, start=1):
    for i, t in enumerate(texte):
        c = ws.cell(zeile, start + i, t)
        c.fill, c.font, c.alignment, c.border = DUNKEL, WEISS_FETT, MITTE, RAHMEN


def eingabe(ws, bereich):
    for row in ws[bereich]:
        for c in row:
            c.fill, c.border = EINGABE, RAHMEN


def liste(ws, formel, bereich):
    dv = DataValidation(type="list", formula1=formel, allow_blank=True)
    dv.error = "Bitte einen Wert aus der Liste wählen."
    dv.errorTitle = "Ungültiger Wert"
    ws.add_data_validation(dv)
    for teil in bereich.split():
        dv.add(teil)


# ======================================================== Anleitung
ws = wb.active
ws.title = "Anleitung"
ws.column_dimensions["A"].width = 3
ws.column_dimensions["B"].width = 110
ws["B2"] = "Dienstplan Gastronomie: Bistro & Cocktailbar"
ws["B2"].font = TITEL
anleitung = [
    ("So funktioniert's", True),
    ("Gelbe Zellen sind Eingabefelder. Alle anderen Zellen rechnen automatisch.", False),
    ("", False),
    ("1. Einstellungen", True),
    ("Öffnungstage je Betrieb (x = geöffnet) und gesetzliche Grenzwerte (ArbZG, JArbSchG, Minijob) prüfen.", False),
    ("", False),
    ("2. Schichten", True),
    ("Schichtvorlagen mit Code, Betrieb und Uhrzeiten. Für einen geteilten Dienst Beginn 2 / Ende 2 ausfüllen.", False),
    ("Schichten über Mitternacht (z. B. 18:00–01:30) werden korrekt berechnet.", False),
    ("Pausen werden automatisch abgezogen (>6 h: 30 Min., >9 h: 45 Min.). Bei geteiltem Dienst gilt die Lücke als Pause.", False),
    ("'deckt Früh' / 'deckt Spät' (x) legt fest, für welches Zeitfenster die Schicht bei der Mindestbesetzung zählt.", False),
    ("Typ: Arbeit = zählt als Arbeitszeit · Abwesenheit = wird mit Tagessoll gutgeschrieben (Urlaub, Krank, Schule) · Frei = 0 h.", False),
    ("", False),
    ("3. Mitarbeiter", True),
    ("Name, Betrieb (Bistro / Cocktailbar / Beide), Vertrag, Soll-Stunden, Lohn, Bereiche (x = darf dort arbeiten).", False),
    ("Feste freie Tage als Kürzel eintragen, z. B. 'Mo, Do'. Geburtsdatum nur nötig für Jugendschutz-Prüfung (unter 18).", False),
    ("Die Reihenfolge im Dienstplan entspricht der Reihenfolge hier. Mitarbeiter am besten nur unten anfügen.", False),
    ("", False),
    ("4. Abwesenheiten", True),
    ("Urlaub, Krankheit, Wunschfrei, Berufsschule mit Von/Bis eintragen. Der Dienstplan warnt, wenn trotzdem eine Schicht geplant ist.", False),
    ("", False),
    ("5. Bedarf", True),
    ("Mindestbesetzung je Betrieb, Bereich und Zeitfenster für jeden Wochentag.", False),
    ("", False),
    ("6. Dienstplan", True),
    ("Startdatum der Woche (Dienstag) in Zelle B2 eintragen. Dann je Tag Schicht-Code und Bereich per Auswahlliste wählen.", False),
    ("Rechts erscheinen Ist-Stunden, Differenz zum Soll, Lohnkosten und Hinweise. Unten: Tagessummen und Besetzung laut Bedarf.", False),
    ("Rote Stunden-Zelle = an diesem Tag gibt es einen Hinweis (Details in Spalte 'Hinweise').", False),
    ("Neue Woche: Blatt 'Dienstplan' kopieren (Rechtsklick auf Reiter → Verschieben/Kopieren → Kopie erstellen), Datum ändern, Schichten leeren.", False),
    ("", False),
    ("Geprüfte Regeln", True),
    ("• max. Arbeitszeit pro Tag · • Mindestruhezeit zwischen zwei Schichten (auch über Mitternacht) · • max. Wochenstunden", False),
    ("• Bereich-Qualifikation · • richtiger Betrieb · • Ruhetag des Betriebs · • eingetragene Abwesenheiten · • feste freie Tage", False),
    ("• Jugendliche: max. 8 h/Tag, 12 h Ruhezeit, nicht nach 23 Uhr · • Minijob-Grenze (Hochrechnung) · • mind. 1 freier Tag pro Woche", False),
    ("", False),
    ("Hinweis: Die Prüfungen sind eine Hilfe und ersetzen keine Rechtsberatung. Grenzwerte im Blatt 'Einstellungen' an Tarif/Betrieb anpassen.", False),
    ("Die Beispiel-Mitarbeiter und der Beispielplan können einfach überschrieben bzw. gelöscht werden.", False),
]
for i, (t, f) in enumerate(anleitung):
    c = ws.cell(4 + i, 2, t)
    c.alignment = Alignment(wrap_text=True, vertical="top")
    if f:
        c.font = Font(bold=True, size=12, color="1F3864")

# ======================================================== Einstellungen
es = wb.create_sheet("Einstellungen")
es["A1"] = "Einstellungen"
es["A1"].font = TITEL
es.column_dimensions["A"].width = 16
for col in "BCDEFGH":
    es.column_dimensions[col].width = 7
es.column_dimensions["I"].width = 12
es.column_dimensions["J"].width = 12

es["A3"] = "Öffnungstage (x = geöffnet)"
es["A3"].font = FETT
kopf(es, 4, ["Betrieb"] + WOCHENTAGE + ["Öffnet", "Schließt"])
oeffnung = {
    "Bistro": (["", "x", "x", "x", "x", "x", "x"], dt.time(9), dt.time(22)),
    "Cocktailbar": (["", "x", "x", "x", "x", "x", ""], dt.time(11), dt.time(1)),
}
for i, b in enumerate(BETRIEBE):
    r = 5 + i
    es.cell(r, 1, b).font = FETT
    tage, auf, zu = oeffnung[b]
    for j, v in enumerate(tage):
        es.cell(r, 2 + j, v).alignment = MITTE
    es.cell(r, 9, auf).number_format = "HH:MM"
    es.cell(r, 10, zu).number_format = "HH:MM"
eingabe(es, "B5:J6")
name("BetriebeListe", "Einstellungen!$A$5:$A$6")
name("Offen", "Einstellungen!$B$5:$H$6")

es["A9"] = "Bereiche"
es["A9"].font = FETT
kopf(es, 10, ["Bereich"])
for i, b in enumerate(BEREICHE):
    es.cell(11 + i, 1, b)
eingabe(es, "A11:A14")
name("Bereiche", "Einstellungen!$A$11:$A$14")

es["A17"] = "Regeln / Grenzwerte"
es["A17"].font = FETT
es.column_dimensions["L"].width = 60
regeln = [
    ("MaxTag", "Max. Arbeitszeit pro Tag (h)", 10, "ArbZG §3: max. 10 h"),
    ("MinRuhe", "Mindestruhezeit (h)", 11, "ArbZG §5: 11 h, Gastronomie mit Ausgleich 10 h"),
    ("MaxWoche", "Max. Stunden pro Woche", 48, "ArbZG: 48 h im Durchschnitt (max. 60 h)"),
    ("JugMaxTag", "Jugendliche: max. h pro Tag", 8, "JArbSchG §8"),
    ("JugRuhe", "Jugendliche: Ruhezeit (h)", 12, "JArbSchG §13"),
    ("JugEnde", "Jugendliche: Ende spätestens (Uhr)", 23, "JArbSchG §14: Gaststätten ab 16 J. bis 23 Uhr"),
    ("MinijobGrenze", "Minijob-Grenze (€/Monat)", 603, "Stand 2026"),
    ("WochenProMonat", "Wochen pro Monat (Hochrechnung)", 4.33, ""),
]
kopf(es, 18, ["Regel"], 1)
es.merge_cells("A18:I18")
kopf(es, 18, ["Wert"], 10)
kopf(es, 18, ["Grundlage"], 12)
for i, (n, txt, wert, quelle) in enumerate(regeln):
    r = 19 + i
    es.cell(r, 1, txt)
    es.merge_cells(start_row=r, start_column=1, end_row=r, end_column=9)
    es.cell(r, 10, wert)
    es.cell(r, 12, quelle).font = Font(italic=True, color="7F7F7F")
    name(n, f"Einstellungen!$J${r}")
eingabe(es, "J19:J26")

# ======================================================== Schichten
ss = wb.create_sheet("Schichten")
ss["A1"] = "Schichtvorlagen"
ss["A1"].font = TITEL
ss["A2"] = "Code = Kürzel im Dienstplan. Bei geteiltem Dienst Beginn 2 / Ende 2 ausfüllen. Graue Spalten rechnen automatisch."
ss["A2"].font = Font(italic=True, color="7F7F7F")
spalten = ["Code", "Betrieb", "Bezeichnung", "Beginn 1", "Ende 1", "Beginn 2", "Ende 2",
           "Typ", "deckt Früh", "deckt Spät", "Brutto h", "Pause h", "Netto h", "Start (h)", "Ende (h)"]
breiten = [8, 13, 26, 9, 9, 9, 9, 13, 9, 9, 9, 9, 9, 9, 9]
kopf(ss, 4, spalten)
for i, w in enumerate(breiten):
    ss.column_dimensions[L(i + 1)].width = w
T = dt.time
schichten = [
    ("BF", "Bistro", "Bistro Früh", T(8, 30), T(15, 30), None, None, "Arbeit", "x", ""),
    ("BS", "Bistro", "Bistro Spät", T(15, 0), T(22, 30), None, None, "Arbeit", "", "x"),
    ("BT", "Bistro", "Bistro geteilter Dienst", T(8, 30), T(13, 0), T(17, 30), T(22, 30), "Arbeit", "x", "x"),
    ("CF", "Cocktailbar", "Cocktailbar Früh", T(10, 30), T(18, 0), None, None, "Arbeit", "x", ""),
    ("CS", "Cocktailbar", "Cocktailbar Spät", T(18, 0), T(1, 30), None, None, "Arbeit", "", "x"),
    ("CT", "Cocktailbar", "Cocktailbar geteilter Dienst", T(11, 0), T(14, 30), T(20, 0), T(1, 30), "Arbeit", "x", "x"),
    ("FREI", "-", "Frei", None, None, None, None, "Frei", "", ""),
    ("W", "-", "Wunschfrei", None, None, None, None, "Frei", "", ""),
    ("U", "-", "Urlaub", None, None, None, None, "Abwesenheit", "", ""),
    ("K", "-", "Krank", None, None, None, None, "Abwesenheit", "", ""),
    ("SCH", "-", "Berufsschule", None, None, None, None, "Abwesenheit", "", ""),
]
S0, S1 = 5, 4 + SCHICHT_ZEILEN
for r in range(S0, S1 + 1):
    idx = r - S0
    if idx < len(schichten):
        for j, v in enumerate(schichten[idx]):
            ss.cell(r, 1 + j, v)
    for j in range(4, 8):
        ss.cell(r, j).number_format = "HH:MM"
    for j in (9, 10):
        ss.cell(r, j).alignment = MITTE
    ss.cell(r, 11, f'=IF(D{r}="",0,MOD(E{r}-D{r},1)*24+IF(F{r}="",0,MOD(G{r}-F{r},1)*24))')
    ss.cell(r, 12, f'=IF(H{r}<>"Arbeit",0,IF(AND(F{r}<>"",MOD(F{r}-E{r},1)*24>=0.5,'
                   f'MOD(E{r}-D{r},1)*24<=6,MOD(G{r}-F{r},1)*24<=6),0,IF(K{r}>9,0.75,IF(K{r}>6,0.5,0))))')
    ss.cell(r, 13, f"=K{r}-L{r}")
    ss.cell(r, 14, f'=IF(D{r}="","",D{r}*24)')
    ss.cell(r, 15, f'=IF(D{r}="","",IF(F{r}="",D{r}*24+MOD(E{r}-D{r},1)*24,'
                   f'D{r}*24+MOD(F{r}-D{r},1)*24+MOD(G{r}-F{r},1)*24))')
    for j in range(11, 16):
        ss.cell(r, j).fill = GRAU
        ss.cell(r, j).border = RAHMEN
        ss.cell(r, j).number_format = "0.00"
eingabe(ss, f"A{S0}:J{S1}")
liste(ss, '"Bistro,Cocktailbar,-"', f"B{S0}:B{S1}")
liste(ss, '"Arbeit,Abwesenheit,Frei"', f"H{S0}:H{S1}")
liste(ss, '"x"', f"I{S0}:J{S1}")
for n, c in [("SchichtCodes", "A"), ("SchichtBetrieb", "B"), ("SchichtTyp", "H"), ("SchichtFrueh", "I"),
             ("SchichtSpaet", "J"), ("SchichtNetto", "M"), ("SchichtStart", "N"), ("SchichtEnde", "O")]:
    name(n, f"Schichten!${c}${S0}:${c}${S1}")
ss.freeze_panes = "A5"

# ======================================================== Mitarbeiter
ms = wb.create_sheet("Mitarbeiter")
ms["A1"] = "Mitarbeiter"
ms["A1"].font = TITEL
ms["A2"] = "Bereiche: x = darf dort eingesetzt werden. Feste freie Tage als Kürzel, z. B. 'Mo, Do'."
ms["A2"].font = Font(italic=True, color="7F7F7F")
mk = ["Name", "Betrieb", "Vertrag", "Soll-Std/Woche", "Arbeitstage/Woche", "Stundenlohn €",
      "Geburtsdatum"] + BEREICHE + ["Feste freie Tage", "Bemerkung"]
kopf(ms, 4, mk)
for i, w in enumerate([24, 13, 13, 10, 10, 10, 12, 7, 9, 9, 8, 14, 30]):
    ms.column_dimensions[L(i + 1)].width = w
ms.row_dimensions[4].height = 32
M0, M1 = 5, 4 + MA_ZEILEN
beispiele = [
    ("Anna (Beispiel)", "Bistro", "Vollzeit", 40, 5, 15, None, "", "x", "", "x", "Mo"),
    ("Ben (Beispiel)", "Bistro", "Teilzeit", 35, 5, 14.5, None, "", "x", "", "x", ""),
    ("Clara (Beispiel)", "Beide", "Vollzeit", 40, 5, 15.5, None, "x", "x", "", "x", ""),
    ("David (Beispiel)", "Cocktailbar", "Vollzeit", 40, 5, 16, None, "x", "", "", "", ""),
    ("Elif (Beispiel)", "Cocktailbar", "Teilzeit", 30, 4, 15, None, "x", "x", "", "", ""),
    ("Finn (Beispiel)", "Beide", "Minijob", 10, 2, 14, None, "", "x", "x", "", ""),
    ("Greta (Beispiel)", "Bistro", "Azubi", 40, 5, 7, dt.date(2009, 3, 15), "", "x", "x", "", ""),
    ("Hasan (Beispiel)", "Cocktailbar", "Aushilfe", 20, 3, 14, None, "", "x", "x", "", ""),
    ("Ida (Beispiel)", "Bistro", "Vollzeit", 40, 5, 15, None, "", "x", "", "x", ""),
    ("Jonas (Beispiel)", "Cocktailbar", "Teilzeit", 30, 4, 15, None, "x", "x", "", "", ""),
]
for i, b in enumerate(beispiele):
    for j, v in enumerate(b):
        ms.cell(M0 + i, 1 + j, v)
for r in range(M0, M1 + 1):
    ms.cell(r, 6).number_format = "#,##0.00 €"
    ms.cell(r, 7).number_format = "DD.MM.YYYY"
    for j in range(8, 12):
        ms.cell(r, j).alignment = MITTE
eingabe(ms, f"A{M0}:M{M1}")
liste(ms, '"Bistro,Cocktailbar,Beide"', f"B{M0}:B{M1}")
liste(ms, '"' + ",".join(VERTRAEGE) + '"', f"C{M0}:C{M1}")
liste(ms, '"x"', f"H{M0}:K{M1}")
name("MitarbeiterNamen", f"Mitarbeiter!$A${M0}:$A${M1}")
ms.freeze_panes = "B5"

# ======================================================== Abwesenheiten
ab = wb.create_sheet("Abwesenheiten")
ab["A1"] = "Abwesenheiten & Wünsche"
ab["A1"].font = TITEL
kopf(ab, 4, ["Name", "Von", "Bis", "Art", "Bemerkung"])
for i, w in enumerate([24, 12, 12, 14, 40]):
    ab.column_dimensions[L(i + 1)].width = w
A0, A1 = 5, 4 + ABW_ZEILEN
abw = [
    ("Ben (Beispiel)", dt.date(2027, 1, 7), dt.date(2027, 1, 7), "Wunschfrei", "Arzttermin"),
    ("Jonas (Beispiel)", dt.date(2027, 1, 7), dt.date(2027, 1, 7), "Wunschfrei", ""),
    ("Ida (Beispiel)", dt.date(2027, 1, 12), dt.date(2027, 1, 18), "Urlaub", ""),
]
for i, a in enumerate(abw):
    for j, v in enumerate(a):
        ab.cell(A0 + i, 1 + j, v)
for r in range(A0, A1 + 1):
    ab.cell(r, 2).number_format = "DD.MM.YYYY"
    ab.cell(r, 3).number_format = "DD.MM.YYYY"
eingabe(ab, f"A{A0}:E{A1}")
liste(ab, "MitarbeiterNamen", f"A{A0}:A{A1}")
liste(ab, '"' + ",".join(ABW_ARTEN) + '"', f"D{A0}:D{A1}")
name("AbwName", f"Abwesenheiten!$A${A0}:$A${A1}")
name("AbwVon", f"Abwesenheiten!$B${A0}:$B${A1}")
name("AbwBis", f"Abwesenheiten!$C${A0}:$C${A1}")
ab.freeze_panes = "A5"

# ======================================================== Bedarf
bs = wb.create_sheet("Bedarf")
bs["A1"] = "Mindestbesetzung"
bs["A1"].font = TITEL
bs["A2"] = "Anzahl Personen je Betrieb, Bereich und Zeitfenster. Früh/Spät wird über die Schichtvorlagen zugeordnet."
bs["A2"].font = Font(italic=True, color="7F7F7F")
kopf(bs, 4, ["Betrieb", "Bereich", "Zeitfenster"] + WOCHENTAGE)
for i, w in enumerate([14, 14, 12] + [6] * 7):
    bs.column_dimensions[L(i + 1)].width = w
B0, B1 = 5, 4 + BEDARF_ZEILEN
bedarf = {
    ("Bistro", "Service", "Früh"): [0, 1, 1, 1, 1, 1, 1],
    ("Bistro", "Service", "Spät"): [0, 1, 1, 1, 1, 1, 1],
    ("Bistro", "Theke", "Früh"): [0, 1, 1, 1, 1, 1, 1],
    ("Bistro", "Theke", "Spät"): [0, 1, 1, 1, 1, 1, 1],
    ("Bistro", "Service Hilfe", "Spät"): [0, 0, 0, 0, 0, 1, 0],
    ("Cocktailbar", "Bar", "Früh"): [0, 1, 1, 1, 1, 1, 0],
    ("Cocktailbar", "Bar", "Spät"): [0, 1, 1, 1, 2, 2, 0],
    ("Cocktailbar", "Service", "Spät"): [0, 1, 1, 1, 1, 1, 0],
    ("Cocktailbar", "Service Hilfe", "Spät"): [0, 0, 0, 0, 1, 1, 0],
}
r = B0
for b in BETRIEBE:
    for ber in BEREICHE:
        for zf in ("Früh", "Spät"):
            werte = bedarf.get((b, ber, zf), [0] * 7)
            for j, v in enumerate([b, ber, zf] + werte):
                bs.cell(r, 1 + j, v)
            r += 1
for rr in range(B0, B1 + 1):
    for j in range(4, 11):
        bs.cell(rr, j).alignment = MITTE
eingabe(bs, f"A{B0}:J{B1}")
liste(bs, "BetriebeListe", f"A{B0}:A{B1}")
liste(bs, "Bereiche", f"B{B0}:B{B1}")
liste(bs, '"Früh,Spät"', f"C{B0}:C{B1}")
bs.freeze_panes = "D5"

# ======================================================== Dienstplan
dp = wb.create_sheet("Dienstplan", 1)
P0 = 6                       # erste Mitarbeiterzeile
P1 = P0 + MA_ZEILEN - 1      # letzte Mitarbeiterzeile
TAGE = 7
C_IST = 4 + 3 * TAGE         # Spalte Ist-Std
C_DIFF, C_KOST, C_HINW = C_IST + 1, C_IST + 2, C_IST + 3
C_JUG = C_HINW + 2           # Hilfsspalten ab hier (ausgeblendet)
C_HSUM = C_JUG + 1 + 5 * TAGE


def tag_sp(d):
    s = 4 + 3 * d
    return L(s), L(s + 1), L(s + 2)   # Schicht, Bereich, Std


def hilf_sp(d):
    h = C_JUG + 1 + 5 * d
    return [L(h + k) for k in range(5)]   # Start, Ende, KeyF, KeyS, Warnung


dp["A1"] = "Dienstplan Bistro & Cocktailbar"
dp["A1"].font = TITEL
dp["A2"] = "Woche ab:"
dp["A2"].font = FETT
dp["A2"].alignment = Alignment(horizontal="right")
dp["B2"] = dt.date(2027, 1, 5)
dp["B2"].number_format = "DD.MM.YYYY"
dp["B2"].fill, dp["B2"].border, dp["B2"].font = EINGABE, RAHMEN, FETT
dp["C2"] = '=IF(WEEKDAY(B2,2)<>2,"← kein Dienstag","")'
dp["C2"].font = Font(color="C00000", italic=True)

for c in ("A", "B", "C"):
    dp.merge_cells(f"{c}3:{c}5")
kopf(dp, 3, ["Mitarbeiter", "Betrieb", "Soll"])
for d in range(TAGE):
    s, b, h = tag_sp(d)
    dp.merge_cells(f"{s}3:{h}3")
    dp.merge_cells(f"{s}4:{h}4")
    dp[f"{s}3"] = f'=CHOOSE(WEEKDAY($B$2+{d},2),"Montag","Dienstag","Mittwoch","Donnerstag","Freitag","Samstag","Sonntag")'
    dp[f"{s}4"] = f"=$B$2+{d}"
    dp[f"{s}4"].number_format = "DD.MM.YYYY"
    for c in (f"{s}3", f"{s}4"):
        dp[c].fill, dp[c].font, dp[c].alignment = DUNKEL, WEISS_FETT, MITTE
    for col, t in zip((s, b, h), ("Schicht", "Bereich", "Std")):
        dp[f"{col}5"] = t
        dp[f"{col}5"].fill, dp[f"{col}5"].font = MITTEL, FETT
        dp[f"{col}5"].alignment, dp[f"{col}5"].border = MITTE, RAHMEN
    dp.column_dimensions[s].width = 7
    dp.column_dimensions[b].width = 12
    dp.column_dimensions[h].width = 6
for i, t in enumerate(["Ist-Std", "Diff.", "Lohn €", "Hinweise"]):
    col = L(C_IST + i)
    dp.merge_cells(f"{col}3:{col}5")
    kopf(dp, 3, [t], C_IST + i)
dp.column_dimensions["A"].width = 22
dp.column_dimensions["B"].width = 12
dp.column_dimensions["C"].width = 6
dp.column_dimensions[L(C_IST)].width = 8
dp.column_dimensions[L(C_DIFF)].width = 7
dp.column_dimensions[L(C_KOST)].width = 10
dp.column_dimensions[L(C_HINW)].width = 60
dp.column_dimensions[L(C_HINW + 1)].width = 3

DN = 'CHOOSE(WEEKDAY({dat},2),"Mo","Di","Mi","Do","Fr","Sa","So")'

for r in range(P0, P1 + 1):
    m = r - P0 + M0   # Zeile im Blatt Mitarbeiter
    dp[f"A{r}"] = f'=IF(Mitarbeiter!$A${m}="","",Mitarbeiter!$A${m})'
    dp[f"B{r}"] = f'=IF($A{r}="","",Mitarbeiter!$B${m})'
    dp[f"C{r}"] = f'=IF($A{r}="","",Mitarbeiter!$D${m})'
    dp[f"A{r}"].font = FETT
    jug = f"${L(C_JUG)}{r}"
    dp[jug.replace("$", "")] = (f'=IF(OR($A{r}="",Mitarbeiter!$G${m}=""),FALSE,'
                                f'EDATE(Mitarbeiter!$G${m},216)>$B$2)')
    ist_teile, warn_teile, start_teile = [], [], []
    for d in range(TAGE):
        s, b, h = tag_sp(d)
        hs, he, kf, ks, w = hilf_sp(d)
        dat = f"{s}$4"
        sc = f"{s}{r}"
        mt = f"MATCH({sc},SchichtCodes,0)"
        typ = f'IFERROR(INDEX(SchichtTyp,{mt}),"")'
        sb = f"INDEX(SchichtBetrieb,{mt})"
        dn = DN.format(dat=dat)
        dp[f"{s}{r}"].fill = EINGABE
        dp[f"{b}{r}"].fill = EINGABE
        dp[f"{h}{r}"] = (f'=IF(OR($A{r}="",{sc}=""),"",IFERROR(INDEX(SchichtNetto,{mt})*({typ}="Arbeit")'
                         f'+IF({typ}="Abwesenheit",IFERROR(Mitarbeiter!$D${m}/Mitarbeiter!$E${m},0),0),"?"))')
        dp[f"{h}{r}"].number_format = '0.0;-0.0;""'
        dp[f"{hs}{r}"] = f'=IF({typ}="Arbeit",INDEX(SchichtStart,{mt}),"")'
        dp[f"{he}{r}"] = f'=IF({typ}="Arbeit",INDEX(SchichtEnde,{mt}),"")'
        dp[f"{kf}{r}"] = (f'=IF({typ}<>"Arbeit","",IF(INDEX(SchichtFrueh,{mt})="x",'
                          f'{sb}&"|"&{b}{r}&"|Früh",""))')
        dp[f"{ks}{r}"] = (f'=IF({typ}<>"Arbeit","",IF(INDEX(SchichtSpaet,{mt})="x",'
                          f'{sb}&"|"&{b}{r}&"|Spät",""))')
        maxt = f"IF({jug},JugMaxTag,MaxTag)"
        teile = [
            f'IF(N({h}{r})>{maxt},{dn}&": über "&{maxt}&" h; ","")',
        ]
        if d < TAGE - 1:
            hs2 = hilf_sp(d + 1)[0]
            ruhe = f"(24+{hs2}{r}-{he}{r})"
            teile.append(f'IF(ISNUMBER({hs2}{r}),IF({ruhe}<IF({jug},JugRuhe,MinRuhe),'
                         f'{dn}&": nur "&ROUND({ruhe},1)&" h Ruhezeit bis Folgetag; ",""),"")')
        teile += [
            f'IF({b}{r}="",{dn}&": Bereich fehlt; ",IF(IFERROR(INDEX(Mitarbeiter!$H${m}:$K${m},'
            f'MATCH({b}{r},Mitarbeiter!$H$4:$K$4,0)),"")<>"x",{dn}&": nicht für "&{b}{r}&" eingetragen; ",""))',
            f'IF(AND($B{r}<>"Beide",$B{r}<>{sb}),{dn}&": arbeitet sonst nicht in "&{sb}&"; ","")',
            f'IF(IFERROR(INDEX(Offen,MATCH({sb},BetriebeListe,0),WEEKDAY({dat},2)),"")<>"x",'
            f'{dn}&": "&{sb}&" hat Ruhetag; ","")',
            f'IF(COUNTIFS(AbwName,$A{r},AbwVon,"<="&{dat},AbwBis,">="&{dat})>0,'
            f'{dn}&": Abwesenheit/Wunsch eingetragen; ","")',
            f'IF(AND(Mitarbeiter!$L${m}<>"",ISNUMBER(SEARCH({dn},Mitarbeiter!$L${m}))),{dn}&": fester freier Tag; ","")',
            f'IF(AND({jug},N({he}{r})>JugEnde),{dn}&": Jugendliche/r nach "&JugEnde&" Uhr; ","")',
        ]
        dp[f"{w}{r}"] = f'=IF({typ}<>"Arbeit","",' + "&".join(teile) + ")"
        ist_teile.append(f"{h}{r}")
        warn_teile.append(f"{w}{r}")
        start_teile.append(f"{hs}{r}")
    ist = f"{L(C_IST)}{r}"
    dp[ist] = f'=IF($A{r}="","",SUM({",".join(ist_teile)}))'
    dp[f"{L(C_DIFF)}{r}"] = f'=IF($A{r}="","",{ist}-$C{r})'
    dp[f"{L(C_KOST)}{r}"] = f'=IF($A{r}="","",{ist}*Mitarbeiter!$F${m})'
    hsum = f"{L(C_HSUM)}{r}"
    dp[hsum] = ("=" + "&".join(warn_teile)
                + f'&IF(N({ist})>MaxWoche,"Woche über "&MaxWoche&" h; ","")'
                + f'&IF(COUNT({",".join(start_teile)})>=7,"kein freier Tag in der Woche; ","")'
                + f'&IF(AND(Mitarbeiter!$C${m}="Minijob",N({ist})*WochenProMonat*Mitarbeiter!$F${m}>MinijobGrenze),'
                + f'"Minijob-Grenze: ca. "&ROUND(N({ist})*WochenProMonat*Mitarbeiter!$F${m},0)&" €/Monat; ","")')
    dp[f"{L(C_HINW)}{r}"] = f'=IF($A{r}="","",IF({hsum}="","OK",{hsum}))'
    dp[f"{L(C_IST)}{r}"].number_format = "0.0"
    dp[f"{L(C_DIFF)}{r}"].number_format = "+0.0;-0.0;0.0"
    dp[f"{L(C_KOST)}{r}"].number_format = "#,##0.00 €"
    dp[f"{L(C_HINW)}{r}"].alignment = Alignment(wrap_text=True, vertical="center")
    for col in range(1, C_HINW + 1):
        cell = dp.cell(r, col)
        cell.border = RAHMEN
        if col > 3 and col != C_HINW:
            cell.alignment = Alignment(horizontal="center", vertical="center")

# Auswahllisten
sch_bereich = " ".join(f"{tag_sp(d)[0]}{P0}:{tag_sp(d)[0]}{P1}" for d in range(TAGE))
ber_bereich = " ".join(f"{tag_sp(d)[1]}{P0}:{tag_sp(d)[1]}{P1}" for d in range(TAGE))
liste(dp, "SchichtCodes", sch_bereich)
liste(dp, "Bereiche", ber_bereich)

# Summenzeilen
RS = P1 + 1
dp[f"A{RS}"] = "Summe Stunden"
dp[f"A{RS + 1}"] = "Lohnkosten €"
for d in range(TAGE):
    s, b, h = tag_sp(d)
    dp.merge_cells(f"{s}{RS}:{h}{RS}")
    dp.merge_cells(f"{s}{RS + 1}:{h}{RS + 1}")
    dp[f"{s}{RS}"] = f"=SUM({h}{P0}:{h}{P1})"
    dp[f"{s}{RS}"].number_format = "0.0"
    dp[f"{s}{RS + 1}"] = f"=SUMPRODUCT({h}{P0}:{h}{P1},Mitarbeiter!$F${M0}:$F${M1})"
    dp[f"{s}{RS + 1}"].number_format = "#,##0 €"
dp[f"{L(C_IST)}{RS}"] = f"=SUM({L(C_IST)}{P0}:{L(C_IST)}{P1})"
dp[f"{L(C_IST)}{RS}"].number_format = "0.0"
dp[f"{L(C_KOST)}{RS + 1}"] = f"=SUM({L(C_KOST)}{P0}:{L(C_KOST)}{P1})"
dp[f"{L(C_KOST)}{RS + 1}"].number_format = "#,##0.00 €"
for rr in (RS, RS + 1):
    for col in range(1, C_HINW):
        c = dp.cell(rr, col)
        c.fill, c.font, c.border = MITTEL, FETT, RAHMEN
        if col > 3:
            c.alignment = MITTE

# Besetzung laut Bedarf
RB = RS + 4
dp[f"A{RB - 1}"] = "Besetzung laut Bedarf"
dp[f"A{RB - 1}"].font = Font(bold=True, size=13, color="1F3864")
kopf(dp, RB, ["Betrieb", "Bereich", "Zeit"])
for d in range(TAGE):
    s, b, h = tag_sp(d)
    for col, t in zip((s, b, h), ("Soll", "Ist", "Status")):
        dp[f"{col}{RB}"] = t
        dp[f"{col}{RB}"].fill, dp[f"{col}{RB}"].font = MITTEL, FETT
        dp[f"{col}{RB}"].alignment, dp[f"{col}{RB}"].border = MITTE, RAHMEN
for i in range(BEDARF_ZEILEN):
    r = RB + 1 + i
    k = B0 + i
    dp[f"A{r}"] = f'=IF(Bedarf!$A${k}="","",Bedarf!$A${k})'
    dp[f"B{r}"] = f'=IF(Bedarf!$A${k}="","",Bedarf!$B${k})'
    dp[f"C{r}"] = f'=IF(Bedarf!$A${k}="","",Bedarf!$C${k})'
    for d in range(TAGE):
        s, b, h = tag_sp(d)
        _, _, kf, ks, _ = hilf_sp(d)
        key = f'$A{r}&"|"&$B{r}&"|"&$C{r}'
        dp[f"{s}{r}"] = f'=IF($A{r}="","",N(INDEX(Bedarf!$D${k}:$J${k},WEEKDAY({s}$4,2))))'
        dp[f"{b}{r}"] = (f'=IF($A{r}="","",COUNTIF({kf}${P0}:{kf}${P1},{key})'
                         f'+COUNTIF({ks}${P0}:{ks}${P1},{key}))')
        dp[f"{h}{r}"] = (f'=IF($A{r}="","",IF({s}{r}=0,IF({b}{r}>0,"+"&{b}{r},""),'
                         f'IF({b}{r}<{s}{r},"fehlt "&({s}{r}-{b}{r}),"OK")))')
    for col in range(1, C_IST):
        c = dp.cell(r, col)
        c.border = RAHMEN
        if col > 3:
            c.alignment = MITTE
RB1 = RB + BEDARF_ZEILEN

# Bedingte Formatierung
dp.conditional_formatting.add(
    sch_bereich, FormulaRule(formula=[f'IFERROR(INDEX(SchichtBetrieb,MATCH(D{P0},SchichtCodes,0)),"")="Bistro"'],
                             fill=BISTRO_F, font=Font(bold=True, color="375623")))
dp.conditional_formatting.add(
    sch_bereich, FormulaRule(formula=[f'IFERROR(INDEX(SchichtBetrieb,MATCH(D{P0},SchichtCodes,0)),"")="Cocktailbar"'],
                             fill=COCKTAIL_F, font=Font(bold=True, color="5B2C6F")))
dp.conditional_formatting.add(
    sch_bereich, FormulaRule(formula=[f'IFERROR(INDEX(SchichtTyp,MATCH(D{P0},SchichtCodes,0)),"")<>"Arbeit"'],
                             stopIfTrue=False, fill=ABW_F))
for d in range(TAGE):
    s, b, h = tag_sp(d)
    w = hilf_sp(d)[4]
    dp.conditional_formatting.add(
        f"{h}{P0}:{h}{P1}", FormulaRule(formula=[f'${w}{P0}<>""'], fill=ROT, font=Font(bold=True, color="C00000")))
    dp.conditional_formatting.add(
        f"{h}{RB + 1}:{h}{RB1}", FormulaRule(formula=[f'LEFT({h}{RB + 1},5)="fehlt"'], fill=ROT,
                                             font=Font(bold=True, color="C00000")))
    dp.conditional_formatting.add(
        f"{h}{RB + 1}:{h}{RB1}", FormulaRule(formula=[f'{h}{RB + 1}="OK"'], fill=GRUEN))
hw = L(C_HINW)
dp.conditional_formatting.add(f"{hw}{P0}:{hw}{P1}", FormulaRule(formula=[f'{hw}{P0}="OK"'], fill=GRUEN))
dp.conditional_formatting.add(f"{hw}{P0}:{hw}{P1}",
                              FormulaRule(formula=[f'AND({hw}{P0}<>"OK",{hw}{P0}<>"")'], fill=ROT))
df = L(C_DIFF)
dp.conditional_formatting.add(f"{df}{P0}:{df}{P1}", FormulaRule(formula=[f'AND(ISNUMBER({df}{P0}),{df}{P0}<0)'], fill=ORANGE))
dp.conditional_formatting.add(f"{df}{P0}:{df}{P1}", FormulaRule(formula=[f'AND(ISNUMBER({df}{P0}),{df}{P0}>0)'], fill=BLAU))

# Beispielplan (Di..Mo)
plan = {
    "Anna (Beispiel)":  [("BT", "Service"), ("BT", "Service"), None, ("BF", "Service"), ("BS", "Service"), ("BF", "Service"), None],
    "Ben (Beispiel)":   [("BS", "Theke"), ("BS", "Theke"), ("W", ""), ("BS", "Theke"), ("BF", "Theke"), ("BT", "Theke"), None],
    "Clara (Beispiel)": [None, None, ("BS", "Service"), ("BS", "Service"), ("CS", "Bar"), ("BS", "Service"), None],
    "David (Beispiel)": [("CS", "Bar"), ("CS", "Bar"), ("CS", "Bar"), ("CS", "Bar"), ("CS", "Bar"), None, None],
    "Elif (Beispiel)":  [("CS", "Service"), ("CS", "Service"), ("CF", "Bar"), ("CF", "Bar"), ("CF", "Bar"), None, None],
    "Finn (Beispiel)":  [None, None, None, None, ("BS", "Service Hilfe"), None, None],
    "Greta (Beispiel)": [("SCH", ""), ("SCH", ""), ("BF", "Service"), ("BF", "Service Hilfe"), ("BF", "Service"), None, None],
    "Hasan (Beispiel)": [None, None, ("CS", "Service"), ("CS", "Service"), ("CS", "Service Hilfe"), None, None],
    "Ida (Beispiel)":   [("BF", "Theke"), ("BF", "Theke"), ("BT", "Theke"), ("BF", "Theke"), ("BS", "Theke"), None, None],
    "Jonas (Beispiel)": [("CF", "Bar"), ("CF", "Bar"), ("W", ""), ("CS", "Bar"), ("CS", "Service"), None, None],
}
for i, b in enumerate(beispiele):
    r = P0 + i
    for d, e in enumerate(plan.get(b[0], [])):
        if e:
            s, bb, _ = tag_sp(d)
            dp[f"{s}{r}"] = e[0]
            if e[1]:
                dp[f"{bb}{r}"] = e[1]

# Hilfsspalten gruppieren & ausblenden
dp.column_dimensions.group(L(C_JUG), L(C_HSUM), hidden=True, outline_level=1)
dp.freeze_panes = f"D{P0}"
dp.print_area = f"A1:{L(C_HINW)}{RB1}"
dp.print_title_rows = "3:5"
dp.page_setup.orientation = "landscape"
dp.page_setup.paperSize = dp.PAPERSIZE_A4
dp.page_setup.fitToWidth = 1
dp.page_setup.fitToHeight = 0
dp.sheet_properties.pageSetUpPr.fitToPage = True
dp.sheet_properties.tabColor = "1F3864"

wb.calculation.fullCalcOnLoad = True
wb.save(AUSGABE)
print(f"Gespeichert: {AUSGABE}")
