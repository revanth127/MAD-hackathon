#!/usr/bin/env python3
"""Train a small MobileNetV2 classifier and export TFLite for WardWatch.

Dataset layout (one folder per class):
  dataset/pothole/*.jpg
  dataset/damaged_road/*.jpg
  ...

Labels must match lib/core/config/categories.dart ids.
"""
from __future__ import annotations

import argparse
import os
from pathlib import Path

CATEGORIES = [
    "pothole",
    "damaged_road",
    "drainage_sewage",
    "stagnant_water",
    "garbage_mosquito",
    "streetlight",
    "bus_crowding",
]
IMG_SIZE = (224, 224)
BATCH = 16


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", default="dataset", help="dataset root folder")
    ap.add_argument("--out", default="../assets/models/model.tflite", help="output .tflite path")
    ap.add_argument("--epochs", type=int, default=8)
    args = ap.parse_args()

    import tensorflow as tf  # heavy import; only needed when training

    data_dir = Path(args.data)
    for c in CATEGORIES:
        (data_dir / c).mkdir(parents=True, exist_ok=True)

    train_ds = tf.keras.utils.image_dataset_from_directory(
        data_dir,
        labels="inferred",
        label_mode="categorical",
        class_names=CATEGORIES,
        validation_split=0.2,
        subset="training",
        seed=42,
        image_size=IMG_SIZE,
        batch_size=BATCH,
    )
    val_ds = tf.keras.utils.image_dataset_from_directory(
        data_dir,
        labels="inferred",
        label_mode="categorical",
        class_names=CATEGORIES,
        validation_split=0.2,
        subset="validation",
        seed=42,
        image_size=IMG_SIZE,
        batch_size=BATCH,
    )

    autotune = tf.data.AUTOTUNE
    train_ds = train_ds.prefetch(autotune)
    val_ds = val_ds.prefetch(autotune)

    base = tf.keras.applications.MobileNetV2(
        input_shape=IMG_SIZE + (3,), include_top=False, weights="imagenet"
    )
    base.trainable = False

    inputs = tf.keras.Input(shape=IMG_SIZE + (3,))
    x = tf.keras.applications.mobilenet_v2.preprocess_input(inputs)
    x = base(x, training=False)
    x = tf.keras.layers.GlobalAveragePooling2D()(x)
    x = tf.keras.layers.Dropout(0.2)(x)
    outputs = tf.keras.layers.Dense(len(CATEGORIES), activation="softmax")(x)
    model = tf.keras.Model(inputs, outputs)
    model.compile(optimizer="adam", loss="categorical_crossentropy", metrics=["accuracy"])

    model.fit(train_ds, validation_data=val_ds, epochs=args.epochs)

    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    converter = tf.lite.TFLiteConverter.from_keras_model(model)
    tflite_model = converter.convert()
    out.write_bytes(tflite_model)

    labels_path = out.parent / "labels.txt"
    labels_path.write_text("\n".join(CATEGORIES) + "\n")
    print(f"Wrote {out} and {labels_path}")


if __name__ == "__main__":
    main()
