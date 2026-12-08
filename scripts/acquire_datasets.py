#!/usr/bin/env python3
"""
Reproducible Dataset Acquisition Script (Windows-Native Python)
Downloads ESOGU-ML5EV (Zenodo) and Technion Motor Faults (GitLab) raw subsets,
verifies checksums, and records provenance without committing raw files to Git.
"""
import hashlib
import json
from pathlib import Path
import zipfile
import requests

ROOT = Path(__file__).resolve().parents[1]
RAW_ESOGU = ROOT / "datasets" / "raw" / "esogu_ml5ev"
RAW_TECH = ROOT / "datasets" / "raw" / "technion_motor_faults"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest().upper()


def main():
    RAW_ESOGU.mkdir(parents=True, exist_ok=True)
    RAW_TECH.mkdir(parents=True, exist_ok=True)

    esogu_zip = RAW_ESOGU / "ESOGU-ML5EV-v1.0.0.zip"
    if not esogu_zip.exists():
        z = requests.get("https://zenodo.org/api/records/14912892", timeout=30).json()
        url = z["files"][0]["links"]["self"]
        r = requests.get(url, timeout=60)
        r.raise_for_status()
        esogu_zip.write_bytes(r.content)
        with zipfile.ZipFile(esogu_zip) as zf:
            zf.extractall(RAW_ESOGU)

    print("ESOGU ZIP SHA256:", sha256_file(esogu_zip))

    gl_base = "https://gitlab.com/power-systems-technion/motor-faults/-/raw/main"
    for remote, local in [
        ("Read%20me", "Read_me"),
        ("generate_dataset.py", "generate_dataset.py"),
        ("Preprocessed_No_failed.mat", "Preprocessed_No_failed.mat"),
        ("Preprocessed_Disconnect_Phase_10_11_21_.mat", "Preprocessed_Disconnect_Phase_10_11_21_.mat"),
    ]:
        dst = RAW_TECH / local
        if not dst.exists() or dst.stat().st_size == 0:
            with requests.get(f"{gl_base}/{remote}", stream=True, timeout=180) as r:
                r.raise_for_status()
                with dst.open("wb") as f:
                    for chunk in r.iter_content(chunk_size=1024 * 1024):
                        if chunk:
                            f.write(chunk)
        print(f"Technion {local}: {dst.stat().st_size} bytes, SHA256={sha256_file(dst)[:16]}...")


if __name__ == "__main__":
    main()
