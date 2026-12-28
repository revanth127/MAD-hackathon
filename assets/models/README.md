# Models

- `civicpin_model.tflite` + `labels.txt` — CivicPin classifier by Tanay Tole / CivicPin (https://github.com/Tanay-Tole/CivicPin).
- Preprocessing: 128x128 RGB, float32 [0,1] (pixel/255), shrinkSmoothly resize (per CivicPin docs/app code).
- Labels (file order): Garbage, Water_Leak_Sewer, Potholes, Others.
- Mapping: Potholes->pothole, Garbage->garbage_mosquito, Water_Leak_Sewer->drainage_sewage; Others or confidence < 0.6 => uncertain.
- Dataset credits (CC BY 4.0): QR4Change (Mendeley Data, doi:10.17632/zndzygc3p3.2) and Urban Flood Image Dataset (HydroShare).
- `MockClassifier` remains the labelled fallback (and used on web).
