"""Ein kleines Testprogramm: ein einfacher Rechner.

Starten mit:  python3 rechner.py
"""


def addieren(a, b):
    return a + b


def subtrahieren(a, b):
    return a - b


def multiplizieren(a, b):
    return a * b


def dividieren(a, b):
    if b == 0:
        raise ValueError("Durch null kann man nicht teilen!")
    return a / b


RECHENARTEN = {
    "+": addieren,
    "-": subtrahieren,
    "*": multiplizieren,
    "/": dividieren,
}


def main():
    print("Hallo! Das ist ein kleiner Rechner.")
    print("Gib z. B. '3 + 4' ein. Mit 'ende' beendest du das Programm.\n")
    while True:
        eingabe = input("Rechnung: ").strip()
        if eingabe.lower() in ("ende", "exit", "quit"):
            print("Tschüss!")
            break
        try:
            a, zeichen, b = eingabe.split()
            ergebnis = RECHENARTEN[zeichen](float(a), float(b))
            print(f"Ergebnis: {ergebnis:g}\n")
        except KeyError:
            print("Unbekanntes Rechenzeichen. Erlaubt sind: + - * /\n")
        except ValueError as fehler:
            meldung = str(fehler) if "null" in str(fehler) else "Bitte im Format 'Zahl Zeichen Zahl' eingeben, z. B. 3 + 4"
            print(meldung + "\n")


if __name__ == "__main__":
    main()
