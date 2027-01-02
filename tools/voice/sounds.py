#!/usr/bin/env python3
"""Ударение голоса: где Carmit ставит его не туда, записать верное звучание в sounds.tsv. Только на Mac, около трёх минут, нужен numpy.

    python3 tools/voice/sounds.py

Каждое слово произносится как есть и по записи IPA с ударением на каждом слоге. Если запись совпала с обычным чтением,
звук совпадает точно: так видно, куда голос ставит ударение сам. Не туда, значит то же звучание с ударением из чтения.
Вход:  data/out/dictionary.sqlite (слова с русским переводом, их формы, существительные ещё и с артиклем), прилагательные из Phrase.swift,
       words.tsv (слова, которых нет в справочнике: огласовки<TAB>чтение, третьей колонкой звучание, если сверить точно не удалось)
Выход: sounds.tsv: слово для голоса<TAB>чтение<TAB>звучание. Запускать после пересборки справочника.
"""
import itertools
import re
import sqlite3
import struct
import subprocess
import tempfile
import unicodedata
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
KIT = ROOT / "HebrewCardsKit" / "Sources"
VOWELS = "aeiou"
# «г» это обычная g, а не ɡ; «ц» с дугой: иначе голос глотает звук.
SOUNDS = dict(zip("абвгдзийклмнопрстуфхшэцhьж", "a b v g d z i j k l m n o p ʁ s t u f χ ʃ e t͡s h  ʒ".split(" ")))
SOFT = {"я": "a", "ю": "u", "ё": "o", "е": "e"}


def phones(reading):
    """→ (звуки, номер ударной гласной)."""
    text = unicodedata.normalize("NFD", reading).replace("и\u0306", "й")
    out, stress = [], None
    for ch in text:
        if ch == "\u0301":
            stress = sum(p in VOWELS for p in out) - 1
        elif ch in SOFT:
            if ch != "е" or not out or out[-1] in VOWELS:
                out.append("j")
            out.append(SOFT[ch])
        elif SOUNDS[ch]:
            out.append(SOUNDS[ch])
    return out, stress


def write(sounds, stress, stops=1, closed=True):
    """Звучание по слогам. stops: твёрдый приступ между гласными (1) и в начале слова (2); closed: VC.CV или V.CCV."""
    out = []
    for i, p in enumerate(sounds):
        if p in VOWELS and (stops > 1 if i == 0 else sounds[i - 1] in VOWELS):
            out.append("ʔ")
        out.append(p)
    at = [i for i, p in enumerate(out) if p in VOWELS]
    cuts = [0] + [a + 1 if b - a <= 2 or not closed else b - 1 for a, b in zip(at, at[1:])] + [len(out)]
    return ".".join(("ˈ" if i == stress else "") + "".join(out[a:b]) for i, (a, b) in enumerate(zip(cuts, cuts[1:])))


def guttural(sounds, word):
    """א и ע после согласной голос произносит."""
    yield sounds
    if "א" in word or "ע" in word:
        for i in range(2, len(sounds)):
            if sounds[i] in VOWELS and sounds[i - 1] not in VOWELS:
                yield sounds[:i] + ["ʔ"] + sounds[i:]


def own_ways(sounds):
    """Как голос ещё мог прочесть: → (звуки, сколько гласных добавлено в начале, отличается ли от чтения)."""
    out = [(sounds, 0, False)]
    first = next(i for i, p in enumerate(sounds) if p in VOWELS)
    if first >= 2:
        out.append((sounds[:1] + ["e"] + sounds[1:], 1, True))
    for i in range(len(sounds) - 1):
        pair = sounds[i] + sounds[i + 1]
        if pair == "ej" and (i + 2 == len(sounds) or sounds[i + 2] not in VOWELS):
            out.append((sounds[: i + 1] + sounds[i + 2:], 0, True))
        if pair in ("ia", "io", "iu", "ie"):
            out.append((sounds[: i + 1] + ["j"] + sounds[i + 1:], 0, False))
        if pair == "je" and i and sounds[i - 1] == "a":
            out.append((sounds[:i] + sounds[i + 1:], 0, False))
    for a, b in (("χ", "x"), ("v", "w"), ("k", "χ")):
        if a in sounds:
            out += [([b if p == a else p for p in s], n, d) for s, n, d in out[:6]]
    return out[:10]


def guesses(word, reading, stage):
    """→ [(номер ударной гласной по чтению, звучание, звучание с верным ударением)]."""
    sounds, stress = phones(reading)
    count = sum(p in VOWELS for p in sounds)
    out = {}
    for base, added, differs in own_ways(sounds) if stage == 2 else [(sounds, 0, False)]:
        for way in guttural(base, word):
            for at in [stress] if stage == 0 else range(-added, count):
                for stops, closed in itertools.product((1, 2), (True, False)):
                    right = write(sounds if differs else way, stress, stops, closed)
                    out.setdefault(write(way, at + added, stops, closed), (at, right))
    return [(at, sound, right) for sound, (at, right) in out.items()]


class Voice:
    def __init__(self, folder):
        self.tool = f"{folder}/say"
        main = Path(folder) / "main.swift"
        main.write_text((HERE / "say.swift").read_text(encoding="utf-8"), encoding="utf-8")
        subprocess.run(["swiftc", "-O", str(KIT / "Hebrew.swift"), str(main), "-o", self.tool], check=True, capture_output=True)

    def spoken(self, pairs):
        return self._texts("spoken", pairs)

    def with_article(self, pairs):
        return [tuple(x.split("|")) for x in self._texts("article", pairs)]

    def _texts(self, mode, pairs):
        text = "".join(f"{a}|{b}\n" for a, b in pairs)
        out = subprocess.run([self.tool, mode], input=text, capture_output=True, text=True, check=True).stdout.splitlines()
        assert len(out) == len(pairs)
        return out

    def _say(self, lines):
        raw = subprocess.run([self.tool], input="".join(x + "\n" for x in lines).encode(), capture_output=True, check=True).stdout
        out, at = [], 0
        while at < len(raw):
            n = struct.unpack_from("i", raw, at)[0]
            out.append(np.frombuffer(raw, np.float32, n, at + 4))
            at += 4 + 4 * n
        assert len(out) == len(lines)
        return out

    def say(self, lines):
        size = min(400, len(lines) // 24) + 1
        with ThreadPoolExecutor(6) as pool:
            return [x for part in pool.map(self._say, [lines[i:i + size] for i in range(0, len(lines), size)]) for x in part]


def split(text):
    return re.split(r"[\s־-]+", text.strip())


def collect(voice):
    """→ пары (слово с огласовками, чтение) и {пара: звучание, заданное вручную}."""
    db = sqlite3.connect(ROOT / "data/out/dictionary.sqlite")
    pairs = db.execute("""select vocalized, reading from lemma where ru is not null and reading is not null and vocalized is not null
        union all select f.vocalized, f.reading from form f join lemma l on l.id = f.lemma_id
        where l.ru is not null and f.role = 'shown' and f.vocalized is not null and f.reading is not null""").fetchall()
    phrases = unicodedata.normalize("NFC", (KIT / "Phrase.swift").read_text(encoding="utf-8"))
    pairs += re.findall(r'"([\u0590-\u05ff]+)",\s*"([а-яёh\u0301]+)"', phrases)
    # «Который по счёту»: предмет с артиклем голос может прочесть не так, как без него.
    pairs += voice.with_article(db.execute("""select vocalized, reading from lemma where pos = 'noun' and ru is not null
        and gender is not null and reading is not null and vocalized is not null and vocalized not like '% %' and vocalized not like '%־%'""").fetchall())
    fixed = {}
    for line in (HERE / "words.tsv").read_text(encoding="utf-8").splitlines():
        word, reading, *sound = line.split("\t")
        pairs.append((word, reading))
        if sound:
            fixed[word, reading] = sound[0]
    out = {}
    for word, reading in pairs:
        a, b = split(word), split(reading)
        if len(a) == len(b):
            out.update(dict.fromkeys(zip(a, b)))
    # Без ударения в чтении сверять не с чем, в одном слоге ошибиться негде.
    return [p for p in out if phones(p[1])[1] is not None and sum(x in VOWELS for x in phones(p[1])[0]) > 1], fixed


def check(voice, pairs, fixed):
    """→ ({(слово для голоса, чтение): звучание} там, где голос ошибается; слова, про которые не ясно)."""
    spoken = dict(zip(pairs, voice.spoken(pairs)))
    wrong, todo = {}, []
    for pair in pairs:
        if pair in fixed:
            wrong[spoken[pair], pair[1]] = fixed[pair]
        else:
            todo.append((spoken[pair], pair[1]))
    todo = list(dict.fromkeys(todo))
    for stage in range(3):
        lines, tests = [], []
        for word in todo:
            lines.append(word[0])
            start = len(lines) - 1
            for at, sound, right in guesses(*word, stage):
                tests.append((word, at, right, start, len(lines)))
                lines.append("א|" + sound)
        heard, known = voice.say(lines), set()
        for word, at, right, a, b in tests:
            a, b = heard[a], heard[b]
            if word not in known and len(a) == len(b) and np.allclose(a, b, atol=1e-3):
                known.add(word)
                if at != phones(word[1])[1]:
                    wrong[word] = right
        todo = [x for x in todo if x not in known]
        print(f"проход {stage + 1}: проб {len(lines)}, осталось слов {len(todo)}", flush=True)
    return wrong, todo


def main():
    with tempfile.TemporaryDirectory() as folder:
        voice = Voice(folder)
        pairs, fixed = collect(voice)
        wrong, unclear = check(voice, pairs, fixed)
    rows = sorted("\t".join((word, unicodedata.normalize("NFC", reading), sound)) for (word, reading), sound in wrong.items())
    (HERE / "sounds.tsv").write_text("\n".join(rows) + "\n", encoding="utf-8")
    print(f"слов {len(pairs)}, не туда {len(rows)}, не ясно {len(unclear)}:", *(f"{a} {b}" for a, b in unclear))


if __name__ == "__main__":
    main()
