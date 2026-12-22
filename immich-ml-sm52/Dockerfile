# Official Immich CUDA image with onnxruntime-gpu rebuilt for the GTX 980 Ti (sm_52), which stock
# wheels have no kernels for. From https://github.com/wolffshots/immich/tree/feat/ml-sm52-maxwell (AGPL-3.0).

# Same Python as the official cuda image (builder-cuda in its Dockerfile).
FROM python:3.13-slim-bookworm@sha256:f0fa218d5b06f9b9235024fa061cde2cb141f726de52134471053d2d9b5324a3 AS python

# nvcc 12.2 can't compile ORT 1.27's abseil, and CUDA 13 can't target sm_52.
FROM nvidia/cuda:12.8.1-devel-ubuntu22.04@sha256:a99a1860ba8e2916e5c3e73b72ec4c4301653a84586e05bfc9a2aa2d58027e97 AS ort-build
ARG ORT_VERSION
ENV DEBIAN_FRONTEND=noninteractive

# cuDNN matches the official image's runtime pin.
RUN apt-get update && \
    apt-get install -y --no-install-recommends git \
      libcudnn9-cuda-12=9.10.2.21-1 libcudnn9-headers-cuda-12=9.10.2.21-1 libcudnn9-dev-cuda-12=9.10.2.21-1 && \
    rm -rf /var/lib/apt/lists/*

COPY --from=python /usr/local/bin/ /usr/local/bin/
COPY --from=python /usr/local/lib/ /usr/local/lib/
COPY --from=python /usr/local/include/ /usr/local/include/
RUN ldconfig && python3 -m pip install --no-cache-dir "cmake>=3.28" ninja numpy packaging setuptools wheel

RUN git clone --depth 1 --branch "v${ORT_VERSION}" https://github.com/microsoft/onnxruntime /code/onnxruntime
WORKDIR /code/onnxruntime

# ORT builds its MoE kernels only for sm_75+, so RTLD_NOW fails on them; Immich's models never call them.
RUN sed -i 's/dlopen(library_filename.c_str(), RTLD_NOW |/dlopen(library_filename.c_str(), RTLD_LAZY |/' onnxruntime/core/platform/posix/env.cc && \
    grep -q 'RTLD_LAZY | (global_symbols' onnxruntime/core/platform/posix/env.cc

# 3 jobs peak near 10 GB of RAM.
RUN python3 tools/ci_build/build.py \
      --allow_running_as_root \
      --build_dir build \
      --config Release \
      --update --build --build_wheel --skip_tests \
      --parallel 3 --nvcc_threads 1 \
      --cmake_generator Ninja \
      --use_cuda --cuda_version 12.8 --cuda_home /usr/local/cuda --cudnn_home /usr \
      --compile_no_warning_as_error \
      --cmake_extra_defines CMAKE_CUDA_ARCHITECTURES=52 onnxruntime_BUILD_UNIT_TESTS=OFF onnxruntime_USE_FPA_INTB_GEMM=OFF && \
    mkdir /dist && cp build/Release/dist/onnxruntime_gpu-*.whl /dist/

FROM ghcr.io/immich-app/immich-machine-learning:v4.0.1-cuda@sha256:2706febbca9f005b4eddb8c0e4dac827f627e510a6c68d8212acb24775cfd92f
# TensorRT-RTX doesn't support Maxwell, and Immich drops the CUDA provider when it finds the plugin.
RUN --mount=type=bind,from=ort-build,source=/dist,target=/dist \
    --mount=type=bind,from=ghcr.io/astral-sh/uv:0.8.15@sha256:a5727064a0de127bdb7c9d3c1383f3a9ac307d9f2d8a391edc7896c54289ced0,source=/uv,target=/bin/uv \
    uv pip install --no-cache --python /opt/venv/bin/python --no-deps --reinstall /dist/onnxruntime_gpu-*.whl && \
    uv pip uninstall --python /opt/venv/bin/python onnxruntime-ep-nv-tensorrt-rtx-cu12
