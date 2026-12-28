#!/usr/bin/env python3
"""Prepare WardWatch 4-class dataset from the two Mendeley sources.

Sources (see README.md for licences and download steps):
  - zndzygc3p3 v2: pothole/plain-road and garbage/non-garbage images
  - y6zyrnxbfm v4: water / wet-surface images with YOLO annotations

Outputs a deduped, split dataset:
  <out>/train/{pothole,garbage,stagnant_water,other}/...
  <out>/val/...
  <out>/test/...
  <out>/manifest.json

No data is invented. If the raw datasets are missing, this script exits with
clear instructions.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import random
import shutil
from dataclasses import dataclass
from pathlib import Path
from typing import Iterable

from PIL import Image

CLASSES = ["pothole", "garbage", "stagnant_water", "other"]
IMG_EXTS = {".jpg", ".jpeg", ".png", ".bmp", ".webp"}
SPLIT_RATIOS = {"train": 0.70, "val": 0.15, "test": 0.15}


@dataclass
class Sample:
    src: Path
    label: str
    source: str  # dataset id for manifest


def is_image(p: Path) -> bool:
    return p.is_file() and p.suffix.lower() in IMG_EXTS


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def dhash(p: Path, size: int = 8) -> str | None:
    """Difference hash for near-duplicate detection. Returns None if unreadable."""
    try:
        with Image.open(p) as img:
            img = img.convert("L").resize((size + 1, size))
            pixels = list(img.getdata())
    except Exception:
        return None
    rows = [pixels[i * (size + 1) : (i + 1) * (size + 1)] for i in range(size)]
    bits = []
    for row in rows:
        for i in range(size):
            bits.append(1 if row[i] > row[i + 1] else 0)
    # pack into hex
    val = 0
    for b in bits:
        val = (val << 1) | b
    return f"{val:016x}"


def hamming_hex(a: str, b: str) -> int:
    return (int(a, 16) ^ int(b, 16)).bit_count()


def discover_zndzygc3p3(root: Path) -> list[Sample]:
    """Map QR4Change pothole/garbage dataset to our 4 classes.

    The zip layout varies; we walk and classify by parent folder names.
    Expected concepts (case-insensitive):
      pothole / potholes            -> pothole
      plain road / normal / non-pothole / no pothole -> other
      garbage / garbage dump / litter -> garbage
      non-garbage / clean / no garbage -> other
    """
    samples: list[Sample] = []
    if not root.exists():
        return samples

    # Keyword rules ordered by specificity.
    def label_for(path: Path) -> str | None:
        # Use the folder name containing the image as the primary signal,
        # but also consider the full path for disambiguation.
        parts = [p.lower() for p in path.parts]
        joined = " / ".join(parts)
        name = path.parent.name.lower().strip()

        # Garbage positives
        if any(k in name for k in ["garbage", "dump", "litter", "trash", "waste"]):
            if any(k in name for k in ["non", "no_garbage", "no garbage", "clean", "without"]):
                return "other"
            # "garbage" folder inside "Garbage Dataset"
            if "non" in joined.split(name)[0][-40:]:  # "non-garbage/..." ancestor
                return "other"
            return "garbage"
        # Pothole positives
        if "pothole" in name:
            if any(k in name for k in ["non", "no_pothole", "no pothole", "plain", "normal", "without"]):
                return "other"
            return "pothole"
        # Plain road / negative road
        if any(k in name for k in ["plain", "normal road", "clean road", "non-pothole", "non pothole"]):
            return "other"
        # Non-garbage negatives
        if any(k in name for k in ["non_garbage", "non-garbage", "clean", "no garbage"]):
            return "other"

        # Fallback: look at ancestor folder names.
        for part in reversed(parts[:-1]):
            if "garbage" in part and "non" not in part:
                # ambiguous ancestor; use file's immediate parent only
                pass
            if "pothole" in part and "non" not in part and "plain" not in part:
                pass
        return None

    # Walk all images; also handle nested "Dataset" dirs.
    for p in root.rglob("*"):
        if not is_image(p):
            continue
        lab = label_for(p)
        if lab is None:
            # Try a more permissive ancestor-based heuristic.
            parts_lower = [x.lower() for x in p.parts]
            joined = " ".join(parts_lower)
            parent = p.parent.name.lower()
            # common layouts: "Pothole"/"Plain Road" under "Pothole Dataset"
            if parent in {"pothole", "potholes"}:
                lab = "pothole"
            elif parent in {"plain road", "plain_road", "normal", "non pothole", "non-pothole"}:
                lab = "other"
            elif parent in {"garbage", "garbage_dump", "garbage dump", "trash"}:
                lab = "garbage"
            elif parent in {"non garbage", "non-garbage", "non_garbage", "clean"}:
                lab = "other"
            elif "pothole dataset" in joined and "plain" in parent:
                lab = "other"
            elif "pothole dataset" in joined and "pothole" in parent:
                lab = "pothole"
            elif "garbage dataset" in joined and ("non" in parent or "clean" in parent):
                lab = "other"
            elif "garbage dataset" in joined and ("garbage" in parent or "dump" in parent):
                lab = "garbage"
            else:
                # Unknown layout; skip but record later via manifest warning.
                continue
        samples.append(Sample(src=p, label=lab, source="zndzygc3p3"))

    return samples


def read_yolo_classes(root: Path) -> dict[int, str]:
    """Find classes.txt / obj.names / data.yaml-ish names for YOLO dataset."""
    for name in ["classes.txt", "obj.names", "classes.names"]:
        for cand in root.rglob(name):
            lines = [l.strip() for l in cand.read_text(errors="ignore").splitlines() if l.strip()]
            if lines:
                return {i: l for i, l in enumerate(lines)}
    # fallback: common for this dataset
    return {0: "water", 1: "wet_surface"}


def discover_y6zyrnxbfm(root: Path) -> list[Sample]:
    """Map stagnant-water/wet-surface dataset to our 4 classes.

    Images may be flat with sibling .txt YOLO files, or in images/labels dirs.
    We label an image 'stagnant_water' if any annotation is class water/stagnant,
    else 'other' if it's wet_surface or has no water annotation.
    """
    samples: list[Sample] = []
    if not root.exists():
        return samples

    class_map = read_yolo_classes(root)
    # Normalize class names
    norm = {}
    for k, v in class_map.items():
        vl = v.lower().strip()
        if "water" in vl and "wet" not in vl:
            norm[k] = "stagnant_water"
        elif "stagnant" in vl:
            norm[k] = "stagnant_water"
        elif "wet" in vl:
            norm[k] = "other"
        else:
            norm[k] = "other"

    # Index annotation txt files by stem
    txt_by_stem: dict[str, Path] = {}
    for t in root.rglob("*.txt"):
        if t.name.lower() in {"classes.txt", "obj.names", "classes.names", "readme.txt"}:
            continue
        txt_by_stem.setdefault(t.stem.lower(), t)

    for p in root.rglob("*"):
        if not is_image(p):
            continue
        # skip obvious non-dataset images
        if p.name.startswith("."):
            continue
        ann = txt_by_stem.get(p.stem.lower())
        label = "other"  # default (e.g. wet surface / background)
        if ann is not None:
            try:
                lines = [l.strip() for l in ann.read_text(errors="ignore").splitlines() if l.strip()]
            except Exception:
                lines = []
            labels_in_img = set()
            for line in lines:
                parts = line.split()
                if not parts:
                    continue
                try:
                    cid = int(float(parts[0]))
                except ValueError:
                    continue
                labels_in_img.add(norm.get(cid, "other"))
            if "stagnant_water" in labels_in_img:
                label = "stagnant_water"
            else:
                label = "other"
        else:
            # No annotation: if image path/name hints water, treat cautiously as other.
            # (Do not guess.)
            lower = " ".join(x.lower() for x in p.parts)
            if "water" in lower and "wet" not in lower:
                # Some dumps put images in class-named folders without txts.
                label = "stagnant_water"
            elif "wet" in lower:
                label = "other"
            else:
                # Unannotated and no hint: skip to avoid mislabeling.
                continue

        samples.append(Sample(src=p, label=label, source="y6zyrnxbfm"))

    return samples


def dedupe(samples: list[Sample], phash_threshold: int = 4) -> tuple[list[Sample], dict]:
    """Remove exact and near-duplicate images (global, across classes).

    Policy: keep the first occurrence (after stable sort). Duplicates across
    different classes are dropped and counted as conflicts.
    """
    # stable order
    samples = sorted(samples, key=lambda s: (s.source, s.label, str(s.src).lower()))

    seen_sha: dict[str, Sample] = {}
    kept: list[Sample] = []
    hashes: list[tuple[str, Sample]] = []  # (dhash, sample)
    stats = {
        "input": len(samples),
        "exact_duplicates_removed": 0,
        "near_duplicates_removed": 0,
        "cross_class_conflicts": 0,
        "unreadable_removed": 0,
    }

    for s in samples:
        try:
            sha = sha256_file(s.src)
        except Exception:
            stats["unreadable_removed"] += 1
            continue
        if sha in seen_sha:
            stats["exact_duplicates_removed"] += 1
            if seen_sha[sha].label != s.label:
                stats["cross_class_conflicts"] += 1
            continue

        dh = dhash(s.src)
        if dh is None:
            stats["unreadable_removed"] += 1
            continue

        # near-dup check (linear scan; dataset sizes are a few thousand, fine)
        is_dup = False
        for existing_dh, existing_s in hashes:
            if hamming_hex(dh, existing_dh) <= phash_threshold:
                stats["near_duplicates_removed"] += 1
                if existing_s.label != s.label:
                    stats["cross_class_conflicts"] += 1
                is_dup = True
                break
        if is_dup:
            continue

        seen_sha[sha] = s
        hashes.append((dh, s))
        kept.append(s)

    stats["kept"] = len(kept)
    return kept, stats


def split_samples(samples: list[Sample], seed: int) -> dict[str, list[Sample]]:
    rng = random.Random(seed)
    by_class: dict[str, list[Sample]] = {c: [] for c in CLASSES}
    for s in samples:
        by_class.setdefault(s.label, []).append(s)

    out: dict[str, list[Sample]] = {"train": [], "val": [], "test": []}
    for label, items in by_class.items():
        rng.shuffle(items)
        n = len(items)
        n_train = int(n * SPLIT_RATIOS["train"])
        n_val = int(n * SPLIT_RATIOS["val"])
        # remainder goes to test to keep totals consistent
        train_items = items[:n_train]
        val_items = items[n_train : n_train + n_val]
        test_items = items[n_train + n_val :]
        # guard tiny classes
        if n > 0 and not test_items:
            # move one from train if possible
            if len(train_items) > 1:
                test_items = [train_items.pop()]
            elif len(val_items) > 1:
                test_items = [val_items.pop()]
        for it in train_items:
            out["train"].append(it)
        for it in val_items:
            out["val"].append(it)
        for it in test_items:
            out["test"].append(it)
    return out


def safe_link_or_copy(src: Path, dst: Path) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    # Copy (not symlink) so the prepared set is self-contained.
    shutil.copy2(src, dst)


def write_split(split_map: dict[str, list[Sample]], out: Path) -> dict:
    manifest: dict = {"classes": CLASSES, "splits": {}}
    for split, items in split_map.items():
        split_info: dict = {"total": 0, "by_class": {c: 0 for c in CLASSES}}
        for s in items:
            ext = s.src.suffix.lower() or ".jpg"
            # stable unique name
            digest = hashlib.sha1((s.source + "|" + str(s.src)).encode()).hexdigest()[:12]
            name = f"{s.label}_{digest}{ext}"
            dst = out / split / s.label / name
            safe_link_or_copy(s.src, dst)
            split_info["total"] += 1
            split_info["by_class"][s.label] = split_info["by_class"].get(s.label, 0) + 1
        manifest["splits"][split] = split_info
    return manifest


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", default="ml_training/raw", help="raw download directory")
    ap.add_argument("--out", default="ml_training/prepared", help="output prepared directory")
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--phash-threshold", type=int, default=4, help="dHash Hamming distance for near-dupes")
    args = ap.parse_args()

    raw = Path(args.raw)
    out = Path(args.out)

    z_path = raw / "zndzygc3p3"
    y_path = raw / "y6zyrnxbfm"

    missing = [str(p) for p in (z_path, y_path) if not p.exists()]
    if missing:
        print("ERROR: Missing raw dataset folder(s):")
        for m in missing:
            print(f"  - {m}")
        print()
        print("Download instructions (manual, CC BY 4.0):")
        print("  1) https://data.mendeley.com/datasets/zndzygc3p3/2  -> save zip as ml_training/raw/zndzygc3p3-2.zip, unzip to ml_training/raw/zndzygc3p3/")
        print("  2) https://data.mendeley.com/datasets/y6zyrnxbfm/4  -> save zip as ml_training/raw/y6zyrnxbfm-4.zip, unzip to ml_training/raw/y6zyrnxbfm/")
        print("See ml_training/README.md for details. No data was invented.")
        raise SystemExit(2)

    print(f"Scanning {z_path} ...")
    s1 = discover_zndzygc3p3(z_path)
    print(f"  found {len(s1)} labelled images from zndzygc3p3")
    print(f"Scanning {y_path} ...")
    s2 = discover_y6zyrnxbfm(y_path)
    print(f"  found {len(s2)} labelled images from y6zyrnxbfm")

    all_samples = s1 + s2
    if not all_samples:
        print("ERROR: No images discovered. Check that the zips were extracted into the expected folders.")
        print("Expected: ml_training/raw/zndzygc3p3/... and ml_training/raw/y6zyrnxbfm/...")
        raise SystemExit(3)

    by_class = {}
    for s in all_samples:
        by_class[s.label] = by_class.get(s.label, 0) + 1
    print("Class counts before dedupe:", by_class)

    kept, dedupe_stats = dedupe(all_samples, phash_threshold=args.phash_threshold)
    print("Dedupe stats:", json.dumps(dedupe_stats, indent=2))

    by_class_after = {}
    for s in kept:
        by_class_after[s.label] = by_class_after.get(s.label, 0) + 1
    print("Class counts after dedupe:", by_class_after)

    # reset output dir
    if out.exists():
        shutil.rmtree(out)
    (out / "train").mkdir(parents=True, exist_ok=True)
    (out / "val").mkdir(parents=True, exist_ok=True)
    (out / "test").mkdir(parents=True, exist_ok=True)

    splits = split_samples(kept, seed=args.seed)
    manifest = write_split(splits, out)
    manifest["seed"] = args.seed
    manifest["phash_threshold"] = args.phash_threshold
    manifest["sources"] = {
        "zndzygc3p3": {
            "url": "https://data.mendeley.com/datasets/zndzygc3p3/2",
            "doi": "10.17632/zndzygc3p3.2",
            "license": "CC BY 4.0",
        },
        "y6zyrnxbfm": {
            "url": "https://data.mendeley.com/datasets/y6zyrnxbfm/4",
            "doi": "10.17632/y6zyrnxbfm.4",
            "license": "CC BY 4.0",
        },
    }
    manifest["before_dedupe"] = by_class
    manifest["dedupe"] = dedupe_stats
    manifest["after_dedupe"] = by_class_after

    manifest_path = out / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2))
    print(f"Wrote {manifest_path}")
    print(json.dumps(manifest["splits"], indent=2))


if __name__ == "__main__":
    main()
