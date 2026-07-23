# Item 19 — Optimizing images with heavy build dependencies

Applies to stacks like TensorFlow/PyTorch, native-compiled Python
packages, or anything pulling in a large toolchain just to build.

1. **Multi-stage, always.** Compile/build in one stage with the full
   toolchain (gcc, headers, build-essential); copy only the compiled
   artifact (wheel, binary, venv) into a slim runtime stage. This repo's
   Flask/Django/Go/Spring examples all follow this pattern.

2. **Use `--mount=type=cache` for package managers** (pip/npm/apt) so
   repeated builds don't re-download the same large wheels/packages
   (see `buildkit/Dockerfile.example`, item 14).

3. **Prefer pre-built wheels over source builds** where available
   (`pip install --only-binary=:all:`) to skip needing a compiler in
   the build stage at all for packages like numpy/pandas.

4. **Split requirements into layers by change frequency.** Put rarely
   changing heavy deps (torch, tensorflow) in their own `COPY`+`RUN`
   layer before copying app-specific requirements, so app code changes
   don't invalidate the expensive layer.

5. **For GPU images**, start `FROM` NVIDIA's CUDA base matching your
   exact driver/toolkit version rather than installing CUDA yourself —
   avoids multi-GB redundant installs and version-mismatch bugs.

6. **Distroless or scratch runtime stages** where the runtime has no
   need for a shell/package manager at all (mainly for compiled
   languages — Go, Rust) — removes an entire attack surface, not just
   size.

7. **`.dockerignore` matters more here, not less** — build contexts
   for ML projects often include multi-GB datasets/checkpoints that
   have no business being sent to the Docker daemon at all.
