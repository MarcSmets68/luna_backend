"""Generate a standalone V12 read-only batch or compare two lakexport CSVs."""

import argparse
import csv
from collections import Counter
from decimal import Decimal
from pathlib import Path
from zipfile import ZipFile


def generate(archive, output):
    with ZipFile(archive) as bundle:
        entry = r"LunaV12\ExportLakProductie.w"
        legacy = bundle.read(entry).decode("iso8859-15").splitlines()
        kleur = bundle.read(r"LunaV12\GetKleur.p").decode("iso8859-15")

    def block(first, last):
        return "\n".join(line.rstrip() for line in legacy[first - 1:last])

    if (legacy[299].strip() != "PROCEDURE bereken-verkoop :"
            or legacy[927].strip() != 'IF AVAILABLE artikel AND artikel.led-alu <> "" THEN'
            or legacy[967].strip() != 'IF AVAILABLE bfArtikel AND bfArtikel.led-alu <> "" THEN'
            or legacy[1055].strip() != "END PROCEDURE."):
        raise ValueError(f"Unexpected revision of {entry}; do not run this extract")

    steps = (
        "pcBestand = SESSION:PARAMETER.",
        'IF pcBestand = "" THEN RETURN ERROR "Geef een CSV-pad op met -param.".',
        'SESSION:DATE-FORMAT = "dmy".',
        "RUN maak-lijst-verkoop.",
        block(424, 430).replace("OUTPUT TO VALUE(pcBestand).",
                                'OUTPUT TO VALUE(pcBestand) CONVERT TARGET "ISO8859-15".'),
        "RUN lopende-orders.",
        "RUN lopende-productielijnen.",
        "RUN berekening-voorraad.",
        "RUN min-max-voorraad.",
        "OUTPUT CLOSE.",
    )
    # Keep the original output, including leaks. The two removed tree walks
    # either never contribute sales or never terminate.
    procedures = "\n\n".join((
        block(300, 336), block(342, 371), block(472, 658), block(664, 896),
        block(902, 926) + "\n" + block(951, 966) + "\n" + block(991, 999),
        block(1005, 1056),
    )).replace("RUN GetKleur.p(", "RUN LegacyGetKleur(")
    output.write_text("\n\n".join((
        "BLOCK-LEVEL ON ERROR UNDO, THROW.",
        block(28, 43) + "\n" + block(55, 73),
        "DEFINE VARIABLE pcBestand AS CHARACTER NO-UNDO.",
        "\n".join(steps), procedures,
        "PROCEDURE LegacyGetKleur:\n" + kleur.strip() + "\nEND PROCEDURE.\n",
    )), encoding="utf-8")


def read_csv(path, encoding):
    with path.open(encoding=encoding, newline="") as source:
        header, *rows = csv.reader(source, delimiter=";", strict=True)
    if len(header) != 43 or any(len(row) != 43 for row in rows):
        raise ValueError(f"{path}: expected 43 columns on every record")
    return header, rows


def source_of(row):
    return "voorraad" if row[0] == "0" else "productie" if row[5] != "0" else "orders"


def totals(rows):
    numeric = (17, 18, 19, 31, 32, 33, 34, 35, 36, 37, 38, 39)
    return {i: sum(Decimal(row[i - 1].replace(",", ".")) for row in rows if row[i - 1] != "?")
            for i in numeric}


def compare(legacy, actual, encoding):
    old_header, old = read_csv(legacy, encoding)
    new_header, new = read_csv(actual, "iso8859-15")
    if old_header[17] != old_header[36] or old_header[36] != "Gereserveerd":
        raise ValueError("Expected the duplicate V12 Gereserveerd header")
    expected_header = old_header.copy()
    expected_header[36] = "Gereserveerd voorraad"
    if new_header != expected_header:
        raise ValueError("Unexpected header or column order")
    print("43 columns in V12 order (column 37 renamed)")

    if len(old) != len(new):
        raise ValueError(f"Row count mismatch: V12 {len(old)}, Web {len(new)}")
    allowed = {
        "orders": {25, 26, 27, 28},
        "productie": {25, 26, 27, 28, 41},
        "voorraad": {22, 29, 30, 37, 39},
    }
    differences = Counter()
    unexpected = Counter()
    for before, after in zip(old, new):
        source = source_of(before)
        for col, (left, right) in enumerate(zip(before, after), 1):
            if left != right:
                counts = differences if col in allowed[source] else unexpected
                counts[source, col] += 1

    for source in allowed:
        before = [row for row in old if source_of(row) == source]
        after = [row for row in new if source_of(row) == source]
        print(f"{source}: V12 {len(before)} rows, Web {len(after)} rows")
        for col, total in totals(before).items():
            print(f"  {col:2} {new_header[col - 1]}: V12 {total}, Web {totals(after)[col]}")
    for (source, col), count in sorted(differences.items()):
        print(f"Documented deviation: {source} / {col} {new_header[col - 1]} ({count} rows)")
    if unexpected:
        raise ValueError(f"Unexpected differences by (source, column): {dict(unexpected)}")
    print("All other CSV values match V12")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    commands = cli.add_subparsers(dest="command", required=True)
    generator = commands.add_parser("generate")
    generator.add_argument("archive", type=Path)
    generator.add_argument("output", type=Path)
    comparator = commands.add_parser("compare")
    comparator.add_argument("v12", type=Path)
    comparator.add_argument("web", type=Path)
    comparator.add_argument("--v12-encoding", default="iso8859-15")
    args = cli.parse_args()
    if args.command == "generate":
        generate(args.archive, args.output)
    else:
        compare(args.v12, args.web, args.v12_encoding)
