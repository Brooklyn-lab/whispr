import unittest

from replacements import _key, apply


class ApplyTest(unittest.TestCase):
    def check(self, fixes, text, expected):
        self.assertEqual(apply(text, {_key(k): v for k, v in fixes.items()}), expected)

    def test_whole_words_only(self):
        self.check({"конік": "коміт"}, "Новий конік, а не коніки.", "Новий коміт, а не коніки.")

    def test_keeps_leading_capital(self):
        self.check({"конік": "коміт"}, "Конік готовий", "Коміт готовий")

    def test_phrases_prefer_longest(self):
        self.check({"пул": "пул", "пул реквест": "pull request"}, "Відкрий пул  реквест", "Відкрий pull request")

    def test_no_chained_replacement(self):
        self.check({"а": "б", "б": "в"}, "а б", "б в")

    def test_apostrophe_variants(self):
        self.check({"пам'ять": "RAM"}, "Де пам’ять?", "Де RAM?")
        self.check({"м": "X"}, "м'яч", "м'яч")

    def test_decomposed_letters(self):
        self.check({"й": "ok"}, "и\u0306", "ok")

    def test_special_characters_are_literal(self):
        self.check({"c++": r"\1 C++"}, "мова c++ тут", r"мова \1 C++ тут")

    def test_empty_dictionary(self):
        self.check({}, "без змін", "без змін")


if __name__ == "__main__":
    unittest.main()
