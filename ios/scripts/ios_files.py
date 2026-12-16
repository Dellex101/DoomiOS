"""Prepare a DOOM-only path hook without editing the pinned framework."""
from pathlib import Path

ios = Path(__file__).resolve().parents[1]
source = (ios.parent / "framework/runtime/files.c").read_text()
anchor = "    ci_resolve(o, bl);"
if source.count(anchor) != 1:
    raise ValueError("Unexpected path resolver")
hook = """    extern const char *doom_override_path(const char *relative);
    if (!strcmp(base, g_root)) {
        const char *override = doom_override_path(o + bl);
        if (override) {
            free(o);
            return strdup(override);
        }
    }
"""
(ios / "build/files.c").write_text(source.replace(anchor, hook + anchor))
