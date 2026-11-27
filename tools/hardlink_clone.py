"""Make a hard-link clone of a test install (files linked, dirs created).
Logs and SaveData are skipped. Files under Config and Mods are copied, not linked: the game and
the test runners rewrite them in place, and a write through a hard link changes every clone and
the source."""
import os, shutil, sys
src, dst = sys.argv[1], sys.argv[2]
SKIP = {"logs", "savedata"}
COPY = {"config", "mods"}
linked = copied = 0
for root, dirs, files in os.walk(src):
    rel = os.path.relpath(root, src)
    dirs[:] = [d for d in dirs if d.lower() not in SKIP]
    os.makedirs(os.path.join(dst, rel), exist_ok=True)
    copy = any(part.lower() in COPY for part in rel.split(os.sep))
    for f in files:
        s, d = os.path.join(root, f), os.path.join(dst, rel, f)
        if os.path.exists(d):
            continue
        if copy:
            shutil.copy2(s, d); copied += 1
        else:
            os.link(s, d); linked += 1
print("linked", linked, "copied", copied)
