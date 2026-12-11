import unittest

import make_sounds


class Sounds(unittest.TestCase):
    def test_committed_sounds_are_current(self):
        for name, make in make_sounds.SOUNDS.items():
            with self.subTest(name=name):
                committed = (make_sounds.OUT / name).read_bytes()
                self.assertEqual(committed, make_sounds.wav_bytes(make()),
                                 "{} is stale; regenerate it with `make sounds`".format(name))

    def test_sounds_are_short_and_not_clipped(self):
        self.assertLess(len(make_sounds.click()), make_sounds.RATE * 0.05)
        self.assertLess(len(make_sounds.chime()), make_sounds.RATE * 1.5)  # TDD §3.4: short
        for make in make_sounds.SOUNDS.values():
            self.assertLess(max(abs(s) for s in make()), 0.9)


if __name__ == "__main__":
    unittest.main()
