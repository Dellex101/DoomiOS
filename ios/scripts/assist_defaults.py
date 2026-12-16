"""Build copies of the matching DOOM translation units with optional CVar defaults."""
from pathlib import Path
import sys

source, output = map(Path, sys.argv[1:])
if source.resolve() == output.resolve():
    raise SystemExit("Keep generated sources separate")
output.mkdir(exist_ok=True)

# This release registers static CVars with the name in RDX and default in R8.
# Use the game's own string literals so their lifetime matches the registry.
groups = {
    1: [(1, [0x14201fd10, 0x14201fd40, 0x14201fd70, 0x14201fda0])],  # incoming damage
    16: [(1, [0x1422a22f0, 0x1422a29f8])],  # demoHealth and permaGodMode
    19: [(2, [0x1422db7e8, 0x1422db810]), (4, [0x1422db848])],  # ammo, clips, equipment
    40: [(8, [0x142859c40])],  # extra air jumps
}
for unit, entries in groups.items():
    filename = f"code_{unit:04}.c"
    code = (source / filename).read_text()
    original, replacement = ("14201fc5c", "141fe7490") if unit == 1 else ("141fe7490", "141ff0c64")
    for flag, names in entries:
        for name in names:
            pattern = (f"    R_r8 = (uint64_t)(0x{original}ull);\n"
                       f"    R_rdx = (uint64_t)({name:#x}ull);")
            if code.count(pattern) != 1:
                raise SystemExit(f"Unexpected registration in {filename} at {name:#x}")
            code = code.replace(pattern, pattern + f"\n    if (doom_assist_enabled({flag})) R_r8 = 0x{replacement}ull;")
    (output / filename).write_text("extern int doom_assist_enabled(int);\n" + code)
