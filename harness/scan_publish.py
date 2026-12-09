"""Safeguard 5 (plan PDF v2, section 5): before anything is published, scan every file for keys and local paths.

Usage, from the repo root:
    python -X utf8 harness/scan_publish.py                 # every file git tracks or would add (not .env)
    python -X utf8 harness/scan_publish.py out/<run> ...   # also these files or folders (run output, transcripts)

Prints file:line, what was found and a masked excerpt (a found key never prints whole), and exits 1 if anything was
found. Looks for:
  - the values in harness/.env (the real keys), wherever they appear;
  - key shapes: sk-..., Bearer tokens, api_key/token/secret assignments, GitHub, Slack and AWS keys, private keys;
  - local paths: this machine's user name, home folder and repo folder; any path that starts with an upper-case
    drive letter, a colon and a slash or backslash; Git Bash's one-letter drive folders; a home folder other than the
    container's tester.
Nothing is sent anywhere; the scan is local.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP_DIRS = {".git", "__pycache__", ".pytest_cache", "node_modules"}
SKIP_FILES = {".env"}  # the keys themselves: never published, git-ignored

KEY_SHAPES = [
    ("key: sk- token", re.compile(r"\bsk-[A-Za-z0-9_\-]{16,}")),
    ("key: bearer token", re.compile(r"\bBearer\s+[A-Za-z0-9._\-]{20,}")),
    ("key: assignment", re.compile(r"(?i)\b(api[_-]?key|auth[_-]?token|access[_-]?token|secret)[\"']?\s*[:=]\s*[\"']?"
                                   r"(?!\$\{?|<|\.\.\.|x{4})[A-Za-z0-9._\-]{16,}")),
    ("key: GitHub", re.compile(r"\b(ghp|gho|ghs|ghu)_[A-Za-z0-9]{30,}|\bgithub_pat_[A-Za-z0-9_]{30,}")),
    ("key: Slack", re.compile(r"\bxox[abpr]-[A-Za-z0-9\-]{10,}")),
    ("key: AWS", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("key: private key", re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")),
]
PATH_SHAPES = [
    # An upper-case drive letter, then a slash, two backslashes (a path inside JSON), or one backslash that isn't a
    # JSON escape: "except X as e:" or a "USD F:" heading followed by an escaped newline isn't a path.
    ("local path: drive letter", re.compile(r"(?<![A-Za-z0-9])[A-Z]:(/|\\\\|\\(?![nrtu\"\\]))[A-Za-z0-9_.\-]")),
    ("local path: Git Bash", re.compile(r"(?<![\w.])/[a-z]/(Users|dev|[A-Z][A-Za-z_]+)/")),
    ("local path: home folder", re.compile(r"/home/(?!tester\b)[a-z_][a-z0-9_\-]*/|/Users/[A-Za-z][^/\s]*/")),
]


def env_secrets():
    """The values in harness/.env: the actual keys, matched exactly wherever they appear."""
    found = []
    try:
        for line in open(os.path.join(ROOT, "harness", ".env"), encoding="utf-8"):
            if "=" in line and not line.lstrip().startswith("#"):
                v = line.split("=", 1)[1].strip().strip("'\"")
                if len(v) >= 8:
                    found.append(v)
    except OSError:
        pass
    return found


def machine_names():
    """This machine's user name, home and repo folders, as they could appear in a transcript or log."""
    names = set()
    for var in ("USERNAME", "USER"):
        v = os.environ.get(var, "")
        if len(v) >= 3 and v not in ("root", "tester", "runner"):
            names.add(v)
    for p in (os.path.expanduser("~"), ROOT):
        for form in (p, p.replace("\\", "/"), p.replace("\\", "\\\\")):
            if len(form) > 3:
                names.add(form)
    return sorted(names, key=len, reverse=True)


def mask(s):
    return s[:4] + "…" + f"({len(s)} chars)" if len(s) > 8 else s[:2] + "…"


def files_to_scan(extra):
    out = []
    listed = subprocess.run(["git", "-c", f"safe.directory={ROOT}", "-C", ROOT, "ls-files", "--cached", "--others",
                             "--exclude-standard"], capture_output=True, text=True).stdout.split("\n")
    out += [os.path.join(ROOT, f) for f in listed if f]
    for e in extra:
        if os.path.isdir(e):
            for root, dirs, files in os.walk(e):
                dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
                out += [os.path.join(root, f) for f in files]
        elif os.path.exists(e):
            out.append(e)
    return [f for f in dict.fromkeys(out) if os.path.basename(f) not in SKIP_FILES and os.path.isfile(f)]


def scan(path, secrets, names):
    hits = []
    try:
        data = open(path, "rb").read()
    except OSError:
        return hits
    if b"\0" in data[:4096]:
        return hits  # binary
    text = data.decode("utf-8", errors="replace")
    for n, line in enumerate(text.splitlines(), 1):
        for s in secrets:
            if s in line:
                hits.append((n, "key: a value from harness/.env", mask(s)))
        for kind, rx in KEY_SHAPES:
            for m in rx.finditer(line):
                hits.append((n, kind, mask(m.group(0))))
        for name in names:
            if name in line:
                hits.append((n, "local path: this machine", mask(name)))
        for kind, rx in PATH_SHAPES:
            for m in rx.finditer(line):
                hits.append((n, kind, line[max(0, m.start() - 10):m.end() + 30].strip()))
    return hits


def main(argv):
    secrets, names = env_secrets(), machine_names()
    files = files_to_scan(argv)
    total = 0
    for f in files:
        for n, kind, excerpt in scan(f, secrets, names):
            total += 1
            try:
                shown = os.path.relpath(f, ROOT)
            except ValueError:  # Windows: a file on another drive has no path relative to the repo
                shown = f
            print(f"{shown}:{n}: {kind}: {excerpt}")
    print(f"scanned {len(files)} files: {total} finding(s)" + ("" if total else ", nothing to remove"))
    return 1 if total else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
