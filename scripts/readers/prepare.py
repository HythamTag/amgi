#!/usr/bin/env python3
"""Puts the readers for handwriting and the handwritten letters into the app.

    python3 prepare.py            needs Xcode, coremltools, onnx and numpy
    python3 prepare.py --check    says whether everything is there

They are too large for this repository. Every file comes from a fixed version
and is compared with its checksum. The app works without them: it then offers
only the online reader, and letters that every iPad has.
"""
import hashlib
import json
import shutil
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
READERS = ROOT / "AmgiApp/Resources/Readers"
FONTS = ROOT / "AmgiApp/Resources/Fonts"

# AGPL-3.0-only, like this app.
TEXLET = "https://huggingface.co/aloudreader/texlet/resolve/d4585c397c478745e06eb48be234ee320a8327a8/"
TEXLET_FILES = {
    "onnx/int8/encoder.onnx": "ee0a9d6f6fe1f85d23934773880fcbac826102b5a711db01f623a8a2002fd68f",
    "onnx/int8/decoder.onnx": "b2550e0fe2765dd9e19b7a2a0d60efea18e97e5e911d0d6ee81ae24dec0464ed",
    "tokenizer_meta.json": "f3eeeb0a71bd8e2af0df94c3bb211daa34ec25f5ee379730ef682f0943ba2614",
    "LICENSE": "0d96a4ff68ad6d4b6f1f30f713b18d5184912ba8dd389f86aa7710db079abcb0",
    "NOTICE": "c26e970191ef31eae77afaa2503a9f71af7d25c0d615a78eb45c83ca27c3d39d",
}

# Apache-2.0. The numbers of TexTeller 3 in 16 bits.
TEXTELLER = "https://huggingface.co/onnx-community/TexTeller3-ONNX/resolve/ed90c6164810242882ca90863bb85697a76f4841/"
TEXTELLER_FILES = {
    "onnx/encoder_model_fp16.onnx": "b90ed96becbc50b43c5c55d636c4aa55dac7227375ee174cb069b694c5c9cf45",
    "onnx/decoder_model_merged_fp16.onnx": "8738affeb42c64ce33e1c732df27354dc43b8b0bc6dce1f3af76657f317521f8",
    "tokenizer.json": "ec4ca954798a092faf6fefcfa47fb5f85d76cdf6ab170b624ae1a683d53dae14",
}
TEXTELLER_NOTICE = """TexTeller 3, a reader for formulas, by OleehyO
https://github.com/OleehyO/TexTeller

Licensed under the Apache License, Version 2.0:
https://www.apache.org/licenses/LICENSE-2.0

Changed for this app: turned into Core ML, with its large tables in 8 bits.
The source of the numbers is https://huggingface.co/onnx-community/TexTeller3-ONNX
"""

# SIL Open Font License. Git names a file by its checksum.
LETTERS = "https://raw.githubusercontent.com/google/fonts/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl/"
LETTERS_FILES = {
    "patrickhand/PatrickHand-Regular.ttf": "fb45ccdbd344ab7f9f4ae98792521405e48cda3e",
    "caveat/Caveat[wght].ttf": "f84acf2ce2d1b3329b194749530dbaec047e6df6",
    "kalam/Kalam-Regular.ttf": "0c956a29348e69bff24a1ae8952fd0b42569311c",
    "architectsdaughter/ArchitectsDaughter-Regular.ttf": "d0d88ba0cbf5dcceac4791721becd4d75e64c31f",
    "shadowsintolight/ShadowsIntoLight.ttf": "903e32be5e3dbc418dea268b28bc3432bde14a10",
    "handlee/Handlee-Regular.ttf": "02a94e14f721c60f0c4fd309eedfe4a4d8dbbf60",
    "patrickhand/OFL.txt": "4d5f9447f48357b6a4ac294604954b274059d119",
    "caveat/OFL.txt": "6e5220c9576d98dfc684e550ddf0d87f68b3edc5",
    "kalam/OFL.txt": "6dd809659a8ccace7ccee108d024d33cd4f936da",
    "architectsdaughter/OFL.txt": "06117d9dfe08e8ac9818115cc1898c05a197c27f",
    "shadowsintolight/OFL.txt": "06117d9dfe08e8ac9818115cc1898c05a197c27f",
    "handlee/OFL.txt": "85a004090263a1b45f67bab25cf998a4ac2f878d",
}

RESULT = [READERS / name for name in (
    "texteller_enc.mlmodelc", "texteller_dec.mlmodelc", "texteller_pieces.json",
    "texlet_enc.mlmodelc", "texlet_dec.mlmodelc", "texlet_signs.json",
)] + [FONTS / Path(name).name for name in LETTERS_FILES if name.endswith(".ttf")]


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def git_sha(data):
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def fetch(base, files, folder, checksum):
    for name, wanted in files.items():
        with urllib.request.urlopen(base + urllib.parse.quote(name), timeout=120) as answer:
            data = answer.read()
        if checksum(data) != wanted:
            sys.exit(f"{name} is not the file it should be")
        path = folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        print(f"{name}: {len(data)} bytes", flush=True)


def pieces(path):
    """The LaTeX of every token. What is never part of a formula is empty."""
    tokenizer = json.loads(path.read_text())
    # The tokenizer writes every byte as a letter that can be seen.
    seen = [*range(33, 127), *range(161, 173), *range(174, 256)]
    byte = {chr(value): value for value in seen}
    byte |= {chr(256 + number): value for number, value in enumerate(sorted(set(range(256)) - set(seen)))}
    found = [""] * (max(tokenizer["model"]["vocab"].values()) + 1)
    added = [token["id"] for token in tokenizer["added_tokens"]]
    found += [""] * (max(added) + 1 - len(found))
    for text, number in tokenizer["model"]["vocab"].items():
        raw = bytes(byte[letter] for letter in text)
        if number not in added and all(value in (9, 10) or 32 <= value < 127 for value in raw):
            found[number] = raw.decode("ascii")
    return found


def compiled(package):
    """Core ML reads a model faster after Xcode has prepared it."""
    subprocess.run(["xcrun", "coremlcompiler", "compile", package, READERS], check=True, stdout=subprocess.DEVNULL)


def prepare(work):
    fetch(LETTERS, LETTERS_FILES, work / "letters", git_sha)
    for name in LETTERS_FILES:
        # Every licence has the same name.
        target = Path(name).name if name.endswith(".ttf") else f"{Path(name).parent.name}-OFL.txt"
        shutil.copyfile(work / "letters" / name, FONTS / target)

    fetch(TEXLET, TEXLET_FILES, work / "texlet", sha256)
    converter = Path(__file__).with_name("texlet_to_coreml.py")
    subprocess.run([sys.executable, converter, work / "texlet/onnx/int8", work / "texlet/coreml"], check=True)
    for part in ("enc", "dec"):
        compiled(work / f"texlet/coreml/texlet_{part}.mlpackage")
    signs = json.loads((work / "texlet/tokenizer_meta.json").read_text())["vocab"]
    (READERS / "texlet_signs.json").write_text(json.dumps(signs))
    for name in ("LICENSE", "NOTICE"):
        shutil.copyfile(work / "texlet" / name, READERS / f"texlet-{name}.txt")

    fetch(TEXTELLER, TEXTELLER_FILES, work / "texteller", sha256)
    converter = Path(__file__).with_name("texteller_to_coreml.py")
    subprocess.run([sys.executable, converter, work / "texteller/onnx", work / "texteller/coreml"], check=True)
    for part in ("enc", "dec"):
        compiled(work / f"texteller/coreml/texteller_{part}.mlpackage")
    (READERS / "texteller_pieces.json").write_text(json.dumps(pieces(work / "texteller/tokenizer.json")))
    (READERS / "texteller-NOTICE.txt").write_text(TEXTELLER_NOTICE)


if __name__ == "__main__":
    if "--check" not in sys.argv:
        with tempfile.TemporaryDirectory() as folder:
            prepare(Path(folder))
    missing = [str(path.relative_to(ROOT)) for path in RESULT if not path.exists()]
    sys.exit("Missing: " + ", ".join(missing) if missing else None)
