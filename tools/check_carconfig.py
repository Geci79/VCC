"""Inspect a user-supplied P1 CarConfig offline. Never opens a device or changes a file."""
import argparse
import json
from pathlib import Path

FIELDS = {
    15: "Outer mirror lights",
    35: "Automatic dipped headlights (JC)",
    37: "Front fog lamps (JT)",
    76: "Headlight type (JB)",
    82: "Fog lamp function (JD)",
    91: "Dimmed dipped headlights (JE)",
}

def inspect_config(data: bytes):
    if len(data) != 142 or data[0] != 0x8C:
        raise ValueError("Expected 142-byte CarConfig with 0x8C header")
    checksum = sum(data[2:]) & 0xFF
    if checksum != data[1]:
        raise ValueError(f"Checksum mismatch: stored 0x{data[1]:02X}, computed 0x{checksum:02X}")
    return {"length": len(data), "checksum": f"0x{checksum:02X}",
            "selected_fields": [{"index": n, "name": label, "raw": f"0x{data[n]:02X}"}
                                for n, label in FIELDS.items()]}

def read_config(path: Path):
    if path.suffix.lower() == ".json":
        return bytes.fromhex(json.loads(path.read_text(encoding="utf-8-sig"))["hex"])
    return path.read_bytes()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    args = parser.parse_args()
    try:
        result = inspect_config(read_config(args.input))
    except (OSError, KeyError, TypeError, ValueError) as exc:
        parser.error(str(exc))
    print(json.dumps(result, indent=2))

if __name__ == "__main__":
    main()
