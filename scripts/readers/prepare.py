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

# Apache-2.0.
PLUS = "https://huggingface.co/bitsbyteslab/PP-FormulaNet_plus-S-CoreML/resolve/89fe0fbe7554a193e6e6da711bd3774a2a400b08/"
PLUS_FILES = {
    "embedding_q8.bin": "5c14b3dbcd8ab775cd2166efcd2484b4c9fb2165f9beddd82fa1f98eb08cde28",
    "vocab_pieces.json": "067dda667a588e285e36d08c17ebdedf21ff6db895bc25b7ac3f775b0632f163",
    "mlpackage/pp_formulanet_plus_s_enc.mlpackage/Manifest.json": "e74b4a7761bf9cd75735610b65341eb83c61564fc5e60105ff5b49d9f524d631",
    "mlpackage/pp_formulanet_plus_s_enc.mlpackage/Data/com.apple.CoreML/model.mlmodel":
        "0f20294b06f7bb1995df69de03ac198d23b1b88fc162685aff6fb7efda1b1108",
    "mlpackage/pp_formulanet_plus_s_enc.mlpackage/Data/com.apple.CoreML/weights/weight.bin":
        "5931434d2082723c4da6dcca3aa8f0c828ba45323fed0c92b6f3fd383d7c45e3",
    "mlpackage/pp_formulanet_plus_s_dec.mlpackage/Manifest.json": "b1c21c2a37b4115bf2e8fa3a6d14319f59b0a575f8186b2c5803664cf7cb7013",
    "mlpackage/pp_formulanet_plus_s_dec.mlpackage/Data/com.apple.CoreML/model.mlmodel":
        "e82dc41a1ab591a101729c892c6d13e784bbf391e72ce85ae8fc5845c476986d",
    "mlpackage/pp_formulanet_plus_s_dec.mlpackage/Data/com.apple.CoreML/weights/weight.bin":
        "c76d88b72873d288f22fc52ab0eab94feff406cc794ff46dc5406b8c53d97d56",
}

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
    "texlet_enc.mlmodelc", "texlet_dec.mlmodelc", "texlet_signs.json",
    "pp_formulanet_plus_s_enc.mlmodelc", "pp_formulanet_plus_s_dec.mlmodelc", "vocab_pieces.json", "embedding_q8.bin",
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

    fetch(PLUS, PLUS_FILES, work / "plus", sha256)
    for part in ("enc", "dec"):
        compiled(work / f"plus/mlpackage/pp_formulanet_plus_s_{part}.mlpackage")
    for name in ("embedding_q8.bin", "vocab_pieces.json"):
        shutil.copyfile(work / "plus" / name, READERS / name)


if __name__ == "__main__":
    if "--check" not in sys.argv:
        with tempfile.TemporaryDirectory() as folder:
            prepare(Path(folder))
    missing = [str(path.relative_to(ROOT)) for path in RESULT if not path.exists()]
    sys.exit("Missing: " + ", ".join(missing) if missing else None)
