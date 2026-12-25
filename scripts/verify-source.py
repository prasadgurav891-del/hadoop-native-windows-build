"""Run in a fresh review directory. Reads the signed archive, never runs its code."""
import hashlib
import json
import os
import subprocess
import tarfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ARCHIVE = "hadoop-3.4.2-src.tar.gz"
BASE = "https://archive.apache.org/dist/hadoop/common/hadoop-3.4.2/"
SHA512 = "2b439bf16fb4bcd21620c1c429a57a6d553cf3346184fd72539ffe4c0ece53522c1beb0e15a68f26d464a45a7a77fd75709d02023f2d53c01bd3be7d420e6357"
REV = "84e8b89ee2ebe6923691205b9e171badde7a495c"
SIGNER = "02085AFB652F796A3B01D11FD737A6F52281FA98"
PATCH = ROOT / "patches/HADOOP-19977.patch"
PATCH_SHA = "b20f06ff95d763012f9a563fd37eeeb10dd01ced9d7432f9d2a757c215be139f"
KEY = ROOT / "keys/ahmar.asc"


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def sha(path, alg="sha256"):
    with Path(path).open("rb") as f:
        return hashlib.file_digest(f, alg).hexdigest()


def fetch(url, path):
    with urllib.request.urlopen(url, timeout=90) as response, Path(path).open("xb") as f:
        require(response.url.startswith("https://"), "insecure redirect")
        while chunk := response.read(1024 * 1024):
            f.write(chunk)


def blob(data):
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def verify():
    for name in (ARCHIVE, ARCHIVE + ".asc", ARCHIVE + ".sha512"):
        fetch(BASE + name, name)
    require(sha(ARCHIVE, "sha512") == SHA512 and
            Path(ARCHIVE + ".sha512").read_text().split()[-1].lower() == SHA512, "archive checksum")
    require(sha(KEY) == "449868e37bec5cba8002f4a53ae1fb1bb8f594c2813f0de4630b33393d99d9c3", "key changed")
    Path("pgp").mkdir()
    gpg = [os.environ["GPG_EXE"], "--no-options", "--homedir", "pgp", "--no-autostart", "--batch"]
    Path("ahmar.asc").write_bytes(KEY.read_bytes())
    subprocess.run(gpg + ["--import", "ahmar.asc"],
                   check=True)
    status = subprocess.check_output(gpg + ["--status-fd", "1", "--verify", ARCHIVE + ".asc", ARCHIVE], text=True)
    print(status)
    require([s.split()[2] for s in status.splitlines() if s.startswith("[GNUPG:] VALIDSIG ")] == [SIGNER]
            and not any(k in status for k in ("REVKEYSIG", "EXPKEYSIG", "EXPSIG", "BADSIG")), "Apache signer")
    fetch("https://api.github.com/repos/apache/hadoop/git/trees/" + REV + "?recursive=1", "git-tree.json")
    tree = json.loads(Path("git-tree.json").read_bytes())
    require(tree["sha"] == REV and not tree["truncated"], "upstream tree")
    blobs = {r["path"]: r["sha"] for r in tree["tree"] if r["type"] == "blob"}
    base = "hadoop-3.4.2-src"
    count = normalized = 0
    with tarfile.open(ARCHIVE) as tar:
        for item in tar:
            if item.isdir() and item.name == base:
                continue
            require(item.name.startswith(base + "/") and (item.isdir() or item.isfile()), "unexpected entry")
            if item.isfile():
                data = tar.extractfile(item).read()
                wanted = blobs[item.name.split("/", 1)[1]]
                if blob(data) != wanted:
                    require(blob(data.replace(b"\r\n", b"\n")) == wanted, item.name)
                    normalized += 1
                count += 1
        require((count, normalized) == (15562, 31), "source inventory")
        tar.extractall(path="\\\\?\\" + str(Path.cwd()), filter="data")
    require(sha(PATCH) == PATCH_SHA, "patch changed")
    for args in (["--check"], []):
        subprocess.run(["git", "-c", "core.autocrlf=false", "apply", *args, str(PATCH)], cwd=base, check=True)
    manifest = dict(version="3.4.2", source=BASE + ARCHIVE, sha512=SHA512, signing_fingerprint=SIGNER,
                    signature_sha256=sha(ARCHIVE + ".asc"), key_source="https://downloads.apache.org/hadoop/common/KEYS",
                    apache_commit=REV, compared_files=count, normalized_crlf=normalized,
                    patches=[dict(name=PATCH.name, sha256=PATCH_SHA,
                                  upstream="7609530caaa260261a6302a4fb20fa6a26c65110")])
    Path("SOURCE_PROVENANCE.json").write_text(json.dumps(manifest, indent=2), encoding="utf8")
    print(manifest)


if __name__ == "__main__":
    verify()
