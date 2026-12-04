#!/usr/bin/env python3
"""Every L("key") in Sources must exist in the pt-BR Localizable.strings."""
import re, glob, sys
keys = set(re.findall(r'^"((?:[^"\\]|\\.)*)" =', open("Resources/pt-BR.lproj/Localizable.strings", encoding="utf-8").read(), re.M))
keys = {k.replace('\\"', '"').replace("\\n", "\n") for k in keys}
missing = []
for f in glob.glob("Sources/*.swift"):
    for m in re.finditer(r'\bL\("((?:[^"\\]|\\.)*)"', open(f, encoding="utf-8").read()):
        k = m.group(1).replace('\\"', '"')
        if k not in keys and k != "System default": missing.append((f, k))
for f, k in missing: print("MISSING", f, k)
sys.exit(1 if missing else 0)
