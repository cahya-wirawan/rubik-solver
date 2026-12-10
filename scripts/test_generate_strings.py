"""Tests for the string generator. Run with: python3 -m unittest discover -s scripts"""

import copy
import unittest

import generate_strings as g


class Source(unittest.TestCase):
    def setUp(self):
        self.source = g.load()

    def test_committed_files_are_current(self):
        self.assertEqual(g.main(["--check"]), 0, "run `make strings`")

    def test_every_key_has_every_language(self):
        for key, entry in self.source["strings"].items():
            for lang in self.source["languages"]:
                self.assertTrue(entry[lang].strip(), (key, lang))

    def test_launch_languages_are_english_and_german(self):
        self.assertEqual(self.source["languages"], ["en", "de"])  # D-008


class Validation(unittest.TestCase):
    def setUp(self):
        self.source = g.load()

    def broken(self, mutate):
        s = copy.deepcopy(self.source)
        mutate(s)
        with self.assertRaises(g.StringsError):
            g.validate(s)

    def test_missing_translation(self):
        self.broken(lambda s: s["strings"]["tab.solve"].pop("de"))

    def test_empty_translation(self):
        self.broken(lambda s: s["strings"]["tab.solve"].update(de="  "))

    def test_mismatched_format_specifiers(self):
        def mutate(s):
            s["strings"]["x.count"] = {"comment": "c", "en": "%lld moves", "de": "Züge"}
        self.broken(mutate)

    def test_bad_key(self):
        self.broken(lambda s: s["strings"].update({"Tab Solve": {"comment": "c", "en": "a", "de": "b"}}))

    def test_missing_comment(self):
        self.broken(lambda s: s["strings"]["tab.solve"].pop("comment"))

    def test_positional_specifiers_only_in_translations(self):
        def mutate(s):
            s["strings"]["x.count"] = {"comment": "c", "en": "%1$lld of %2$lld", "de": "%2$lld von %1$lld"}
        self.broken(mutate)
        ok = copy.deepcopy(self.source)
        ok["strings"]["x.count"] = {"comment": "c", "en": "%lld of %lld", "de": "%2$lld von %1$lld"}
        g.validate(ok)

    def test_format_strings_become_typed_functions(self):
        s = copy.deepcopy(self.source)
        s["strings"]["x.count"] = {"comment": "c", "en": "%@ has \"%lld\" moves", "de": "%@ hat %lld Züge"}
        swift = g.swift_source(s)
        self.assertIn('static func xCount(_ a1: String, _ a2: Int) -> LocalizedStringResource {', swift)
        self.assertIn('LocalizedStringResource("x.count", defaultValue: "\\(a1) has \\"\\(a2)\\" moves")', swift)

    def test_newlines_are_escaped_in_swift_literals(self):
        s = copy.deepcopy(self.source)
        s["strings"]["x.lines"] = {"comment": "c", "en": "one\ntwo", "de": "eins\nzwei"}
        s["strings"]["x.format"] = {"comment": "c", "en": "%@\n%@", "de": "%@\n%@"}
        swift = g.swift_source(s)
        self.assertIn('defaultValue: "one\\ntwo")', swift)
        self.assertIn('defaultValue: "\\(a1)\\n\\(a2)")', swift)

    def test_swift_names(self):
        self.assertEqual(g.swift_name("history.empty.title"), "historyEmptyTitle")


if __name__ == "__main__":
    unittest.main()
