"""Runs the offline Lua tests under Lua 5.1 via lupa (pip install lupa).

    python tests/run.py

Needs the embedded NyteCore at Libs/NyteCore (tools/install.ps1 links it).
Each spec runs in a fresh Lua state.
"""
import os
import sys

from lupa.lua51 import LuaRuntime

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPECS = ["tests/load_spec.lua", "tests/window_spec.lua", "tests/m3_spec.lua", "tests/m4_spec.lua", "tests/m5_spec.lua", "tests/m6_spec.lua", "tests/m7_spec.lua", "tests/m8_spec.lua", "tests/m9_spec.lua", "tests/m10_spec.lua", "tests/m11_spec.lua"]


def main():
    if not os.path.exists(os.path.join(ROOT, "Libs", "NyteCore", "embed.xml")):
        sys.exit("Libs/NyteCore is missing: run tools/install.ps1 first")
    failed = 0
    for spec in SPECS:
        path = os.path.join(ROOT, spec).replace("\\", "/")
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute("arg = { [0] = ... }", path)
        try:
            result = lua.execute("return dofile(arg[0])")
        except Exception as e:  # spec raised
            print(f"{spec}: ERROR {e}")
            failed += 1
            continue
        failed += int(result or 0)
    print("ALL PASSED" if not failed else f"{failed} FAILED")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
