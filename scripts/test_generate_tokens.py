"""Tests for the design-token generator. Run with: python3 -m unittest discover -s scripts"""

import copy
import unittest

import generate_tokens as g


class Contrast(unittest.TestCase):
    def test_known_ratios(self):
        self.assertAlmostEqual(g.contrast_ratio("#000000", "#FFFFFF"), 21.0, places=6)
        self.assertAlmostEqual(g.contrast_ratio("#777777", "#777777"), 1.0, places=6)

    def test_tdd_figures_for_light_theme(self):
        # TDD §3.2 quotes these ratios against the light surface.
        surface = "#FAFAF8"
        for colour, quoted in (("#1B1B1F", 16.4), ("#5C5C66", 6.3), ("#5A3FD9", 6.4),
                               ("#B3261E", 6.3), ("#1E6B3A", 6.2)):
            self.assertEqual(round(g.contrast_ratio(colour, surface), 1), quoted, colour)

    def test_tdd_figures_for_dark_theme(self):
        surface = "#111114"
        for colour, quoted in (("#EDEDF0", 16.1), ("#A3A3AD", 7.5), ("#B8A9FF", 9.1),
                               ("#FFB4AB", 11.1), ("#6E6E78", 3.7)):
            self.assertEqual(round(g.contrast_ratio(colour, surface), 1), quoted, colour)


class TokenFile(unittest.TestCase):
    def setUp(self):
        self.tokens = g.load()

    def test_committed_token_file_is_valid(self):
        g.validate(self.tokens)

    def test_generated_swift_is_up_to_date(self):
        self.assertEqual(g.main(["--check"]), 0, "run `make tokens`")

    def test_low_contrast_is_rejected(self):
        bad = copy.deepcopy(self.tokens)
        bad["colors"]["textSecondary"]["dark"] = "#333338"
        with self.assertRaisesRegex(g.TokenError, "textSecondary on colors.surface \\(dark\\)"):
            g.validate(bad)

    def test_sticker_wildcard_rules_name_the_sticker(self):
        bad = copy.deepcopy(self.tokens)
        bad["stickers"]["red"]["glyph"] = "#1B1B1F"  # dark glyph on red is only 3.6:1
        with self.assertRaisesRegex(g.TokenError, "stickers.red.glyph on stickers.red.color"):
            g.validate(bad)

    def test_malformed_colour_is_rejected(self):
        bad = copy.deepcopy(self.tokens)
        bad["colors"]["accent"]["light"] = "5A3FD9"
        with self.assertRaisesRegex(g.TokenError, "colors.accent.light"):
            g.validate(bad)

    def test_missing_theme_is_rejected(self):
        bad = copy.deepcopy(self.tokens)
        del bad["colors"]["error"]["dark"]
        with self.assertRaises(g.TokenError):
            g.validate(bad)

    def test_unknown_format_is_rejected(self):
        bad = copy.deepcopy(self.tokens)
        bad["format"] = 2
        with self.assertRaisesRegex(g.TokenError, "format"):
            g.validate(bad)

    def test_swift_contains_every_token(self):
        source = g.swift_source(self.tokens)
        for name in self.tokens["colors"]:
            self.assertIn("static let {} = Color(light:".format(name), source)
        for name in self.tokens["stickers"]:
            self.assertIn("case {}\n".format(name), source)
        for name in self.tokens["radius"]:
            self.assertIn("static let {}: CGFloat".format(name), source)


if __name__ == "__main__":
    unittest.main()
