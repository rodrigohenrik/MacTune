#!/usr/bin/env python3
"""Every L("key") in Sources must exist in each Resources/<lang>.lproj/Localizable.strings,
and every translation must keep the same format placeholders as its key."""
import re, glob, sys

PAT = r'^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";'
src_keys = set()
for f in glob.glob("Sources/*.swift"):
    for m in re.finditer(r'\bL\("((?:[^"\\]|\\.)*)"', open(f, encoding="utf-8").read()):
        k = m.group(1).replace('\\"', '"')
        if k != "System default": src_keys.add(k)

def ph(s): return sorted(re.findall(r'%(?:\.\d+)?l?[@dfs]|%%', s))
bad = 0
for path in sorted(glob.glob("Resources/*.lproj/Localizable.strings")):
    lang = path.split("/")[1]
    if lang == "en.lproj": continue
    tr = {k.replace('\\"', '"').replace("\\n", "\n"): v for k, v in re.findall(PAT, open(path, encoding="utf-8").read(), re.M)}
    for k in sorted(src_keys - set(tr)): print("MISSING", lang, k); bad += 1
    for k, v in tr.items():
        if ph(k) != ph(v): print("PLACEHOLDER", lang, k); bad += 1
sys.exit(1 if bad else 0)
