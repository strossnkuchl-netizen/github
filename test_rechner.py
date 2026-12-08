"""Automatische Tests für rechner.py.

Starten mit:  python3 -m unittest -v
"""
import unittest

from rechner import addieren, dividieren, multiplizieren, subtrahieren


class RechnerTest(unittest.TestCase):
    def test_addieren(self):
        self.assertEqual(addieren(2, 3), 5)

    def test_subtrahieren(self):
        self.assertEqual(subtrahieren(10, 4), 6)

    def test_multiplizieren(self):
        self.assertEqual(multiplizieren(3, 7), 21)

    def test_dividieren(self):
        self.assertEqual(dividieren(9, 3), 3)

    def test_durch_null(self):
        with self.assertRaises(ValueError):
            dividieren(1, 0)


if __name__ == "__main__":
    unittest.main()
