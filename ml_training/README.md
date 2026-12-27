# ML training (WardWatch)

This folder contains a **training + TFLite export script** for the civic-issue classifier. The app currently uses the labelled `MockClassifier` (`lib/ml/mock_classifier.dart`). When a real model is produced, place it at `assets/models/model.tflite` and wire a TFLite-backed classifier implementing `lib/core/classifier.dart`.

## Dataset folder structure (you provide images)

Create this structure (one folder per category, matching `lib/core/config/categories.dart` ids):

```
ml_training/dataset/
  pothole/
  damaged_road/
  drainage_sewage/
  stagnant_water/
  garbage_mosquito/
  streetlight/
  bus_crowding/
```

- Put labeled images (`.jpg`/`.png`) in the matching folder.
- Aim for >= 100 images per class for a demo model (more is better); keep classes balanced.
- You can start with a small sample set; the script will work but accuracy will be low.
- Optional: add `dataset/val/<category>/...` for a fixed validation split; otherwise the script uses a random split.

## Train & export

```bash
python -m venv .venv
source .venv/bin/activate
pip install tensorflow pillow numpy
python train_and_export_tflite.py --data dataset --out ../assets/models/model.tflite
```

Outputs:
- `../assets/models/model.tflite` — TFLite model (float32) for `tflite_flutter`.
- `../assets/models/labels.txt` — class labels in output order.

## Notes
- The script uses MobileNetV2 transfer learning (small, mobile-friendly).
- Input size is 224x224 RGB; output is softmax over the 7 categories.
- Severity is NOT predicted by this model (the app lets the user set severity; a future model can add a severity head).
- Keep `MockClassifier` in the app until the real model is validated.
