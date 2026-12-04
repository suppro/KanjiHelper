#!/usr/bin/env python3
"""Build the bundled lesson data from a local workbook."""

import argparse
import collections
import json
from pathlib import Path, PurePosixPath
import re
import unicodedata
from xml.etree import ElementTree as ET
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
KANJI_COLUMNS = (
    "Кандзи", "Значение", "Источник", "Кунъёми", "Онъёми",
    "Стр. карточки PDF", "Слова с этим кандзи", "Уровень",
)
WORD_COLUMNS = (
    "Слово", "Чтение", "Перевод на русский", "Пример предложения",
    "Кандзи в слове", "Карточки со словом", "Страницы PDF", "Уровень",
)
MINNA_COLUMNS = (
    "Уровень", "Урок", "№ в уроке", "Чтение / кана", "Написание", "Перевод на русский",
    "Стр. PDF", "Пример на японском", "Перевод примера", "Источник примера",
)


def identity(value):
    return unicodedata.normalize("NFC", value.strip())


def rows(book, sheet_name, columns):
    workbook = ET.fromstring(book.read("xl/workbook.xml"))
    relationships = ET.fromstring(book.read("xl/_rels/workbook.xml.rels"))
    sheet = next(element for element in workbook.iterfind(".//{*}sheet")
                 if element.get("name") == sheet_name)
    relation_id = next(value for key, value in sheet.attrib.items() if key.endswith("}id"))
    target = next(element.get("Target") for element in relationships
                  if element.get("Id") == relation_id)
    path = target.lstrip("/") if target.startswith("/") else str(PurePosixPath("xl") / target)
    shared = []
    if "xl/sharedStrings.xml" in book.namelist():
        table = ET.fromstring(book.read("xl/sharedStrings.xml"))
        shared = [rich_text(item) for item in table.findall("{*}si")]

    field_columns = None
    for row in ET.fromstring(book.read(path)).iterfind(".//{*}row"):
        values = {}
        for cell in row.findall("{*}c"):
            col = re.match(r"[A-Z]+", cell.attrib["r"]).group()
            raw = cell.findtext("{*}v", default="")
            kind = cell.get("t")
            if kind == "inlineStr":
                raw = rich_text(cell.find("{*}is"))
            elif kind == "s":
                raw = shared[int(raw)]
            values[col] = raw

        if field_columns is None:
            lookup = {value.strip(): col for col, value in values.items()}
            if all(name in lookup for name in columns):
                field_columns = [lookup[name] for name in columns]
            continue

        fields = [values.get(col, "") for col in field_columns]
        if fields[0].strip():
            yield row.get("r"), fields
    if field_columns is None:
        raise ValueError(f"Не найдены заголовки листа «{sheet_name}»")


def rich_text(element):
    if element is None:
        return ""
    parts = [element.find("{*}t")]
    parts.extend(run.find("{*}t") for run in element.findall("{*}r"))
    return "".join(part.text or "" for part in parts if part is not None)


def pages(value):
    if not value.strip():
        return []
    tokens = re.split(r"[,;、\s]+", value.strip())
    if any(not re.fullmatch(r"[1-9][0-9]*(?:\.0+)?", token) for token in tokens):
        raise ValueError(f"Неверный номер страницы {value!r}")
    return sorted({int(token.partition(".")[0]) for token in tokens})


def split_links(value):
    return list(dict.fromkeys(identity(k) for k in re.split(r"[,;、\s]+", value) if k))


def levels(value):
    items = split_links(value)
    if not items or any(level not in ("N4", "N5") for level in items):
        raise ValueError(f"Неверный уровень {value!r}")
    return items


def locations(value, level):
    return [{"level": level, "number": page} for page in pages(value)]


def lesson_data(filename, minna_filename=None):
    kanji = {}
    words = {}
    word_locations_by_kanji = collections.defaultdict(set)

    with ZipFile(filename) as book:
        for row, entry in rows(book, "Кандзи", KANJI_COLUMNS):
            glyph, meaning, source, kun, on, page, examples, level = entry
            glyph = identity(glyph)
            if source.strip() not in ("Карточка", "В словах") or len(glyph) != 1:
                raise ValueError(f"Кандзи, строка {row}: неверный знак или источник")
            card = kanji.setdefault(glyph, {"glyph": glyph, "entries": [], "pages": []})
            for lesson_level in levels(level):
                card["entries"].append({
                    "level": lesson_level, "meaning": meaning, "source": source.strip(),
                    "kun": kun, "on": on, "pages": locations(page, lesson_level),
                    "examples": [w.strip() for w in re.split(r"[,、;\n]+", examples) if w.strip()],
                })

        for _, entry in rows(book, "Слова", WORD_COLUMNS):
            spelling, reading, translation, example, composition, associated, page, level = entry
            key = (identity(spelling), identity(reading))
            word = words.setdefault(key, {"spelling": key[0], "reading": key[1], "entries": []})
            components = split_links(composition)
            for lesson_level in levels(level):
                refs = locations(page, lesson_level)
                word["entries"].append({
                    "level": lesson_level, "translation": translation, "example": example,
                    "components": components, "linkedKanji": split_links(associated), "pages": refs,
                })
                for glyph in components:
                    word_locations_by_kanji[lesson_level, glyph].update(p["number"] for p in refs)

    for glyph, card in kanji.items():
        refs = {(p["level"], p["number"]) for row in card["entries"] for p in row["pages"]}
        for row in card["entries"]:
            if not row["pages"]:
                level = row["level"]
                refs.update((level, page) for page in word_locations_by_kanji[level, glyph])
        card["pages"] = [{"level": level, "number": page} for level, page in sorted(refs)]
    if minna_filename is not None:
        import_minna(minna_filename, words)
    return {"kanji": list(kanji.values()), "words": list(words.values())}


def import_minna(filename, words):
    with ZipFile(filename) as book:
        for row, entry in rows(book, "Слова N5 и N4", MINNA_COLUMNS):
            level, lesson, position, reading, spelling, translation, pdf, example, translated, source = entry
            if level not in ("N5", "N4"):
                raise ValueError(f"Minna no Nihongo, строка {row}: неизвестный уровень {level!r}")
            lesson_values, positions = pages(lesson), pages(position)
            if len(lesson_values) != 1 or len(positions) != 1:
                raise ValueError(f"Minna no Nihongo, строка {row}: неверный номер урока или слова")
            number = lesson_values[0]
            if not (1 <= number <= 25 if level == "N5" else 26 <= number <= 50):
                raise ValueError(f"Minna no Nihongo, строка {row}: урок {number} не соответствует {level}")

            spelled, kana = identity(spelling or reading), identity(reading)
            if not spelled:
                raise ValueError(f"Minna no Nihongo, строка {row}: пустое написание и чтение")
            word = words.setdefault((spelled, kana), {"spelling": spelled, "reading": kana, "entries": []})
            components = list(dict.fromkeys(re.findall(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]", spelled)))
            word["entries"].append({
                "level": level, "translation": translation, "example": example,
                "components": components, "linkedKanji": [], "pages": [],
                "minna": {
                    "lesson": {"level": level, "number": number}, "position": positions[0],
                    "sourceRow": int(row), "pdfPages": pages(pdf),
                },
                "exampleTranslation": translated, "exampleSource": source,
            })


def write_json(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("workbook", type=Path)
    parser.add_argument("--minna", type=Path, help="Таблица слов Minna no Nihongo для N5 и N4")
    parser.add_argument("--output", type=Path, default=ROOT / "KanjiHelper/Resources")
    args = parser.parse_args()
    lessons = lesson_data(args.workbook, args.minna)
    args.output.mkdir(parents=True, exist_ok=True)
    write_json(args.output / "Lessons.json", lessons)
    print(f"Кандзи: {len(lessons['kanji'])}. Слова: {len(lessons['words'])}.")


if __name__ == "__main__":
    main()
