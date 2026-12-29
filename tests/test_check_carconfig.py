"""Synthetic fixture only; no vehicle dump is distributed."""
import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from check_carconfig import inspect_config

def fixture():
    x = bytearray(142)
    x[0] = 0x8C
    x[35] = 2
    x[37] = 2
    x[1] = sum(x[2:]) & 0xFF
    return bytes(x)

class CarConfigTests(unittest.TestCase):
    def test_valid(self):
        self.assertEqual(inspect_config(fixture())["checksum"], "0x04")

    def test_corruption(self):
        x = bytearray(fixture())
        x[35] = 0x75
        with self.assertRaises(ValueError):
            inspect_config(bytes(x))

    def test_length(self):
        with self.assertRaises(ValueError):
            inspect_config(fixture()[:-1])

    def test_header(self):
        x = bytearray(fixture())
        x[0] = 0
        with self.assertRaises(ValueError):
            inspect_config(bytes(x))

if __name__ == "__main__":
    unittest.main()
