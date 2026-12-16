"""Generate an iOS-only input adapter. Keep the upstream framework untouched."""
from pathlib import Path

ios = Path(__file__).resolve().parents[1]
source = (ios.parent / "framework/runtime/gamepad.m").read_text()
anchor = "    memcpy(s + 4, ax, 8);"
if source.count(anchor) != 1:
    raise ValueError("Unexpected controller layout")
source = '#include "../runtime/pad.h"\n' + source
source = source.replace(anchor, "    adjustPad(b, s, ax);\n" + anchor)
source += """
void doom_set_pad_options(void) {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    atomic_store(&leftZone, [prefs integerForKey:@"leftZone"]);
    atomic_store(&rightZone, [prefs integerForKey:@"rightZone"]);
    atomic_store(&swapTriggers, [prefs boolForKey:@"swapTriggers"]);
    uint64_t map = PAD_IDENTITY;
    for (int bit = 0; bit < 16; bit++) {
        NSString *key = [NSString stringWithFormat:@"padButton%d", bit];
        NSInteger target = [prefs integerForKey:key] - 1;
        if (target < 0 || target > 15) continue;
        map &= ~(UINT64_C(15) << (bit * 4));
        map |= (uint64_t)target << (bit * 4);
    }
    atomic_store(&routing, map);
}
"""
(ios / "build/gamepad.m").write_text(source)
