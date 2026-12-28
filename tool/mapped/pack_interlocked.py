"""Pack the optional ordinary-template models from little-endian float32 exports.

The action scorer and reveal correction use three dense layers. The position
scorer applies two layers to each symbol, pools their outputs, then uses three
more layers. Each weight matrix is input-major and is followed by its bias.
"""
import argparse
import math
from pathlib import Path
import struct

POLICY = (("l", 256, 64), ("m", 64, 32), ("u", 32, 1))
REVEAL = (("a", 88, 32), ("b", 32, 16), ("c", 16, 1))
POSITION = (("a", 40, 24), ("b", 24, 16), ("c", 288, 112), ("d", 112, 48), ("e", 48, 12))


def pack_tensor(name, data, limit, digits):
    if not all(math.isfinite(value) for value in data):
        raise ValueError(f"Non-finite coefficient in {name}")
    scale = max(map(abs, data)) / limit or 1.0
    if struct.unpack("<f", struct.pack("<f", scale))[0] == 0:
        raise ValueError(f"Scale too small for float32 in {name}")
    literal = format(scale, f".{digits}g")
    if "e" not in literal and "." not in literal:
        literal += "."
    values = [str(round(v / scale)) for v in data]
    lines = ["    {", "        static const int16_t packed[] = {"]
    for i in range(0, len(values), 16):
        lines.append("            " + ",".join(values[i:i + 16]) + ",")
    lines.extend(["        };", f"        unpack({name}, packed, {literal}f);", "    }"])
    return lines


def layers(path, name, shapes, limit=32760, digits=9):
    expected = sum((n + 1) * m for _, n, m in shapes)
    raw = path.read_bytes()
    if len(raw) != expected * 4:
        raise ValueError(f"Expected {expected} float32 values in {path}")
    offset = 0
    output = []
    for key, n, m in shapes:
        for kind, count in (("w", n * m), ("b", m)):
            tensor = struct.unpack_from(f"<{count}f", raw, offset)
            offset += count * 4
            output.extend(pack_tensor(f"{name}.{key}.{kind}", tensor, limit, digits))
    return output


def export(policy, reveal, position, out):
    # Keep the checkpoint scales stable between conversions. Each tensor
    # uses a separate scale so small biases keep their precision.
    tables = {
        "interlocked.inc": [
            "// Embedded inference parameters. Every block has its own fixed scale.",
            "inline void initialize(Weights& v) {",
            *layers(policy, "v.actor", POLICY),
            *layers(reveal, "v.reveal", REVEAL),
            "}",
        ],
        "symbol.inc": [
            "// Fixed-scale inference parameters for the shared symbol encoder and board value.",
            "inline void initializeSymbols(SymModel& data) {",
            *layers(position, "data", POSITION, 32765, 10),
            "}",
        ],
    }
    out.mkdir(parents=True, exist_ok=True)
    for file, lines in tables.items():
        (out / file).write_bytes(("\n".join(lines) + "\n").encode("ascii"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ("policy", "reveal", "position", "out"):
        parser.add_argument("--" + option, type=Path, required=True)
    args = parser.parse_args()
    export(args.policy, args.reveal, args.position, args.out)
