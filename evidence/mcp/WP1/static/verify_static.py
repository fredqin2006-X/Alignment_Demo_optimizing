"""Recheck the traffic witnesses against a local PE file. Never loads the image."""
import csv
import hashlib
from pathlib import Path
import struct
import sys

EXPECTED = "7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d"


def verify(path):
    with path.open("rb") as image:
        digest = hashlib.file_digest(image, "sha256").hexdigest()
        if digest != EXPECTED:
            raise ValueError(f"unsupported PE digest {digest}")
        image.seek(0x3C)
        pe, = struct.unpack("<I", image.read(4))
        image.seek(pe)
        if image.read(4) != b"PE\0\0":
            raise ValueError("invalid PE signature")
        machine, count, _, _, _, optional_size, _ = struct.unpack("<HHIIIHH", image.read(20))
        if machine != 0x8664:
            raise ValueError("expected AMD64")
        image.seek(optional_size, 1)
        sections = []
        for _ in range(count):
            _, _, va, raw_size, raw, *_ = struct.unpack("<8sIIIIIIHHI", image.read(40))
            sections.append((va, raw, raw_size))

        ledger = Path(__file__).with_name("instructions.tsv")
        with ledger.open(encoding="utf8", newline="") as witness:
            checked = 0
            for row in csv.DictReader(witness, delimiter="\t"):
                rva = int(row["rva"], 16)
                expected = bytes.fromhex(row["bytes"])
                va, raw, _ = next(s for s in sections if s[0] <= rva and rva + len(expected) <= s[0] + s[2])
                image.seek(raw + rva - va)
                actual = image.read(len(expected))
                if not expected or actual != expected:
                    raise ValueError(f"byte mismatch at {rva:#x}")
                if actual[0] == 0xE8 and row["instruction / literal"].startswith("call 0x"):
                    dest = rva + 5 + int.from_bytes(actual[1:5], "little", signed=True)
                    if dest != int(row["instruction / literal"].split()[1], 16):
                        raise ValueError(f"call target mismatch at {rva:#x}")
                checked += 1
    print(f"PASS {digest}, {checked} PE instruction/literal witnesses")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
