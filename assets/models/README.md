# WardWatch model assets

- `labels.txt` — 4-class label order for the classifier (`pothole`, `garbage`, `stagnant_water`, `other`).
- `model.tflite` — **NOT PRESENT YET**. Produced by `ml_training/train_and_export_tflite.py` after the dataset is prepared and training is run.
- `model_card.json` — model contract / status.

The app currently uses `lib/ml/mock_classifier.dart` (labelled fallback). The real
classifier is `lib/ml/tflite_classifier.dart`, which returns an explicit **uncertain**
result when the model is missing or confidence is low.

To produce the real model:
1. Download datasets into `ml_training/raw/` (see `ml_training/README.md`).
2. `python ml_training/prepare_dataset.py --raw ml_training/raw --out ml_training/prepared`
3. `python ml_training/train_and_export_tflite.py --data ml_training/prepared --out assets/models/model.tflite`
