# Item 16 — TensorFlow Serving: REFERENCE ONLY

Pulling `tensorflow/serving` (multi-GB) isn't feasible in this sandbox.
Dockerfile below bakes a SavedModel into the image so the container is
self-contained (no runtime volume mount needed) and pins the model
version via MODEL_NAME/base_path convention.
