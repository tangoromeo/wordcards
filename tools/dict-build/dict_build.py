#!/usr/bin/env python3
"""Сборка справочника иврита (ТЗ, раздел 8). Только стандартная библиотека.

    python3 tools/dict-build/dict_build.py            # собрать всё
    python3 -m unittest discover tools/dict-build     # проверки

Вход:  data/kaikki-hebrew.jsonl.gz, data/he_50k.txt, data/ulpan-deck.anki2,
       tools/dict-build/ru_llm.tsv (русские переводы от LLM, lemma_ref<TAB>перевод)
       tools/dict-build/ru_plural.tsv (для фраз: lemma_ref<TAB>множественное по-русски<TAB>подходящие прилагательные;
                 «по …» без прилагательных: подпись к форме вместо «Много»)
       tools/dict-build/form_fixes.tsv (поправки к Викисловарю: lemma_ref<TAB>форма<TAB>написание<TAB>огласовки<TAB>чтение;
                 форма «lemma»: поправка к самому слову)
       tools/dict-build/pronouns.tsv (предлоги с местоимением, שלו: написание<TAB>огласовки<TAB>чтение<TAB>перевод)
       tools/dict-build/rare_llm.txt (слова, редкие рядом со своими омонимами, разметка LLM)
Выход: data/out/dictionary.sqlite   справочник для приложения, данных колоды в нём нет
       data/out/deck.json           слова колоды со ссылками на справочник
      data/out/textbook.json       только ссылки, этот файл читает приложение
       data/review/homonyms.csv     спорные омонимы: вписать букву варианта в колонку «выбор»
       data/review/frequency.csv    омонимы, между которыми частота поделена поровну: вписать
                                    буквы редких вариантов в «редкие», «-» если делить верно
       data/review/mismatches.csv   колода и Викисловарь расходятся
       data/review/top1500.csv      первые 1500 слов с переводами

Повторный запуск читает «выбор» и «редкие» и сохраняет их.
"""
import collections
import csv
import gzip
import html
import json
import re
import sqlite3
import unicodedata
from dataclasses import dataclass, field
from pathlib import Path

from reading import reading

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "data"
OUT = DATA / "out"
REVIEW = DATA / "review"
RU_FILE = Path(__file__).with_name("ru_llm.tsv")
PLURAL_FILE = Path(__file__).with_name("ru_plural.tsv")
FIXES_FILE = Path(__file__).with_name("form_fixes.tsv")
PRONOUNS_FILE = Path(__file__).with_name("pronouns.tsv")
RARE_FILE = Path(__file__).with_name("rare_llm.txt")
RARE_WEIGHT = 0.001  # доля редкого слова рядом с обычным омонимом
LETTERS = "ABCDEFGH"

KIND = {"noun": "noun", "adj": "adjective", "verb": "verb"}
SKIP_POS = {"root", "character", "symbol", "suffix", "prefix", "punct"}
PREFIXES = "הובלכשמ"
PERSON = {"first-person", "second-person", "third-person"}
NOT_PLURAL = PERSON | {"possessed-form", "construct", "definite", "canonical", "archaic"}
# Парные предметы, у которых dual служит обычным множественным, хотя в статье есть и plural.
# У слов времени (שנה, יום, שעה) dual значит «два», у них множественное берётся из plural.
PAIRED = {"יד", "רגל", "אוזן", "שן", "כתף", "כנף", "נעל", "קרן", "מותן"}
WEAK_TAGS = {"archaic", "obsolete", "Biblical", "rare", "dated", "historical", "poetic", "literary"}


# ---------- письмо ----------

MARKS = re.compile("[\u0591-\u05bd\u05bf\u05c1-\u05c7]")
HEB = re.compile("[\u05d0-\u05ea]")


def has_vowel_points(s):
    return bool(re.search("[\u05b0-\u05bb\u05c7]", s))


def has_nikud(s):
    """Шурук тоже огласовка: у חוּץ и סוּס других знаков нет."""
    return has_vowel_points(s) or "ו\u05bc" in unicodedata.normalize("NFD", s)


def plain(s):
    """Без огласовок; ־ на конце сопряжённой формы убирается."""
    s = MARKS.sub("", unicodedata.normalize("NFC", s)).replace("׳", "'").replace("״", '"')
    return s.strip().rstrip("\u05be")


def full_plain(s):
    """Как plain, но по правилам письма без огласовок: ֻ → ו, согласные ו и י в середине удвоены."""
    letters = re.findall("([^\u05b0-\u05c7])([\u05b0-\u05c7]*)", unicodedata.normalize("NFC", s))
    out = []
    for i, (ch, marks) in enumerate(letters):
        around = {letters[k][0] for k in (i - 1, i + 1) if 0 <= k < len(letters)}
        inside = 0 < i < len(letters) - 1 and not around & ({"ו"} if ch == "ו" else {"ו", "י"}) and all(HEB.match(c) for c in around)
        vowel = bool(re.search("[\u05b0-\u05b8\u05bb]", marks))
        if inside and vowel and (ch == "ו" or ch == "י" and "\u05bc" in marks):
            out.append(ch)
        out.append(ch)
        if "\u05bb" in marks and not (i + 1 < len(letters) and letters[i + 1][0] == "ו"):
            out.append("ו")
    return plain("".join(out))


def skeleton(s):
    """Ключ для поиска с точностью до י и ו: עפרון = עיפרון."""
    return s[:1] + re.sub("[יו]", "", s[1:])


def only_yv_added(a, b):
    """Одно написание получается из другого только вставкой י и ו."""
    short, long = sorted((a, b), key=len)
    i = 0
    for ch in long:
        if i < len(short) and short[i] == ch:
            i += 1
        elif ch not in "יו":
            return False
    return i == len(short)


VOWEL = {"\u05b7": "a", "\u05b8": "a", "\u05b2": "a", "\u05b5": "e", "\u05b6": "e", "\u05b1": "e",
         "\u05b4": "i", "\u05b9": "o", "\u05ba": "o", "\u05b3": "o", "\u05c7": "o", "\u05bb": "u"}


def vowels(s):
    """Последовательность согласных со звуком гласной; тихие י и ו пропущены."""
    out = []
    for m in re.finditer("([\u05d0-\u05ea])([\u05b0-\u05c7]*)", unicodedata.normalize("NFD", s)):
        letter, marks = m.groups()
        v = next((VOWEL[c] for c in marks if c in VOWEL), "")
        if letter == "ו" and out and not out[-1][1] and (v == "o" or marks == "\u05bc"):
            out[-1][1] = v or "u"
        elif letter in "יו" and not v and "\u05b0" not in marks:
            continue
        else:
            out.append([letter.translate(str.maketrans("ךםןףץ", "כמנפצ")), v])
    return out


def ending(p):
    return "ות" if p.endswith("ות") else "ים" if p.endswith(("ים", "ין")) else ""


def vowels_change(sing, plur):
    """פֶּרַח → פְּרָחִים: основа звучит иначе. None, если огласовок нет."""
    if not (has_nikud(sing) and has_nikud(plur)):
        return None
    a, b = vowels(sing), vowels(plur)[:-1]
    p = plain(sing)
    if p.endswith("ה") or (p.endswith("ת") and len(b) < len(a)):
        a = a[:-1]
    if not a or len(a) != len(b):
        return True
    a[-1][1] = b[-1][1] = ""
    return a != b


def is_exception(gender, plurals, dual=False):
    """Раздел 6. None: данных мало, вопрос фразой не создавать."""
    ends = {ending(p) for p in plurals}
    if gender not in ("m", "f") or not ends or "" in ends:
        return None
    if dual or len(ends) == 2:
        return False
    return ends != {"ים" if gender == "m" else "ות"}


# ---------- Викисловарь ----------

@dataclass
class Form:
    tag: str
    plain: str
    vocalized: str = ""
    role: str = "extra"  # shown: показывать; extra: только узнавать; spelling: другое написание
    reading: str = ""  # задано поправкой, иначе вычисляется
    was: str = ""  # неверные огласовки до поправки: по ним приложение узнаёт форму в заведённых карточках


@dataclass
class Lemma:
    ref: str
    word: str
    pos: str
    kind: str
    plain: str
    vocalized: str
    romanization: str
    gender: str
    glosses: list
    weak: bool
    etymology: str
    forms: list = field(default_factory=list)
    is_exception: object = None
    vowel_change: object = None
    share: float = 0.0
    ambiguous: bool = False
    rank: object = None
    reading: str = ""  # задано поправкой, иначе вычисляется

    def shown(self, tag):
        return [f for f in self.forms if f.tag == tag and f.role == "shown"]


def paired_forms(raw):
    """Соседние «без огласовок» и «с огласовками» с одними тегами это одна форма."""
    out, i = [], 0
    raw = [dict(f, form=part) for f in raw
           if HEB.search(f.get("form", "")) and not re.search("[A-Za-z]", f["form"])  # «אל + Second person…»
           for part in f["form"].split(" \\ ")]  # «ניגש \ נִגָּשׁ»: два написания в одной строке
    while i < len(raw):
        f, tags = raw[i], set(raw[i].get("tags", []))
        nxt = raw[i + 1] if i + 1 < len(raw) else None
        if not has_nikud(f["form"]) and nxt and has_nikud(nxt["form"]) and set(nxt.get("tags", [])) == tags \
                and skeleton(plain(f["form"])) == skeleton(plain(nxt["form"])):
            out.append((plain(f["form"]), nxt["form"], tags, f.get("source", "")))
            i += 2
            continue
        voc = f["form"] if has_nikud(f["form"]) else ""
        out.append((full_plain(f["form"]), voc, tags, f.get("source", "")))
        i += 1
    return out


def dedupe(forms):
    """Одна форма на написание; вариант с огласовками важнее."""
    seen = {}
    for p, v in forms:
        key = next((k for k in seen if only_yv_added(k, p)), p)
        old = seen.get(key)
        if old is None:
            seen[p] = v
        elif v and not old:
            seen[key] = v
    return list(seen.items())


def noun_plurals(word, gender, forms):
    """Множественное и признак того, что это dual (ловушки 2, 3, 4)."""
    def pick(source, need):
        other = {"m": "feminine", "f": "masculine"}.get(gender)
        return [(p, v) for p, v, tags, src in forms
                if (src == "declension") == source and need in tags and not tags & NOT_PLURAL
                and not (other in tags and not ("masculine" in tags and "feminine" in tags))]

    def merged(need):
        head, table = pick(False, need), pick(True, need)
        if not head:
            return dedupe(table)
        return [(p, v or next((tv for tp, tv in table if tv and only_yv_added(tp, p)), "")) for p, v in dedupe(head)]

    plural, dual = merged("plural"), merged("dual")
    if dual and (not plural or word in PAIRED):
        return dual[:1], True
    return plural, False


def present_tag(tags):
    if "present" not in tags or tags & PERSON:
        return None
    number = "p" if "plural" in tags else "s"
    if "feminine" in tags and "masculine" not in tags:
        return "present_f" + number
    return "present_m" + number if "masculine" in tags else None


def adjective_tag(tags):
    if tags & (NOT_PLURAL | {"class", "romanization"}):
        return None
    if "plural" in tags:
        return "fp" if "feminine" in tags else "mp" if "masculine" in tags else None
    return "fs" if tags == {"feminine"} else None


def clean_gloss(s):
    return re.sub(r"\s+", " ", s).strip()


def parse_entry(d):
    """Статья → Lemma. Чужие формы и варианты написания разбираются отдельно."""
    raw = [f for f in d.get("forms", []) if "class" not in f.get("tags", [])]
    forms = paired_forms(raw)
    canon = [(p, v, t) for p, v, t, _ in forms if "canonical" in t]
    ctags = set().union(*(t for _, _, t in canon)) if canon else set()
    voc = next((v for _, v, _ in canon if has_vowel_points(v)), next((v for _, v, _ in canon if v), "")).rstrip("\u05be")
    g = ("m" if "masculine" in ctags else "") + ("f" if "feminine" in ctags else "")
    word = plain(d["word"])
    senses = [s for s in d["senses"] if s.get("glosses")]
    lem = Lemma(
        ref="", word=word, pos=d["pos"], kind=KIND.get(d["pos"], "other"), plain=word, vocalized=voc,
        romanization=next((f["form"] for f in raw if "romanization" in f.get("tags", [])), ""),
        gender=g if d["pos"] in ("noun", "name") else "",
        glosses=[clean_gloss(s["glosses"][-1]) for s in senses],
        weak=bool(senses) and all(WEAK_TAGS & set(s.get("tags", [])) for s in senses),
        etymology=str(d.get("etymology_number") or ""))
    add = lambda tag, p, v="", role="extra": lem.forms.append(Form(tag, p, v.rstrip("\u05be"), role))

    if lem.pos == "noun" and "plural" not in ctags and "dual" not in ctags:
        plurals, dual = noun_plurals(word, g, forms)
        for p, v in plurals:
            add("plural", p, v, "shown")
        lem.is_exception = is_exception(g, [p for p, _ in plurals], dual)
        if plurals and lem.is_exception is False and not dual and len(plurals) == 1:
            lem.vowel_change = vowels_change(voc, plurals[0][1])

    for p, v, tags, src in forms:
        if "canonical" in tags or tags & {"passive", "active", "noun-from-verb"}:
            continue  # страдательный залог и отглагольное имя это другие слова
        if "alternative" in tags:
            add("spelling", p, v, "spelling")
        elif lem.pos == "verb" and present_tag(tags):
            add(present_tag(tags), p, v, "shown")
        elif lem.pos == "verb" and ("infinitive" in tags or (src == "conjugation" and "error-unrecognized-form" in tags)):
            if p.startswith("ל"):  # ловушка 8
                add("infinitive", p, v, "shown")
        elif lem.pos == "adj" and adjective_tag(tags):
            add(adjective_tag(tags), p, v, "shown")
        elif tags == {"feminine"} or tags == {"masculine"}:
            continue  # пара по роду (כלב и כלבה) это отдельное слово
        elif tags and not tags & {"error-unrecognized-form", "pausal", "abbreviation"}:
            add("+".join(sorted(tags)), p, v)
    return lem


def finish(lem):
    """Убрать повторы; у глагола начальная форма: он, настоящее время."""
    best = {}
    for f in lem.forms:
        key = (f.tag, f.plain) if f.role == "shown" else (f.role, f.plain, f.vocalized)
        old = best.get(key)
        if old is None or (f.vocalized and not old.vocalized):
            best[key] = f
    lem.forms = list(best.values())
    # Краткое написание той же показываемой формы (לכתב рядом с לכתוב) только для поиска.
    for tag in {f.tag for f in lem.forms if f.role == "shown" and f.tag != "plural"}:
        same = lem.shown(tag)
        for f in same[1:]:
            if only_yv_added(f.plain, same[0].plain):
                f.role = "spelling"
                same[0].vocalized = same[0].vocalized or f.vocalized
                if len(f.plain) > len(same[0].plain):
                    f.plain, same[0].plain = same[0].plain, f.plain
    if lem.kind == "verb" and lem.shown("present_ms"):
        lem.forms.append(Form("past_3ms", lem.word, lem.vocalized))
        base = lem.shown("present_ms")[0]
        lem.plain, lem.vocalized = base.plain, base.vocalized or lem.vocalized
    known = {f.plain for f in lem.forms} | {lem.plain, lem.word}
    for v in [lem.vocalized] + [f.vocalized for f in lem.forms]:
        for p in (plain(v), full_plain(v)):
            if v and p not in known:
                known.add(p)
                lem.forms.append(Form("spelling", p, "", "spelling"))


def load_lemmas(path):
    lemmas, aliases, inflected = [], [], []
    with gzip.open(path, "rt", encoding="utf-8") as fh:
        for line in fh:
            d = json.loads(line)
            if d["pos"] in SKIP_POS or not HEB.search(d["word"]):
                continue
            senses = [s for s in d["senses"] if s.get("glosses")]
            if not senses:
                continue
            for s in senses:  # «to-infinitive of הָיָה»: форма, которую выгрузка не пометила
                m = re.match(r"(?:[Tt]o-infinitive|.*(?:participle|tense|form)) of ([\u0590-\u05ff]+)", s["glosses"][-1])
                if m and not s.get("form_of") and not s.get("alt_of"):
                    s["form_of"] = [{"word": m[1]}]
            if all(s.get("form_of") for s in senses):
                inflected.append((d, senses))
            elif all(s.get("alt_of") and {"misspelling", "alternative"} & set(s.get("tags", [])) for s in senses):
                aliases.append((d, senses))
            else:
                lemmas.append(parse_entry(d))
    index = collections.defaultdict(list)
    for lem in lemmas:
        for key in {lem.word, lem.vocalized}:
            index[key].append(lem)

    def targets(d, refs):
        found = []
        for r in refs:
            hits = index.get(r["word"]) or index.get(plain(r["word"])) or []
            same = [h for h in hits if h.pos == d["pos"]]
            found += same or hits
        return {id(x): x for x in found}.values()

    def orphan(d):
        lem = parse_entry(d)
        lemmas.append(lem)

    for d, senses in aliases:
        forms = paired_forms(d.get("forms", []))
        voc = next((v for _, v, t, _ in forms if "canonical" in t and v), "")
        hits = list(targets(d, [r for s in senses for r in s["alt_of"]]))
        exact = [h for h in hits if voc and vowels(h.vocalized) == vowels(voc)]
        for h in exact or hits:
            h.forms.append(Form("spelling", plain(d["word"]), "", "spelling"))
        if not hits:
            orphan(d)
    for d, senses in inflected:
        forms = paired_forms(d.get("forms", []))
        voc = next((v for _, v, t, _ in forms if "canonical" in t and v), "")
        any_hit = False
        for s in senses:
            tags = set(s.get("tags", [])) - {"form-of"}
            for h in targets(d, s["form_of"]):
                any_hit = True
                tag = present_tag(tags) if h.pos == "verb" else None
                if tag and not h.shown(tag):
                    h.forms.append(Form(tag, plain(d["word"]), voc, "shown"))
                else:
                    h.forms.append(Form("+".join(sorted(tags)) or "form", plain(d["word"]), voc))
        if not any_hit:
            orphan(d)
    seen = collections.Counter()
    for lem in lemmas:
        # На ссылках держатся карточки. Когда их давали, шурук за огласовку не считался, так и остаётся.
        base = f"{lem.word}:{lem.pos}:{lem.vocalized if has_vowel_points(lem.vocalized) else ''}"
        seen[base] += 1
        lem.ref = base if seen[base] == 1 else f"{base}#{seen[base]}"
        finish(lem)
    return lemmas


def extra_lemmas(path, lemmas):
    """Слова, которые в Викисловаре только упомянуты в чужой статье: סופרת у סופר, שלו у של.

    В частотах и колоде не участвуют, нужны для сверки прочитанного с фото."""
    taken = {p for x in lemmas if x.pos == "noun" for p in [x.plain, x.word, *(f.plain for f in x.forms if f.role == "spelling")]}
    refs, out = {x.ref for x in lemmas}, {}
    with gzip.open(path, "rt", encoding="utf-8") as fh:
        for d in map(json.loads, fh):
            glosses = [clean_gloss(s["glosses"][-1]) for s in d["senses"] if s.get("glosses")]
            if d["pos"] != "noun" or not glosses:
                continue
            for p, voc, tags, _ in paired_forms([f for f in d.get("forms", []) if "class" not in f.get("tags", [])]):
                if tags != {"feminine"} or p in taken:
                    continue
                voc = voc.rstrip("\u05be")
                if voc and not form_reading(Form("", p, voc, "shown")):
                    voc = ""  # огласовано не до конца
                ref = f"{p}:noun:{voc}"
                if ref not in refs and ref not in out:
                    out[ref] = Lemma(ref, p, "noun", "noun", p, voc, "", "f", glosses, False, "")
    for p, voc, says, _ in read_pronouns():
        ref = f"{p}:prep:{voc}"
        if ref in refs:  # уже есть отдельной статьёй, ей хватит перевода
            continue
        out[ref] = Lemma(ref, p, "prep", "other", p, voc, "", "", [], False, "", reading=says)
    for lem in out.values():
        finish(lem)
    return list(out.values())


# ---------- поиск и частоты ----------

class Index:
    def __init__(self, lemmas):
        self.exact = collections.defaultdict(dict)
        self.main = collections.defaultdict(dict)  # без вариантов написания
        self.skel = collections.defaultdict(dict)
        for lem in lemmas:
            for p in {lem.plain, lem.word}:
                self.exact[p][lem.ref] = self.main[p][lem.ref] = lem
                self.skel[skeleton(p)][lem.ref] = (lem, p)
            for f in lem.forms:
                self.exact[f.plain][lem.ref] = lem
                if f.role != "spelling":
                    self.main[f.plain][lem.ref] = lem

    def find(self, word):
        return list(self.exact.get(word, {}).values())

    def find_loose(self, word):
        return [lem for lem, p in self.skel.get(skeleton(word), {}).values() if only_yv_added(p, word)]

    def find_with_prefixes(self, word, is_rare=lambda x: False):
        """Точное совпадение, затем снимать приставки по одной (не больше трёх).

        Совпало только редкое слово (שאת «опухоль») → искать дальше: ש + את.
        Совпало только краткое написание (לבית как לביית) → оно не мешает разбору с приставкой."""
        fallback = None
        for cut in range(4):
            rest = word[cut:]
            if cut and (word[cut - 1] not in PREFIXES or len(rest) < 2):
                break
            hits = list(self.main.get(rest, {}).values())
            if hits and not all(map(is_rare, hits)):
                return hits, cut
            if hits and fallback is None:
                fallback = hits, cut
        if fallback:
            return fallback
        return self.find(word), 0


def apply_frequency(lemmas, index, path, rare=frozenset(), local=frozenset()):
    """Частота делится между омонимами поровну, но редким и устаревшим достаётся RARE_WEIGHT.

    rare: слова, редкие везде; local: пары (написание, слово), редкие только в этом написании."""
    total = missed = 0
    contested = collections.Counter()
    groups = {}
    is_rare = lambda x: x.weak or x.ref in rare
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            word, n = line.rsplit(" ", 1)
            n = int(n)
            total += n
            hits, cut = index.find_with_prefixes(plain(word), is_rare)
            if not hits:
                missed += n
                continue
            key = plain(word)[cut:]
            weights = [RARE_WEIGHT if is_rare(x) or (key, x.ref) in local else 1 for x in hits]
            for lem, w in zip(hits, weights):
                lem.share += n * w / sum(weights)
                lem.ambiguous |= len(hits) > 1
            common = [x for x, w in zip(hits, weights) if w == 1 and x.pos != "name"]
            if len({tuple(map(tuple, vowels(x.vocalized))) for x in common if x.vocalized}) > 1:
                contested[key] += n
                groups[key] = common
    ranked = sorted((x for x in lemmas if x.share and x.pos != "name"), key=lambda x: (-x.share, x.ref))
    for i, lem in enumerate(ranked, 1):
        lem.rank = i
    return ranked, 1 - missed / total, [(w, n, groups[w]) for w, n in contested.most_common()]


# ---------- колода ----------

STOP = {"to", "a", "an", "the", "be", "of", "or", "and", "in", "on", "for", "with", "by", "is", "it", "one", "someone",
        "something", "sb", "sth", "f", "m", "s", "pl", "used", "that", "who", "as", "at", "from", "state", "being"}


def stem(w):
    for suf in ("ing", "ies", "es", "s", "ed"):
        if w.endswith(suf) and len(w) - len(suf) >= 3:
            return w[:-len(suf)] + ("y" if suf == "ies" else "")
    return w


def tokens(s):
    words = re.findall(r"[a-z]+", re.sub(r"\([^)]*\)", " ", s.lower()))
    return {stem(w) for w in words if w not in STOP} or set(words)


def parts(s):
    s = re.sub(r"\([^)]*\)", " ", s)
    return [t for t in (frozenset(tokens(p)) for p in re.split(r"[,;/:]| or ", s)) if t]


def gloss_score(english, glosses):
    """3: значение совпало целиком, 1: общее слово, 0.5: общее слово в скобках, 0: ничего общего."""
    mine, my_tokens, best = set(parts(english)), tokens(english), 0
    for g in glosses:
        if mine & set(parts(g)):
            return 3
        if my_tokens & tokens(g):
            best = 1
        elif my_tokens & tokens(re.sub("[()]", " ", g)):
            best = max(best, 0.5)
    return best


def latin_key(s):
    s = "".join(c for c in unicodedata.normalize("NFD", s.lower()) if c.isalpha() and c.isascii())
    for a, b in (("kh", "h"), ("ch", "h"), ("tz", "z"), ("ts", "z"), ("q", "k"), ("w", "v"), ("ph", "f"),
                 ("ey", "e"), ("ei", "e"), ("y", "i"), ("ii", "i"), ("j", "i")):
        s = s.replace(a, b)
    return re.sub(r"(.)\1", r"\1", s).rstrip("h") or s


def load_deck(path):
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    rows = con.execute("select id, flds, tags from notes order by id").fetchall()
    con.close()
    out = []
    for nid, flds, tags in rows:
        heb, _, back = flds.partition("\x1f")
        text = lambda s: re.sub(r"[ \xa0]+", " ", html.unescape(re.sub(r"<[^>]+>", " ", s))).strip()
        lines = [text(x) for x in re.split(r"<div>|<br\s*/?>|</div>", back)]
        lines = [x for x in lines if x]
        tagset = set(tags.split())
        spellings = [plain(x).rstrip("!?.") for x in text(heb).split(",") if x.strip()]
        if len(spellings) > 1 and spellings[1].startswith("ל") and "to " in " ".join(lines[1:]).lower():
            tagset.add("verb")  # «מתגייס, להתגייס» без тега глагола
        out.append({
            "id": nid, "spellings": spellings,
            "translit": lines[0] if lines else "", "en": "; ".join(lines[1:]),
            "pos": ["verb"] if len(spellings) > 1 and "verb" in tagset else [t for t in ("noun", "adjective", "verb", "adverb", "preposition", "conjunction", "pronoun") if t in tagset],
            "gender": "m" if "male" in tagset else "f" if "female" in tagset else ""})
    return out


DECK_POS = {"noun": {"noun", "name"}, "adjective": {"adj"}, "verb": {"verb"}, "adverb": {"adv"},
            "preposition": {"prep"}, "conjunction": {"conj"}, "pronoun": {"pron"}}


def same_card(a, b):
    """Для карточки статьи неразличимы: то же чтение, род и множественное."""
    if (a.plain, vowels(a.vocalized)) != (b.plain, vowels(b.vocalized)):
        return False
    if a.kind != b.kind:  # «итальянский» и «итальянец»: чтение одно, спорить не о чем
        return "verb" not in (a.kind, b.kind) or {a.kind, b.kind} == {"verb", "adjective"}
    return (a.gender, [f.plain for f in a.shown("plural")]) == (b.gender, [f.plain for f in b.shown("plural")])


def choose(row, index):
    """→ (статья или None, варианты, причина). Причина пустая, если выбор уверенный."""
    head = row["spellings"][0]
    cands = [c for c in index.find(head) if head in (c.plain, c.word)]
    verb_pair = row["pos"] == ["verb"] and len(row["spellings"]) > 1
    for key in row["spellings"][:2] if verb_pair else [head]:
        cands += [c for c in index.find(key) if c not in cands]
    want = latin_key(re.split(r"[,/]", row["translit"])[0])
    # Неточное написание (ловушка 7) принимать только с подтверждением чтением и переводом.
    cands = cands or [c for c in index.find_loose(head)
                      if latin_key(c.romanization) == want and gloss_score(row["en"], c.glosses)]
    allowed = set().union(*(DECK_POS[p] for p in row["pos"])) if row["pos"] else None
    cands = [c for c in cands if allowed is None or c.pos in allowed or gloss_score(row["en"], c.glosses)]
    if not cands:
        return None, [], "нет в Викисловаре"

    def score(c):
        return (gloss_score(row["en"], c.glosses),
                allowed is None or c.pos in allowed,
                latin_key(c.romanization) == want or any(
                    f.role == "shown" and c.kind == "verb"
                    and f.plain == (row["spellings"][1] if verb_pair else head) for f in c.forms),
                head in (c.plain, c.word),
                not c.weak)

    ranked = sorted(cands, key=score, reverse=True)
    top, s = ranked[0], score(ranked[0])
    rivals = [c for c in ranked[1:] if not same_card(c, top)]
    if not rivals:
        return top, ranked, "" if s[0] or (s[1] and s[2]) else "перевод не совпал"
    r = max(score(c) for c in rivals)
    if s[0] and (s[0], s[1], s[2]) > (r[0], r[1], r[2]) and (s[0] > r[0] or s[1] > r[1] or s[2] > r[2]):
        # Перевод совпал лишь частично, а чтение подходит другому слову: сомнение.
        better_reading = not s[2] and any(score(c)[1] and score(c)[2] for c in rivals)
        if s[0] == 3 or (s[1] and not better_reading):
            return top, ranked, ""
    plausible = [c for c in ranked if score(c)[0]] or [c for c in ranked if score(c)[1]] or ranked
    return top, plausible if len(plausible) > 1 else ranked, "омоним"


def mismatches(row, lem):
    out = []
    if lem.kind == "noun" and row["gender"] and lem.gender in ("m", "f") and row["gender"] != lem.gender:
        out.append(("род", row["gender"], lem.gender))
    if lem.kind == "noun" and len(row["spellings"]) > 1 and ending(row["spellings"][1]) \
            and row["spellings"][1][0] == row["spellings"][0][0]:
        ours = [f.plain for f in lem.shown("plural")]
        if ours and not any(only_yv_added(p, row["spellings"][1]) for p in ours):
            out.append(("множественное", row["spellings"][1], " / ".join(ours)))
    if row["spellings"][0] not in {lem.plain, lem.word} | {f.plain for f in lem.forms}:
        out.append(("написание", row["spellings"][0], lem.plain))
    return out


# ---------- вывод ----------

SCHEMA = """
create table lemma(id integer primary key, ref text unique not null, kind text not null, pos text not null,
  plain text not null, vocalized text, romanization text, gender text, en text not null, ru text,
  reading text, is_exception integer, vowel_change integer, rank integer, freq_ambiguous integer not null,
  ru_plural text, adjectives text, was_reading text);
create table form(lemma_id integer not null references lemma(id), tag text not null, plain text not null,
  vocalized text, reading text, role text not null check(role in ('shown','extra','spelling')), was text);
create table meta(key text primary key, value text);
"""


def lemma_reading(x):
    return x.reading or computed_reading(x)


def computed_reading(x):
    if x.pos == "noun" and x.gender == "f" and not x.romanization:
        return form_reading(Form("", x.plain, x.vocalized, "shown")) if " " not in x.vocalized else reading(x.vocalized)
    # У глагола латинское чтение относится к прошедшему времени.
    return reading(x.vocalized, rule="last") if x.kind == "verb" else reading(x.vocalized, x.romanization)


def form_reading(f):
    if f.role != "shown":
        return None
    if f.reading:
        return f.reading
    segol = re.search("[\u05b6\u05b7][\u05b0-\u05c7]*(ת|יִם)$", unicodedata.normalize("NFD", f.vocalized or ""))
    return reading(f.vocalized, rule="segol" if segol else "last")


def write_textbook(path, deck, ru):
    """Слова курса для приложения: только ссылки на справочник, без текста колоды."""
    refs = {row["lemmaRef"] for row in deck if row["lemmaRef"] and not row["needsCheck"] and ru.get(row["lemmaRef"])}
    path.write_text(json.dumps(sorted(refs), ensure_ascii=False), encoding="utf-8")


def write_sqlite(path, lemmas, ru, plurals):
    tmp = path.with_suffix(".tmp")
    tmp.unlink(missing_ok=True)
    con = sqlite3.connect(tmp)
    con.executescript(SCHEMA)
    b = lambda x: None if x is None else int(x)
    for i, x in enumerate(lemmas, 1):
        con.execute("insert into lemma values(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", (
            i, x.ref, x.kind, x.pos, x.plain, x.vocalized or None, x.romanization or None, x.gender or None,
            json.dumps(x.glosses, ensure_ascii=False), ru.get(x.ref), lemma_reading(x), b(x.is_exception), b(x.vowel_change),
            x.rank, int(x.ambiguous), *plurals.get(x.ref, (None, None)),
            computed_reading(x) if x.reading and x.pos != "prep" else None))
        con.executemany("insert into form values(?,?,?,?,?,?,?)",
                        [(i, f.tag, f.plain, f.vocalized or None, form_reading(f), f.role, f.was or None) for f in x.forms])
    con.executemany("insert into meta values(?,?)", [
        ("sources", "Wiktionary via kaikki.org (CC BY-SA 4.0); hermitdave/FrequencyWords (CC BY-SA 4.0)")])
    con.executescript("create index lemma_plain on lemma(plain); create index lemma_rank on lemma(rank);"
                      "create index form_plain on form(plain); create index form_lemma on form(lemma_id);")
    con.commit()
    con.execute("vacuum")
    con.close()
    tmp.replace(path)


def write_csv(path, header, rows):
    with open(path, "w", newline="", encoding="utf-8-sig") as fh:  # BOM: чтобы Excel узнал UTF-8
        w = csv.writer(fh)
        w.writerow(header)
        w.writerows(rows)


def describe(x):
    bits = [x.vocalized or x.plain, x.romanization, {"m": "м", "f": "ж", "mf": "м/ж"}.get(x.gender, ""),
            x.pos, "мн. " + " / ".join(f.vocalized or f.plain for f in x.shown("plural")) if x.shown("plural") else "",
            "; ".join(g[:60] for g in x.glosses[:3])]
    return " | ".join(b for b in bits if b)


def read_choices(path):
    if not path.exists():
        return {}
    with open(path, newline="", encoding="utf-8-sig") as fh:
        return {r["id"]: r for r in csv.DictReader(fh) if r["выбор"].strip()}


def read_ru():
    if not RU_FILE.exists():
        return {}
    lines = RU_FILE.read_text(encoding="utf-8").splitlines()
    return dict(x.split("\t", 1) for x in lines if "\t" in x)


def read_pronouns():
    return [x.split("\t") for x in PRONOUNS_FILE.read_text(encoding="utf-8").splitlines() if x]


def read_plurals():
    lines = PLURAL_FILE.read_text(encoding="utf-8").splitlines()
    return {ref: (plural, adjectives) for ref, plural, adjectives in (x.split("\t") for x in lines if x)}


def apply_fixes(lemmas):
    by_ref = {x.ref: x for x in lemmas}
    for line in FIXES_FILE.read_text(encoding="utf-8").splitlines():
        ref, tag, spelling, vocalized, says = line.split("\t")
        if tag == "lemma":
            if ref not in by_ref:
                raise SystemExit(f"form_fixes.tsv: нет такого слова, {ref}")
            by_ref[ref].vocalized, by_ref[ref].reading = vocalized, says
            continue
        found = [f for f in by_ref[ref].shown(tag) if f.plain == spelling] if ref in by_ref else []
        if len(found) != 1:
            raise SystemExit(f"form_fixes.tsv: нет такой формы, {ref} {spelling}")
        form = found[0]
        form.was = form.vocalized if form.vocalized != vocalized else ""
        form.vocalized, form.reading = vocalized, says


def read_frequency_review(path):
    """→ (сохранённые строки по слову, пары (написание, слово) с малой долей)."""
    if not path.exists():
        return {}, set()
    with open(path, newline="", encoding="utf-8-sig") as fh:
        rows = {r["слово"]: r for r in csv.DictReader(fh) if r["редкие"].strip()}
    local = set()
    for word, r in rows.items():
        refs = r["ссылки"].split(" ;; ")
        for ch in re.sub(r"[\s,;]", "", r["редкие"].upper()):
            if ch == "-":
                continue
            if ch not in LETTERS[:len(refs)]:
                raise SystemExit(f"frequency.csv, {word}: непонятная буква «{ch}»")
            local.add((word, refs[LETTERS.index(ch)]))
    return rows, local


def write_frequency_review(path, saved, contested):
    header = ["редкие", "слово", "встречается", *LETTERS, "ссылки"]
    rows = [[r[h] for h in header] for r in saved.values()]
    for word, n, options in [c for c in contested if c[0] not in saved][:100]:
        options = options[:len(LETTERS)]
        rows.append(["", word, n, *[describe(o) for o in options], *[""] * (len(LETTERS) - len(options)),
                     " ;; ".join(o.ref for o in options)])
    write_csv(path, header, sorted(rows, key=lambda r: -int(r[2])))


def build():
    OUT.mkdir(exist_ok=True)
    REVIEW.mkdir(exist_ok=True)
    lemmas = load_lemmas(DATA / "kaikki-hebrew.jsonl.gz")
    extra = extra_lemmas(DATA / "kaikki-hebrew.jsonl.gz", lemmas)
    apply_fixes(lemmas + extra)
    index = Index(lemmas)
    saved, local = read_frequency_review(REVIEW / "frequency.csv")
    rare = set(RARE_FILE.read_text(encoding="utf-8").split("\n")) - {""}
    unknown = rare - {x.ref for x in lemmas}
    if unknown:
        print("нет в справочнике, пропущены:", *sorted(unknown))
    ranked, covered, contested = apply_frequency(lemmas, index, DATA / "he_50k.txt", rare, local)
    write_frequency_review(REVIEW / "frequency.csv", saved, contested)
    ru = read_ru()
    pronouns = {f"{p}:prep:{voc}": text for p, voc, _, text in read_pronouns()}
    write_sqlite(OUT / "dictionary.sqlite", lemmas + extra, {**pronouns, **ru}, read_plurals())

    choices = read_choices(REVIEW / "homonyms.csv")
    by_ref = {x.ref: x for x in lemmas}
    deck, homonyms, wrong, stats = [], [], [], collections.Counter()
    for row in load_deck(DATA / "ulpan-deck.anki2"):
        lem, options, why = choose(row, index)
        phrase = " " in row["spellings"][0]
        # Фразы без статьи берутся как есть (ТЗ, раздел 8), это не повод для проверки.
        check = [why] if why and not (phrase and not lem) else []
        if why == "омоним":
            options = options[:len(LETTERS)]
            saved = choices.get(str(row["id"]), {})
            pick = saved.get("выбор", "").strip().upper()
            refs = saved.get("ссылки", "").split(" ;; ")
            if pick == "-":
                lem, check = None, []
            elif pick and pick in LETTERS[:len(refs)] and refs[LETTERS.index(pick)] in by_ref:
                lem, check = by_ref[refs[LETTERS.index(pick)]], []
            elif pick:
                raise SystemExit(f"homonyms.csv, id {row['id']}: непонятный выбор «{pick}»")
            if pick:  # варианты в строке не переставлять: буква относится к ним
                options = [by_ref[r] for r in refs if r in by_ref]
            cells = [describe(o) for o in options] + [""] * (len(LETTERS) - len(options))
            homonyms.append([row["id"], pick, ", ".join(row["spellings"]), row["translit"], row["en"],
                             " ".join(row["pos"]), row["gender"], *cells, " ;; ".join(o.ref for o in options)])
        diffs = mismatches(row, lem) if lem and not check else []
        for what, theirs, ours in diffs:
            check.append(f"{what}: колода {theirs}, Викисловарь {ours}")
            wrong.append([row["id"], ", ".join(row["spellings"]), row["en"], what, theirs, ours, lem.ref])
        if why == "перевод не совпал":
            wrong.append([row["id"], ", ".join(row["spellings"]), row["en"], "перевод", row["en"],
                          "; ".join(g[:60] for g in lem.glosses[:3]), lem.ref])
        stats["фразы" if phrase else "слова"] += 1
        stats[("фразы: " if phrase else "слова: ") + (why or "найдено")] += 1
        deck.append({**row, "lemmaRef": lem.ref if lem else None, "needsCheck": check or None})
    (OUT / "deck.json").write_text(json.dumps(deck, ensure_ascii=False, indent=1), encoding="utf-8")
    write_textbook(OUT / "textbook.json", deck, ru)
    write_csv(REVIEW / "homonyms.csv", ["id", "выбор", "иврит", "транслит", "английский", "часть речи", "род",
                                        *LETTERS, "ссылки"], homonyms)
    write_csv(REVIEW / "mismatches.csv", ["id", "иврит", "английский", "что", "колода", "Викисловарь", "ссылка"], wrong)
    write_csv(REVIEW / "top1500.csv", ["ранг", "иврит", "огласовки", "чтение", "часть речи", "русский (LLM)",
                                       "английский", "частота поделена", "ссылка"],
              [[x.rank, x.plain, x.vocalized, x.romanization, x.pos, ru.get(x.ref, ""),
                "; ".join(g[:80] for g in x.glosses[:3]), "да" if x.ambiguous else "", x.ref] for x in ranked[:1500]])
    print(f"статей {len(lemmas)}, частоты покрыты на {covered:.1%}")
    print(f"исключений {sum(x.is_exception is True for x in lemmas)}, без перевода в top1500: "
          f"{sum(x.ref not in ru for x in ranked[:1500])}")
    print(dict(stats))
    print(f"спорных омонимов {len(homonyms)}, расхождений {len(wrong)}")


if __name__ == "__main__":
    build()
