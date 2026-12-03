r"""Summarizes NyteBagsProbeDB from the game's SavedVariables file.

    python tests/read_probe.py                  # finds the file under _forever_\WTF
    python tests/read_probe.py path\to\NyteBags.lua
    python tests/read_probe.py --out docs\probe-raw.md

Prints the detection report (bag IDs, functions, frames, templates, events,
constants), then per session: Blizzard bag calls, events, scan timings,
dumps (bags at login, every /nytebags dump, the bank each time it opened)
and errors.
"""
import glob
import os
import sys

from lupa.lua51 import LuaRuntime

WOW = r"C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account"


def find_sv():
    hits = glob.glob(os.path.join(WOW, "*", "SavedVariables", "NyteBags.lua"))
    if not hits:
        sys.exit("NyteBags.lua not found under " + WOW + " (did you /reload after playing?)")
    return max(hits, key=os.path.getmtime)


def py(v):
    if hasattr(v, "items"):
        d = {k: py(x) for k, x in v.items()}
        if d and all(isinstance(k, int) for k in d) and sorted(d) == list(range(1, len(d) + 1)):
            return [d[k] for k in sorted(d)]
        return d
    return v


def table(lines, title, d):
    lines.append(f"## {title}")
    if isinstance(d, dict):
        for k in sorted(d, key=str):
            lines.append(f"- {k}: {d[k]}")
    else:
        lines.append(str(d))
    lines.append("")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    out_path = None
    if "--out" in sys.argv:
        out_path = sys.argv[sys.argv.index("--out") + 1]
        args = [a for a in args if a != out_path]
    path = args[0] if args else find_sv()
    lua = LuaRuntime(unpack_returned_tuples=True)
    with open(path, encoding="utf-8", errors="replace") as f:
        lua.execute(f.read())
    db = py(lua.eval("NyteBagsProbeDB"))
    if not db:
        sys.exit("NyteBagsProbeDB is empty in " + path)
    info = db.get("info", {})
    lines = [f"# Nyte Bags probe ({path})", ""]
    for name in ("client", "has", "bags", "constants", "frames", "templates"):
        table(lines, name, info.get(name))
    ev = info.get("events", {})
    lines += ["## events", "present: " + ", ".join(sorted(k for k, v in ev.items() if v)),
              "missing: " + ", ".join(sorted(k for k, v in ev.items() if not v)), ""]
    funcs = info.get("functions", {})
    lines += ["## functions", "missing: " + ", ".join(sorted(k for k, v in funcs.items() if not v)), ""]
    table(lines, "namespaces (all function names)", info.get("namespaces"))
    if info.get("errors"):
        table(lines, "detection errors", info.get("errors"))
    for si, s in enumerate(db.get("sessions", []), 1):
        lines.append(f"# session {si}: {s.get('started')} v{s.get('version')}")
        lines.append(f"bank slots read away from the bank at login: {s.get('bankSlotsAtLogin')}")
        if s.get("merchantTrace"):
            lines.append("merchant trace:")
            lines += [f"  - {t}" for t in s.get("merchantTrace")]
        if s.get("wear"):
            lines.append("gear wearable: " + "; ".join(s.get("wear")))
        if s.get("junkSales"):
            lines.append(f"junk sales: {s.get('junkSales')}")
        if s.get("bankTypeTrace"):
            lines.append("bankType trace:")
            for e in s.get("bankTypeTrace"):
                lines.append(f"  - {e}")
        if s.get("blocked"):
            for b in s.get("blocked"):
                lines.append(f"BLOCKED: {b}")
        if s.get("deposits"):
            lines.append(f"reagent deposits: {s.get('deposits')}")
        if s.get("bankCheck"):
            lines.append(f"bank check: {s.get('bankCheck')}")
        if s.get("buttonCheck"):
            lines.append(f"item button check: {s.get('buttonCheck')}")
        lines.append("")
        table(lines, "Blizzard bag calls", s.get("hooks"))
        lines.append("### bag call log")
        lines += [f"- {h}" for h in s.get("hookLog", [])]
        lines.append("")
        lines.append("### events (ooc / combat, argument kinds)")
        for name, e in sorted(s.get("events", {}).items()):
            lines.append(f"- {name}: {e.get('ooc')} / {e.get('combat')}  {'; '.join(e.get('args') or [])}")
        lines.append("")
        table(lines, "scan timings", s.get("scans"))
        for d in s.get("dumps", []):
            lines.append(f"### dump '{d.get('label')}' ({d.get('kind')}) t={d.get('t')}s combat={d.get('combat')} "
                         f"used {d.get('used')}/{d.get('total')} pending={d.get('pending')}")
            lines += [f"- bag {b}" for b in d.get("bags", [])]
            lines += [f"  - {i}" for i in d.get("items", [])]
            lines.append("")
        if s.get("errors"):
            lines.append("### errors")
            lines += [f"- {e}" for e in s["errors"]]
            lines.append("")
    text = "\n".join(lines)
    if out_path:
        with open(out_path, "w", encoding="utf-8") as f:
            f.write(text)
        print(f"wrote {out_path} ({len(lines)} lines)")
    else:
        sys.stdout.reconfigure(encoding="utf-8")
        print(text)


if __name__ == "__main__":
    main()
