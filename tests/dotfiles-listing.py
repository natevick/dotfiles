"""One line per file under a home: path, mode, digest. Follows symlinks, since
mise links to the repo where chezmoi copies. JSON and TOML that an app also
writes are compared by value, because the two tools format them differently."""
import hashlib, json, os, sys, tomllib

home = sys.argv[1]
BY_VALUE = {".claude/settings.json": json.load, ".codex/config.toml": tomllib.load, ".grok/config.toml": tomllib.load}
PRIVATE_DIRS = (".ssh", ".codex", ".grok")


def digest(path, rel):
    with open(path, "rb") as f:
        data = json.dumps(BY_VALUE[rel](f), sort_keys=True).encode() if rel in BY_VALUE else f.read()
    return hashlib.sha256(data).hexdigest()[:16]


lines = []
for top, dirs, files in os.walk(home, followlinks=True):
    for name in files:
        path = os.path.join(top, name)
        rel = os.path.relpath(path, home)
        if not os.path.exists(path):
            lines.append(f"{rel} dangling")
            continue
        mode = os.stat(path).st_mode
        # Group and other bits follow the umask, except on files meant to be private.
        kind = ("x" if mode & 0o100 else "-") + ("" if mode & 0o077 else " private")
        lines.append(f"{rel} {kind} {digest(path, rel)}")
for d in PRIVATE_DIRS:
    path = os.path.join(home, d)
    if os.path.isdir(path) and os.listdir(path):  # chezmoi also creates an empty ~/.ssh
        lines.append(f"{d}/ {os.stat(path).st_mode & 0o777:o}")
print("\n".join(sorted(lines)))
