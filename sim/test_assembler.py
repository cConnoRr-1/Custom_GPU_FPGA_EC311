import sys
from pathlib import Path
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from assembler import assemble, encode


class AssemblerTests(unittest.TestCase):
    def test_literal_encodings(self):
        self.assertEqual(encode("qmul", ["r31", "r30", "r29"]), 0x13fee800)
        self.assertEqual(encode("li", ["r1", "-1"]), 0x1420ffff)
        self.assertEqual(encode("lui", ["r20", "80"]), 0x1a800050)
        self.assertEqual(encode("ori", ["r3", "r2", "65535"]), 0x1c62ffff)
        self.assertEqual(encode("rcp", ["r13", "r9"]), 0x29a90000)
        self.assertEqual(assemble("EXPORT # opcode 0x0e\n HALT"), [0x38000000, 0xfc000000])

    def test_bounds(self):
        for instruction in (
            "qmul r32, r1, r2", "li r1, 32768", "lui r1, -1",
            "sar r1, r2, 32", "bne r1, r2, 4", "halt r1",
        ):
            with self.subTest(instruction=instruction), self.assertRaises(ValueError):
                assemble(f"{instruction}\nexport\nhalt")

    def test_program_contract(self):
        for program in ("nop\nhalt", "export\nexport\nhalt", "export", "nop\n"*255+"export\nhalt"):
            with self.subTest(length=len(program)), self.assertRaises(ValueError):
                assemble(program)


if __name__ == "__main__":
    unittest.main()
