import json
import re
import sqlite3
import unittest

import dict_build as d

LEMMAS = d.load_lemmas(d.DATA / "kaikki-hebrew.jsonl.gz")
INDEX = d.Index(LEMMAS)


def noun(word, gloss):
    hits = [x for x in LEMMAS if x.word == word and x.pos == "noun" and any(gloss in g.lower() for g in x.glosses)]
    assert hits, word
    return hits[0]


def plurals(x):
    return [f.plain for f in x.shown("plural")]


def deck(heb, translit, en, pos, gender=""):
    return d.choose({"id": 0, "spellings": heb.split(", "), "translit": translit, "en": en, "pos": [pos],
                     "gender": gender}, INDEX)


class Section6(unittest.TestCase):
    def test_exceptions(self):
        for w, g in [("קיר", "wall"), ("שולחן", "table"), ("מילה", "word"), ("שנה", "year"), ("עיר", "city")]:
            self.assertIs(noun(w, g).is_exception, True, w)

    def test_regular(self):
        for w, g in [("מיטה", "bed"), ("ספה", "sofa"), ("תמונה", "picture"), ("כדור", "ball"), ("עץ", "tree")]:
            self.assertIs(noun(w, g).is_exception, False, w)
            self.assertFalse(noun(w, g).vowel_change, w)

    def test_vowels_change(self):
        self.assertIs(noun("פרח", "flower").is_exception, False)
        self.assertIs(noun("פרח", "flower").vowel_change, True)


class Traps(unittest.TestCase):
    def test_1_class_is_not_a_form(self):
        self.assertEqual(noun("כדור", "ball").vocalized, "כַּדּוּר")
        self.assertNotIn("קטול", {f.plain for f in noun("חתול", "cat").forms})

    def test_2_possessed_not_plural(self):
        self.assertEqual(plurals(noun("ספר", "book")), ["ספרים"])

    def test_3_own_gender(self):
        self.assertEqual(plurals(noun("חתול", "cat")), ["חתולים"])

    def test_4_dual(self):
        for w, g, p in [("עין", "eye", "עיניים"), ("יד", "arm", "ידיים"), ("שנה", "year", "שנים")]:
            self.assertEqual(plurals(noun(w, g)), [p])

    def test_5_homonyms(self):
        lem, _, why = deck("שיטה", "Shita", "Method, system", "noun", "f")
        self.assertEqual((plurals(lem), lem.is_exception, why), (["שיטות"], False, ""))

    def test_5_doubt_goes_to_review(self):
        for args in [("אימה", "Imah", "Mum, mommy", "noun", "f"), ("מסדר, לסדר", "Mesader, lesader", "To put in order", "verb")]:
            self.assertEqual(deck(*args)[2], "омоним", args[0])

    def test_6_both_endings(self):
        x = noun("משקה", "drink")
        self.assertEqual((len(plurals(x)), x.is_exception), (2, False))

    def test_7_spelling(self):
        for a, b in [("עפרון", "עיפרון"), ("כסא", "כיסא")]:
            self.assertIn(noun(b, "").ref, {x.ref for x in INDEX.find(a)})

    def test_8_infinitive(self):
        x = next(x for x in LEMMAS if x.word == "כתב" and x.pos == "verb")
        self.assertEqual([f.plain for f in x.shown("infinitive")], ["לכתוב"])


class Lookup(unittest.TestCase):
    def test_verb_base_form_is_present(self):
        self.assertIn("נמצא", {x.plain for x in INDEX.find("נמצאת") if x.kind == "verb"})

    def test_three_sefer(self):
        self.assertGreaterEqual(len(INDEX.find("ספר")), 3)

    def test_prefixes(self):
        house = noun("בית", "house").ref
        for w in ("בבית", "בית", "הבית", "לבית"):
            self.assertIn(house, {x.ref for x in INDEX.find_with_prefixes(w)[0]}, w)

    def test_rare_exact_match_does_not_hide_prefix(self):
        rare = set(d.RARE_FILE.read_text(encoding="utf-8").split("\n"))
        hits, cut = INDEX.find_with_prefixes("שאת", lambda x: x.weak or x.ref in rare)
        self.assertEqual(cut, 1)
        self.assertIn("אַתְּ", {x.vocalized for x in hits})

    def test_full_spelling(self):
        for voc, want in [("מְטַיֵּל", "מטייל"), ("מִתְוַכֵּחַ", "מתווכח"), ("מְבֻטָּל", "מבוטל"), ("מְקַוִּים", "מקווים"), ("סִפְרִיּוֹת", "ספריות"),
                          ("קִירוֹת", "קירות"), ("עוֹשֶׂה", "עושה"), ("בַּיִת", "בית"), ("מָוֶת", "מוות")]:
            self.assertEqual(d.full_plain(voc), want)


class Frequency(unittest.TestCase):
    def shares(self, rare=(), local=()):
        for x in LEMMAS:
            x.share, x.ambiguous, x.rank = 0.0, False, None
        ranked, _, contested = d.apply_frequency(LEMMAS, INDEX, self.path, set(rare), set(local))
        return {x.ref: x.share for x in ranked}, contested

    def setUp(self):
        import tempfile
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.path = f"{self.dir.name}/f.txt"
        with open(self.path, "w", encoding="utf-8") as fh:
            fh.write("מקווה 1050\n")
        self.mikveh = noun("מקווה", "mikveh").ref

    def test_split_and_review(self):
        even, contested = self.shares()
        self.assertEqual({round(v) for v in even.values()}, {525})
        self.assertEqual([c[0] for c in contested], ["מקווה"])
        for how in ({"rare": [self.mikveh]}, {"local": [("מקווה", self.mikveh)]}):
            low, contested = self.shares(**how)
            self.assertAlmostEqual(low[self.mikveh], 1050 * d.RARE_WEIGHT / (1 + d.RARE_WEIGHT))
            self.assertAlmostEqual(sum(low.values()), 1050)
            self.assertEqual(contested, [])
        other, _ = self.shares(local=[("אחר", self.mikveh)])
        self.assertEqual(other, even)

    def test_llm_files_refer_to_real_words(self):
        refs = {x.ref for x in LEMMAS}
        self.assertEqual(set(d.RARE_FILE.read_text(encoding="utf-8").split("\n")) - refs, {""})
        self.assertEqual(set(d.read_ru()) - refs, set())

    def test_plurals_are_for_exceptions_with_translation(self):
        by_ref, ru = {x.ref: x for x in LEMMAS}, d.read_ru()
        for ref, (_, adjectives) in d.read_plurals().items():
            if not adjectives:  # подпись к форме, во фразы не идёт
                continue
            self.assertIs(by_ref[ref].is_exception, True, ref)
            self.assertEqual(len(by_ref[ref].shown("plural")), 1, ref)
            self.assertIn(ref, ru)


class Reading(unittest.TestCase):
    def test_words(self):
        for args, want in [
            (("קִיר", "kír"), "кир"), (("סֵפֶר", "séfer"), "сэ́фэр"), (("סַפָּר", "sapár"), "сапа́р"),
            (("תְּמוּנָה", "tmuná"), "тмуна́"), (("מְנוֹרָה", "m'norá"), "мэнора́"), (("אַנְגְּלִי", "ang'lí"), "англи́"),
            (("יוֹם", "yom"), "йом"), (("חַיָּה", "khayá"), "хая́"), (("בִּנְיָן", None), "биньян"),
            (("תַּפּוּחַ", "tapúakh"), "тапу́ах"), (("בֵּית סֵפֶר", None), "бэт сэфэр"), (("קיר", "kír"), None),
        ]:
            self.assertEqual(d.reading(*args), want)

    def test_verb_reading_is_present_not_past(self):
        lem = next(x for x in LEMMAS if x.ref == "שומר:verb:שׁוֹמֵר" or x.kind == "verb" and x.vocalized == "שׁוֹמֵר")
        self.assertEqual(d.lemma_reading(lem), "шомэ́р")
        self.assertEqual([d.form_reading(f) for f in lem.forms if f.tag == "present_fs"], ["шомэ́рэт"])


class Extra(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.con = sqlite3.connect(d.OUT / "dictionary.sqlite")

    def rows(self, plain):
        return self.con.execute("select vocalized, reading, kind from lemma where plain = ?", (plain,)).fetchall()

    def test_shuruk_is_nikud(self):
        self.assertTrue(d.has_nikud("חוּץ"))
        self.assertFalse(d.has_nikud("חוץ"))
        self.assertIn(("חוּץ", "хуц", "noun"), self.rows("חוץ"))

    def test_refs_of_shuruk_words_did_not_change(self):
        refs = {x.ref for x in LEMMAS}
        for ref in ("חוץ:noun:", "סוס:noun:", "הוא:pron:"):
            self.assertIn(ref, refs)

    def test_feminine_nouns(self):
        self.assertIn(("סוֹפֶרֶת", "софэ́рэт", "noun"), self.rows("סופרת"))
        self.assertIn((None, None, "noun"), self.rows("תיירת"))
        self.assertIn(("אַדְרִיכָלִית", "адрихали́т", "noun"), self.rows("אדריכלית"))

    def test_known_words_have_stress(self):
        vowel = "[аэиоуяеёюы]"
        rows = self.con.execute("select ref, reading from lemma where ru is not null and reading is not null and vocalized not like '% %'")
        self.assertEqual([r for r in rows if "\u0301" not in r[1] and len(re.findall(vowel, r[1])) > 1], [])

    def test_pronouns(self):
        for p, voc, says, ru in d.read_pronouns():
            self.assertIn((voc, says, "other"), self.rows(p))
            self.assertEqual(d.vowels(voc) and d.has_nikud(voc), True, p)

    def test_fixed_reading_keeps_old_one(self):
        self.assertEqual(self.con.execute("select reading, was_reading from lemma where ref = 'איפה:adv:אֵיפֹה'").fetchone(), ("э́йфо", "эфо́"))


class Output(unittest.TestCase):
    def test_textbook_words_have_translation(self):
        refs = set(json.loads((d.OUT / "textbook.json").read_text(encoding="utf-8")))
        self.assertGreater(len(refs), 1400)
        self.assertEqual(refs - set(d.read_ru()), set())

    def test_deck_not_in_dictionary(self):
        raw = (d.OUT / "dictionary.sqlite").read_bytes()
        self.assertNotIn("Milat kishur".encode(), raw)
        self.assertNotIn("שם אצם".encode(), raw)

    def test_weekdays_are_fixed(self):
        con = sqlite3.connect(d.OUT / "dictionary.sqlite")
        rows = con.execute("""select l.ru_plural, l.adjectives, f.vocalized, f.reading, f.was from lemma l join form f on f.lemma_id = l.id
                              where l.ru_plural like 'по %' and f.tag = 'plural'""").fetchall()
        self.assertEqual(len(rows), 7)
        for ru, adjectives, vocalized, reading, _ in rows:
            self.assertFalse(adjectives, ru)
            self.assertTrue(d.has_nikud(vocalized), ru)
            self.assertTrue(reading.startswith("йемей "), ru)
        # Ошибка Викисловаря была только у пятницы.
        self.assertEqual([r[0] for r in rows if r[4]], ["по пятницам"])

    def test_deck_refs_exist(self):
        refs = {x.ref for x in LEMMAS}
        rows = json.loads((d.OUT / "deck.json").read_text(encoding="utf-8"))
        self.assertEqual(len(rows), 1788)
        self.assertTrue(all(r["lemmaRef"] in refs for r in rows if r["lemmaRef"]))


if __name__ == "__main__":
    unittest.main()
