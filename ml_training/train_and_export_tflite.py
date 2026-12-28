#!/usr/bin/env python3
"""Train MobileNetV3Small (transfer learning) for WardWatch and export TFLite.

Expected data layout (produced by prepare_dataset.py):
  <data>/train/{pothole,garbage,stagnant_water,other}/...
  <data>/val/...
  <data>/test/...

Outputs:
  - <out> (default assets/models/model.tflite)
  - <out_dir>/labels.txt
  - ml_training/runs/checkpoints/ (best + last)
  - ml_training/runs/history.json
  - ml_training/runs/test_report.json
  - ml_training/runs/test_report.md

This script does NOT invent data. It fails clearly if the prepared dataset is missing.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path

CLASSES = ["pothole", "garbage", "stagnant_water", "other"]
IMG_SIZE = (224, 224)


def build_model(num_classes: int, img_size=IMG_SIZE):
    import tensorflow as tf

    inputs = tf.keras.Input(shape=img_size + (3,), name="image")
    # Augmentation (active only during training)
    aug = tf.keras.Sequential(
        [
            tf.keras.layers.RandomFlip("horizontal"),
            tf.keras.layers.RandomRotation(0.08),
            tf.keras.layers.RandomZoom(0.15),
            tf.keras.layers.RandomContrast(0.15),
        ],
        name="augmentation",
    )
    x = aug(inputs)
    # MobileNetV3 expects inputs in [-1, 1]
    x = tf.keras.layers.Rescaling(1.0 / 127.5, offset=-1.0, name="rescale_to_m1_p1")(x)

    base = tf.keras.applications.MobileNetV3Small(
        input_shape=img_size + (3,),
        include_top=False,
        weights="imagenet",
        pooling=None,
    )
    base.trainable = False
    x = base(x, training=False)
    x = tf.keras.layers.GlobalAveragePooling2D(name="gap")(x)
    x = tf.keras.layers.Dropout(0.25, name="dropout")(x)
    outputs = tf.keras.layers.Dense(num_classes, activation="softmax", name="classifier")(x)
    model = tf.keras.Model(inputs, outputs, name="wardwatch_mnv3s")
    return model, base


def make_datasets(data_dir: Path, batch: int, seed: int):
    import tensorflow as tf

    common = dict(
        labels="inferred",
        label_mode="int",
        class_names=CLASSES,
        image_size=IMG_SIZE,
        batch_size=batch,
        seed=seed,
    )
    train_ds = tf.keras.utils.image_dataset_from_directory(data_dir / "train", shuffle=True, **common)
    val_ds = tf.keras.utils.image_dataset_from_directory(data_dir / "val", shuffle=False, **common)
    test_ds = tf.keras.utils.image_dataset_from_directory(data_dir / "test", shuffle=False, **common)

    autotune = tf.data.AUTOTUNE
    # class weights from train distribution
    counts = {c: 0 for c in CLASSES}
    for c in CLASSES:
        counts[c] = len([p for p in (data_dir / "train" / c).glob("*") if p.is_file()])
    total = sum(counts.values()) or 1
    class_weight = {i: (total / (len(CLASSES) * max(counts[c], 1))) for i, c in enumerate(CLASSES)}

    return (
        train_ds.prefetch(autotune),
        val_ds.prefetch(autotune),
        test_ds.prefetch(autotune),
        counts,
        class_weight,
    )


def evaluate_per_class(model, test_ds, class_names):
    import numpy as np

    y_true = []
    y_pred = []
    y_prob = []
    for batch_x, batch_y in test_ds:
        probs = model.predict(batch_x, verbose=0)
        y_prob.extend(probs.tolist())
        y_pred.extend(probs.argmax(axis=1).tolist())
        y_true.extend(batch_y.numpy().astype(int).tolist())

    y_true = np.array(y_true)
    y_pred = np.array(y_pred)
    y_prob = np.array(y_prob)

    n = len(class_names)
    conf = [[0] * n for _ in range(n)]
    for t, p in zip(y_true, y_pred):
        conf[int(t)][int(p)] += 1

    per_class = {}
    for i, name in enumerate(class_names):
        tp = conf[i][i]
        fp = sum(conf[j][i] for j in range(n) if j != i)
        fn = sum(conf[i][j] for j in range(n) if j != i)
        support = sum(conf[i])
        precision = tp / (tp + fp) if (tp + fp) else 0.0
        recall = tp / (tp + fn) if (tp + fn) else 0.0
        f1 = (2 * precision * recall / (precision + recall)) if (precision + recall) else 0.0
        per_class[name] = {
            "precision": round(precision, 4),
            "recall": round(recall, 4),
            "f1": round(f1, 4),
            "support": int(support),
        }

    accuracy = float((y_true == y_pred).mean()) if len(y_true) else 0.0
    macro_f1 = sum(v["f1"] for v in per_class.values()) / max(len(per_class), 1)
    return {
        "accuracy": round(accuracy, 4),
        "macro_f1": round(macro_f1, 4),
        "per_class": per_class,
        "confusion_matrix": {"labels": class_names, "matrix": conf},
        "num_samples": int(len(y_true)),
    }


def write_report_md(report: dict, out_path: Path, meta: dict) -> None:
    lines = []
    lines.append("# WardWatch classifier test report")
    lines.append("")
    lines.append("This report is generated from a real evaluation on the held-out `test/` split.")
    lines.append("")
    lines.append("## Run metadata")
    for k, v in meta.items():
        lines.append(f"- {k}: {v}")
    lines.append("")
    lines.append("## Overall")
    lines.append(f"- Test samples: {report['num_samples']}")
    lines.append(f"- Accuracy: {report['accuracy']:.4f}")
    lines.append(f"- Macro F1: {report['macro_f1']:.4f}")
    lines.append("")
    lines.append("## Per-class results")
    lines.append("")
    lines.append("| class | precision | recall | f1 | support |")
    lines.append("|---|---:|---:|---:|---:|")
    for name, m in report["per_class"].items():
        lines.append(f"| {name} | {m['precision']:.4f} | {m['recall']:.4f} | {m['f1']:.4f} | {m['support']} |")
    lines.append("")
    lines.append("## Confusion matrix")
    lines.append("")
    labels = report["confusion_matrix"]["labels"]
    matrix = report["confusion_matrix"]["matrix"]
    header = "| true \\ pred | " + " | ".join(labels) + " |"
    sep = "|---|" + "|".join(["---:"] * len(labels)) + "|"
    lines.append(header)
    lines.append(sep)
    for i, row in enumerate(matrix):
        lines.append("| " + labels[i] + " | " + " | ".join(str(x) for x in row) + " |")
    lines.append("")
    out_path.write_text("\n".join(lines))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default="ml_training/prepared", help="prepared dataset root")
    ap.add_argument("--out", default="assets/models/model.tflite", help="output .tflite path")
    ap.add_argument("--epochs", type=int, default=12, help="warmup epochs (frozen base)")
    ap.add_argument("--fine-tune-epochs", type=int, default=8, help="fine-tune epochs")
    ap.add_argument("--batch", type=int, default=32)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--lr", type=float, default=1e-3)
    ap.add_argument("--fine-tune-lr", type=float, default=1e-4)
    ap.add_argument("--fine-tune-at", type=int, default=-40, help="unfreeze base layers from this index (negative = from end)")
    args = ap.parse_args()

    # Reproducibility
    os.environ.setdefault("TF_DETERMINISTIC_OPS", "1")
    import tensorflow as tf
    import numpy as np

    random_seed = args.seed
    tf.keras.utils.set_random_seed(random_seed)

    data_dir = Path(args.data)
    for split in ("train", "val", "test"):
        for c in CLASSES:
            d = data_dir / split / c
            if not d.exists():
                raise SystemExit(
                    f"Missing prepared dataset directory: {d}\n"
                    f"Run: python ml_training/prepare_dataset.py --raw ml_training/raw --out {data_dir}"
                )

    train_ds, val_ds, test_ds, train_counts, class_weight = make_datasets(data_dir, args.batch, args.seed)
    print("Train class counts:", train_counts)
    print("Class weights:", class_weight)

    model, base = build_model(len(CLASSES), IMG_SIZE)
    model.compile(
        optimizer=tf.keras.optimizers.Adam(args.lr),
        loss=tf.keras.losses.SparseCategoricalCrossentropy(),
        metrics=["accuracy"],
    )
    model.summary()

    runs_dir = Path("ml_training/runs")
    ckpt_dir = runs_dir / "checkpoints"
    ckpt_dir.mkdir(parents=True, exist_ok=True)

    callbacks = [
        tf.keras.callbacks.ModelCheckpoint(
            filepath=str(ckpt_dir / "best.keras"),
            monitor="val_accuracy",
            save_best_only=True,
            save_weights_only=False,
        ),
        tf.keras.callbacks.ModelCheckpoint(
            filepath=str(ckpt_dir / "last.keras"),
            monitor="val_accuracy",
            save_best_only=False,
            save_weights_only=False,
        ),
        tf.keras.callbacks.EarlyStopping(
            monitor="val_accuracy", patience=4, restore_best_weights=True
        ),
        tf.keras.callbacks.ReduceLROnPlateau(
            monitor="val_loss", factor=0.5, patience=2, min_lr=1e-6
        ),
    ]

    print("== Warmup (frozen base) ==")
    history_warmup = model.fit(
        train_ds,
        validation_data=val_ds,
        epochs=args.epochs,
        class_weight=class_weight,
        callbacks=callbacks,
    )

    # Fine-tune
    print("== Fine-tune ==")
    base.trainable = True
    fine_tune_at = args.fine_tune_at
    if fine_tune_at < 0:
        fine_tune_at = max(0, len(base.layers) + fine_tune_at)
    for layer in base.layers[:fine_tune_at]:
        layer.trainable = False
    model.compile(
        optimizer=tf.keras.optimizers.Adam(args.fine_tune_lr),
        loss=tf.keras.losses.SparseCategoricalCrossentropy(),
        metrics=["accuracy"],
    )
    history_ft = model.fit(
        train_ds,
        validation_data=val_ds,
        epochs=args.epochs + args.fine_tune_epochs,
        initial_epoch=len(history_warmup.history.get("accuracy", [])),
        class_weight=class_weight,
        callbacks=callbacks,
    )

    # Merge history
    history = {}
    for k in set(list(history_warmup.history.keys()) + list(history_ft.history.keys())):
        history[k] = list(history_warmup.history.get(k, [])) + list(history_ft.history.get(k, []))
    (runs_dir / "history.json").write_text(json.dumps(history, indent=2))

    # Evaluate on real test split
    print("== Evaluate on test split ==")
    report = evaluate_per_class(model, test_ds, CLASSES)
    report["train_counts"] = train_counts
    (runs_dir / "test_report.json").write_text(json.dumps(report, indent=2))

    meta = {
        "model": "MobileNetV3Small",
        "input_size": f"{IMG_SIZE[0]}x{IMG_SIZE[1]}",
        "classes": ", ".join(CLASSES),
        "seed": args.seed,
        "batch": args.batch,
        "warmup_epochs": args.epochs,
        "fine_tune_epochs": args.fine_tune_epochs,
        "fine_tune_lr": args.fine_tune_lr,
        "data_dir": str(data_dir),
    }
    write_report_md(report, runs_dir / "test_report.md", meta)
    print(json.dumps({"accuracy": report["accuracy"], "macro_f1": report["macro_f1"]}, indent=2))
    print("Per-class:")
    for k, v in report["per_class"].items():
        print(f"  {k}: {v}")

    # Export TFLite (float32, with built-in preprocessing)
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    converter = tf.lite.TFLiteConverter.from_keras_model(model)
    # Default (float32) for broad tflite_flutter compatibility.
    tflite_model = converter.convert()
    out.write_bytes(tflite_model)

    labels_path = out.parent / "labels.txt"
    labels_path.write_text("\n".join(CLASSES) + "\n")

    # Also save a small model card
    model_card = {
        "name": "wardwatch-mnv3s-4class",
        "version": "untrained-placeholder-until-real-run",
        "architecture": "MobileNetV3Small + GAP + Dropout(0.25) + Dense(4, softmax)",
        "input": {"size": [IMG_SIZE[0], IMG_SIZE[1], 3], "dtype": "float32", "range": "[0,255] raw pixels; model rescales internally to [-1,1]"},
        "output": {"type": "softmax", "classes": CLASSES},
        "labels_file": "labels.txt",
        "training": {
            "transfer_learning": True,
            "base": "MobileNetV3Small (ImageNet)",
            "note": "Run train_and_export_tflite.py after preparing the dataset to produce a real trained model and real test_report.",
        },
    }
    (out.parent / "model_card.json").write_text(json.dumps(model_card, indent=2))

    print(f"Wrote {out}")
    print(f"Wrote {labels_path}")
    print(f"Wrote {runs_dir / 'test_report.json'}")
    print(f"Wrote {runs_dir / 'test_report.md'}")


if __name__ == "__main__":
    main()
