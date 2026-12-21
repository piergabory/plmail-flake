import os
from pathlib import Path
import re
import subprocess
import sys


FLAKE = Path("flake.nix")
PACKAGE = Path("pkgs/plmail/default.nix")
README = Path("README.md")
UPSTREAM = "github:karatektus/pl_mail/"
TAG = r"v[0-9]+\.[0-9]+\.[0-9]+"
HASH = r"sha256-[A-Za-z0-9+/]{43}="


def replace_once(path, pattern, replacement):
    updated, count = re.subn(pattern, replacement, path.read_text())
    if count != 1:
        sys.exit(f"Expected one match for {pattern!r} in {path}, found {count}")
    path.write_text(updated)


def version(tag):
    return tuple(map(int, tag[1:].split(".")))


def update(tag):
    if not re.fullmatch(TAG, tag):
        sys.exit(f"Expected a stable plMail release tag, got {tag!r}")

    pinned_tags = re.findall(re.escape(UPSTREAM) + f'({TAG})"', FLAKE.read_text())
    if len(pinned_tags) != 1:
        sys.exit(f"Expected one tagged plMail input in {FLAKE}")
    current = pinned_tags[0]
    if version(tag) <= version(current):
        print(f"plMail is already at {current}; latest release is {tag}.")
        return

    replace_once(FLAKE, re.escape(UPSTREAM + current), UPSTREAM + tag)
    replace_once(PACKAGE, re.escape(f'version = "{current[1:]}"'), f'version = "{tag[1:]}"')
    guide = "https://github.com/karatektus/pl_mail/blob/"
    replace_once(README, re.escape(guide + current), guide + tag)
    subprocess.run(["nix", "flake", "update", "plmail"], check=True)

    # Nix reports the actual hash of a completed fixed-output build. Retry only
    # for the two plMail hashes we own; other build errors must stop the update.
    fields = {"composer-vendor": "vendorHash", "importmap": "outputHash"}
    mismatch = re.compile(
        rf"^error: hash mismatch in fixed-output derivation '/nix/store/[^/]+"
        rf"-plmail-(composer-vendor|importmap)-{re.escape(tag[1:])}\.drv':\s*"
        rf"specified:\s*({HASH})\s*got:\s*({HASH})\s*$",
        re.MULTILINE,
    )
    for _ in range(len(fields) + 1):
        result = subprocess.run(
            ["nix", "build", ".#plmail", "--no-link"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            env={**os.environ, "NO_COLOR": "1"},
        )
        print(result.stdout, end="", flush=True)
        if result.returncode == 0:
            print("Package built; running the NixOS upgrade regression test.", flush=True)
            subprocess.run(
                [
                    "nix",
                    "build",
                    ".#checks.x86_64-linux.nixos",
                    "--no-link",
                    "--print-build-logs",
                ],
                check=True,
            )
            return
        matches = mismatch.findall(result.stdout)
        if len(matches) != 1 or matches[0][0] not in fields:
            sys.exit(result.returncode)
        derivation, specified, actual = matches[0]
        field = fields.pop(derivation)
        replace_once(PACKAGE, re.escape(f'{field} = "{specified}"'), f'{field} = "{actual}"')
    sys.exit("The updated plMail package did not build")


if __name__ == "__main__":
    update(sys.argv[1])
