"""Build copies of the matching DOOM translation units with optional CVar defaults."""
from pathlib import Path
import sys

source, output = map(Path, sys.argv[1:])
if source.resolve() == output.resolve():
    raise SystemExit("Keep generated sources separate")
output.mkdir(exist_ok=True)

# This release registers static CVars with the name in RDX and default in R8.
# Use the game's own string literals so their lifetime matches the registry.
# Per build: string literals "1.0", "0" and "1", then {unit: [(flag, [cvar name, ...])]}.
BUILDS = {
    "steam": (("14201fc5c", "141fe7490", "141ff0c64"), {
        1: [(1, [0x14201fd10, 0x14201fd40, 0x14201fd70, 0x14201fda0])],  # incoming damage
        16: [(1, [0x1422a22f0, 0x1422a29f8])],  # demoHealth and permaGodMode
        19: [(2, [0x1422db7e8, 0x1422db810]), (4, [0x1422db848])],  # ammo, clips, equipment
        40: [(8, [0x142859c40])],  # extra air jumps
    }),
    # GOG edition (docs/game_gog.sha256): the same CVars, located by name
    "gog": (("14201dd5c", "141fe54b0", "141feeca4"), {
        1: [(1, [0x14201de10, 0x14201de40, 0x14201de70, 0x14201dea0])],  # g_playerIncomingDamageScale_DIFFICULTY_*
        16: [(1, [0x1422a0690, 0x1422a0d98])],  # g_demoHealth and g_permaGodMode
        19: [(2, [0x1422d9c28, 0x1422d9c50]), (4, [0x1422d9c88])],  # g_infiniteAmmo, g_infiniteClips, g_infiniteThrowItems
        40: [(8, [0x142858100])],  # pm_allowInfiniteDoubleJumps
    }),
}


def pattern(default, name):
    return (f"    R_r8 = (uint64_t)(0x{default}ull);\n"
            f"    R_rdx = (uint64_t)({name:#x}ull);")


# pick the build whose first registration is in the translation
unit1 = (source / "code_0001.c").read_text()
matches = [b for b, ((one_f, _, _), groups) in BUILDS.items() if pattern(one_f, groups[1][0][1][0]) in unit1]
if len(matches) != 1:
    raise SystemExit("Unknown game build: no assist table matches the translation in %s" % source)
(one_f, zero, one), groups = BUILDS[matches[0]]
for unit, entries in groups.items():
    filename = f"code_{unit:04}.c"
    code = (source / filename).read_text()
    original, replacement = (one_f, zero) if unit == 1 else (zero, one)
    for flag, names in entries:
        for name in names:
            p = pattern(original, name)
            if code.count(p) != 1:
                raise SystemExit(f"Unexpected registration in {filename} at {name:#x}")
            code = code.replace(p, p + f"\n    if (doom_assist_enabled({flag})) R_r8 = 0x{replacement}ull;")
    (output / filename).write_text("extern int doom_assist_enabled(int);\n" + code)
