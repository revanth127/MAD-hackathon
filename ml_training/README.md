# WardWatch ML training (pothole / garbage / stagnant_water / other)

This folder owns the training pipeline for the on-device civic-issue classifier.
The app uses the labelled `MockClassifier` (`lib/ml/mock_classifier.dart`) until a
real `.tflite` model is exported to `assets/models/model.tflite`.

## Target classes (4)

| model class      | app category id    | notes |
|------------------|--------------------|-------|
| `pothole`        | `pothole`          | road pothole / road damage visible as pothole |
| `garbage`        | `garbage_mosquito` | garbage dump / litter |
| `stagnant_water` | `stagnant_water`   | standing/stagnant water |
| `other`          | *(no direct map)*  | plain road, clean area, wet surface, unrelated; used to suppress false positives |

The TFLite classifier returns the closest app category for the 3 civic classes and
returns an **uncertain** result (see `lib/ml/tflite_classifier.dart`) when confidence
is low or the prediction is `other`.

## Datasets (required, not bundled)

Download these two Mendeley datasets into `ml_training/raw/` (gitignored). Do **not**
commit the raw data.

### 1) Urban Civic Issues Image Dataset: Potholes and Garbage (QR4Change)
- URL: https://data.mendeley.com/datasets/zndzygc3p3/2
- DOI: 10.17632/zndzygc3p3.2
- Version: 2 (published 2025-09-23)
- Licence: **CC BY 4.0** (http://creativecommons.org/licenses/by/4.0)
- Authors: Yash Maske, Shubhankar Jakate, Chandrakant Thakare, Sakshi Lokhande (Vishwakarma Institute of Information Technology)
- Contents (per dataset description): 1,004 pothole + 1,962 plain road; 712 garbage dump + 1,259 non-garbage (total 4,937 images)
- Use in this project: pothole / garbage positive classes; plain-road and non-garbage images contribute to `other`.

### 2) Dataset of Stagnant Water and Wet Surface with Annotations
- URL: https://data.mendeley.com/datasets/y6zyrnxbfm/4
- DOI: 10.17632/y6zyrnxbfm.4
- Version: 4 (published 2021-12-08)
- Licence: **CC BY 4.0** (http://creativecommons.org/licenses/by/4.0)
- Authors: Kailas Patil, Sonali Bhutad
- Contents (per dataset description): 1,976 images with YOLO annotations, classes `water` and `wet surface` (256x256 RGB)
- Use in this project: `water` -> `stagnant_water`; `wet surface` -> `other` (negative / non-stagnant context).

## Exact download instructions (manual)

Automated download was **blocked in this environment** by a Cloudflare challenge on
`data.mendeley.com` (programmatic `curl/wget` received a 403 challenge page; the
public-api file listing endpoint returned an error payload). Download manually:

1. Create the raw folder (already gitignored):
   ```bash
   mkdir -p ml_training/raw
   ```
2. Download dataset 1 (potholes/garbage):
   - Open https://data.mendeley.com/datasets/zndzygc3p3/2 in a browser
   - Click **Download All** and save the zip as:
     `ml_training/raw/zndzygc3p3-2.zip`
   - Unzip into:
     `ml_training/raw/zndzygc3p3/`
     ```bash
     mkdir -p ml_training/raw/zndzygc3p3
     unzip ml_training/raw/zndzygc3p3-2.zip -d ml_training/raw/zndzygc3p3
     ```
3. Download dataset 2 (stagnant water):
   - Open https://data.mendeley.com/datasets/y6zyrnxbfm/4 in a browser
   - Click **Download All** and save the zip as:
     `ml_training/raw/y6zyrnxbfm-4.zip`
   - Unzip into:
     `ml_training/raw/y6zyrnxbfm/`
     ```bash
     mkdir -p ml_training/raw/y6zyrnxbfm
     unzip ml_training/raw/y6zyrnxbfm-4.zip -d ml_training/raw/y6zyrnxbfm
     ```

After extraction, run the prepare step (it auto-discovers the layouts produced by
these two datasets).

## Prepare (dedupe + split)

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r ml_training/requirements.txt

python ml_training/prepare_dataset.py \
  --raw ml_training/raw \
  --out ml_training/prepared \
  --seed 42
```

What it does:
- scans both extracted datasets and maps source folders/labels to the 4 classes;
- removes duplicates using perceptual hash (dHash) with exact-file hash fallback;
- splits into `train/` (70%), `val/` (15%), `test/` (15%) with a fixed seed;
- writes `ml_training/prepared/manifest.json` with counts and per-class split stats.

Output layout:
```
ml_training/prepared/
  train/{pothole,garbage,stagnant_water,other}/...
  val/{pothole,garbage,stagnant_water,other}/...
  test/{pothole,garbage,stagnant_water,other}/...
  manifest.json
```

## Train + evaluate + export TFLite

```bash
python ml_training/train_and_export_tflite.py \
  --data ml_training/prepared \
  --out assets/models/model.tflite \
  --epochs 12 \
  --batch 32 \
  --seed 42
```

What it does:
- trains **MobileNetV3Small** (ImageNet weights) with transfer learning:
  - frozen base + classification head (warmup)
  - fine-tune top layers with a lower learning rate
- saves checkpoints to `ml_training/runs/checkpoints/`
- saves training history to `ml_training/runs/history.json`
- evaluates on the real `test/` split and writes per-class metrics to
  `ml_training/runs/test_report.json` and `ml_training/runs/test_report.md`
- exports `assets/models/model.tflite` and `assets/models/labels.txt`

## Model contract (app)

- Input: 224x224 RGB, float32 normalized to `[0, 1]` (matching MobileNetV3 preprocessing
  inside the graph as `Rescaling(1/127.5, offset=-1)`).
- Output: softmax over 4 classes in `assets/models/labels.txt` order.
- The Dart classifier (`lib/ml/tflite_classifier.dart`) maps model classes to app
  categories and returns an **uncertain** result when:
  - top confidence < 0.55, OR
  - (top1 - top2) margin < 0.10, OR
  - predicted class is `other`.

## Honest status (this environment)

- Datasets: **NOT downloaded** here (Cloudflare blocked programmatic download). Raw
  folders are empty; see exact manual steps above.
- Training: **NOT run** here because (a) datasets are not present and (b) TensorFlow is
  not installed in this environment (`ModuleNotFoundError: No module named 'tensorflow'`;
  no GPU detected). The scripts are provided and ready to run.
- Real test results: **none yet** (blocked on data + TF install). Once trained, the
  script writes `ml_training/runs/test_report.md` with real per-class precision/recall/F1.
- App classifier: `lib/ml/tflite_classifier.dart` is implemented and implements the
  existing `Classifier` interface; it returns an uncertain result via the
  `TfliteClassification` subclass. `MockClassifier` remains as the labelled fallback.
- A placeholder `assets/models/labels.txt` is included for the 4-class contract. The
  actual `model.tflite` is produced by the training/export step.
