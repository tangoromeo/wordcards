"""Чтение русскими буквами по огласовкам: תְּמוּנָה → тмуна́.

Ударение берётся из латинского чтения Викисловаря, если гласные совпали.
У глаголов там прошедшее время, поэтому для них ударение ставится по правилу.
"""
import unicodedata

SHVA, HATAF_E, HATAF_A, HATAF_O = "\u05b0", "\u05b1", "\u05b2", "\u05b3"
HIRIQ, TSERE, SEGOL, PATAH, QAMATS = "\u05b4", "\u05b5", "\u05b6", "\u05b7", "\u05b8"
HOLAM, HOLAM_VAV, QUBUTS, QATAN = "\u05b9", "\u05ba", "\u05bb", "\u05c7"
DAGESH, SIN = "\u05bc", "\u05c2"
VOWELS = {HATAF_E: "э", HATAF_A: "а", HATAF_O: "о", HIRIQ: "и", TSERE: "э", SEGOL: "э", PATAH: "а",
          QAMATS: "а", HOLAM: "о", HOLAM_VAV: "о", QUBUTS: "у", QATAN: "о"}
CONSONANTS = dict(zip("אבגדהוזחטיכךלמםנןסעפףצץקרשת",
                      ["", "в", "г", "д", "h", "в", "з", "х", "т", "й", "х", "х", "л", "м", "м", "н", "н",
                       "с", "", "ф", "ф", "ц", "ц", "к", "р", "ш", "т"]))
HARD = {"ב": "б", "כ": "к", "ך": "к", "פ": "п", "ף": "п"}
GERESH = {"ג": "дж", "ז": "ж", "צ": "ч", "ץ": "ч"}
ACUTE = "\u0301"
WEAK = "ə"  # э на месте шва: в латинском чтении его обычно нет (m'norá)
LATIN = {"a": "а", "e": "э", "i": "и", "o": "о", "u": "у"}


def units(word):
    out = []
    for ch in unicodedata.normalize("NFD", word):
        if "\u05d0" <= ch <= "\u05ea":
            out.append([ch, set()])
        elif ch in "'׳" and out:
            out[-1][1].add("'")
        elif out:
            out[-1][1].add(ch)
    return out


def syllables(word, double_shva=True):
    """Список звуков; гласные отдельными элементами. None: огласовок не хватает."""
    u, out = units(word), []

    def vowel_of(marks):
        return next((VOWELS[m] for m in marks if m in VOWELS), None)

    furtive = False
    for i, (ch, marks) in enumerate(u):
        last, prev = i == len(u) - 1, u[i - 1] if i else None
        vowel, bare_before = vowel_of(marks), prev is not None and vowel_of(prev[1]) is None and SHVA not in prev[1]
        prev_is_mater = prev is not None and prev[0] == "ו" and out and out[-1] in "оу" and vowel_of(prev[1]) in (None, "о")
        if ch == "ו" and marks & {HOLAM, HOLAM_VAV} and (bare_before and not prev_is_mater):
            out.append("о")
            continue
        if ch == "ו" and DAGESH in marks and vowel is None and SHVA not in marks and (i == 0 or bare_before and not prev_is_mater):
            out.append("у")
            continue
        if ch == "ו" and not marks and out and out[-1] == "о":
            continue
        if vowel is None and SHVA not in marks:
            if ch in "אע" or ch == "ה" and last and DAGESH not in marks:
                continue
            if ch == "י" and out and out[-1] in "иэ":
                continue
            if ch == "י" and out and out[-1] == "а" and not last and u[i + 1][0] == "ו" and i + 2 == len(u):
                continue
            # Согласная без знака в середине слова: дальше должна идти гласная ו.
            if not last and not (u[i + 1][0] == "ו" and u[i + 1][1] & {HOLAM, HOLAM_VAV, DAGESH}) and ch not in "יו":
                return None
        sound = CONSONANTS[ch]
        if "'" in marks and ch in GERESH:
            sound = GERESH[ch]
        elif DAGESH in marks and ch in HARD:
            sound = HARD[ch]
        elif ch == "ש" and SIN in marks:
            sound = "с"
        if last and i and PATAH in marks and (ch in "חע" or ch == "ה" and DAGESH in marks):
            furtive = True
            out += ["а", sound] if sound else ["а"]
            continue
        if sound:
            out.append(sound)
        if vowel:
            out.append(vowel)
        elif SHVA in marks and not last:
            after_shva = prev is not None and SHVA in prev[1]
            same = u[i + 1][0] == ch
            if i == 0 and (ch in "ילמנרו" or u[i + 1][0] in "אהע"):
                out.append(WEAK)
            elif i and i + 2 < len(u) and (same or after_shva and double_shva):
                out.append(WEAK)
    return out, furtive


def is_vowel(sound):
    return sound in ("а", "э", "и", "о", "у", WEAK)


def latin_stress(romanization, vowels):
    """Номер ударной гласной и совпали ли гласные с латинским чтением."""
    found, stress = [], None
    for ch in unicodedata.normalize("NFD", (romanization or "").lower()):
        if ch in LATIN:
            found.append(LATIN[ch])
        elif ch == ACUTE and found:
            stress = len(found) - 1
    if found == vowels:
        return stress, True
    strong = [i for i, v in enumerate(vowels) if v != WEAK]
    if found == [vowels[i] for i in strong]:
        return (strong[stress] if stress is not None else None), True
    return None, False


def spell(sounds, stressed):
    text, vowel = "", -1
    for s in sounds:
        if is_vowel(s):
            s = "э" if s == WEAK else s
            vowel += 1
            iotated = text.endswith("й") and s in "аоуэ"
            if iotated:
                before = text[:-1]
                soft = "ь" if before and before[-1] not in "аэиоуяеёюьй" + ACUTE else ""
                text = before + dict(zip("аоуэ", (soft + "я", soft + "о" if soft else "йо", soft + "ю", soft + "е")))[s]
            else:
                text += s
            if vowel == stressed:
                text += ACUTE
        else:
            text += s
    return text


def reading(vocalized, romanization=None, rule=None):
    """rule: None (только по Викисловарю), 'last' (последний слог) или 'segol' (предпоследний)."""
    if not vocalized:
        return None
    words = [w for w in vocalized.replace("־", " ").replace("-", " ").split() if units(w)]
    result = []
    for word in words:
        parsed = syllables(word)
        if parsed is None:
            return None
        sounds, furtive = parsed
        vowels = [s for s in sounds if is_vowel(s)]
        if not vowels:
            return None
        stress = None
        if len(words) == 1:
            # Заимствования: אַנְגְּלִי это англи, а не ангэли.
            other = syllables(word, double_shva=False)[0]
            other_vowels = [s for s in other if is_vowel(s)]
            stress, same = latin_stress(romanization, other_vowels)
            if same:
                sounds, vowels = other, other_vowels
            else:
                stress, _ = latin_stress(romanization, vowels)
            if len(vowels) == 1:
                stress = None
            elif stress is None and rule:
                stress = len(vowels) - (2 if furtive or rule == "segol" else 1)
        result.append(spell(sounds, stress))
    return " ".join(result)
