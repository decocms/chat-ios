#!/bin/sh
# Lists UI strings in App/ with no English entry in App/Localizable.xcstrings.
# xcstringstool writes interpolations as %arg; compare with %@/%lld folded the same way.
set -e
dir=$(mktemp -d)
xcrun xcstringstool extract --modern-localizable-strings --SwiftUI $(find App -name '*.swift') -o "$dir" >/dev/null
python3 - "$dir" <<'PY'
import json, os, re, subprocess, sys
d = sys.argv[1]
keys = set()
for f in os.listdir(d):
    out = subprocess.run(["plutil", "-convert", "json", "-o", "-", os.path.join(d, f)], capture_output=True, text=True).stdout
    try: data = json.loads(out)
    except Exception: continue
    for table in data.get("tables", {}).values():
        keys.update(e["key"] for e in table)
cat = json.load(open("App/Localizable.xcstrings"))["strings"]
fold = lambda k: re.sub(r"%(\d+\$)?(@|lld|lf|d|arg)", "%x", k)
have = {fold(k) for k in cat}
for k in sorted(keys):
    if fold(k) not in have: print(k)
PY
rm -rf "$dir"
