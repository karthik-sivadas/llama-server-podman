# =============================================================================
# llama-server-podman — Minimal CPU-only llama.cpp server container
# https://github.com/karthik-sivadas/llama-server-podman
# =============================================================================
#
# Builds the llama-server binary from source with static linking.
# No GPU dependencies. No daemon. Rootless by default.
#
# Build:  podman build -t llama-server .
# Run:    podman run -v ./models:/models:Z -p 8080:8080 llama-server \
#           --model /models/your-model.gguf
#
# =============================================================================

FROM docker.io/library/ubuntu:24.04 AS builder

LABEL stage="builder"

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential cmake git ca-certificates \
    && rm -rf /var/lib/apt/lists/*

ARG LLAMA_CPP_VERSION=master

RUN git clone --depth=1 --branch ${LLAMA_CPP_VERSION} \
    https://github.com/ggml-org/llama.cpp /build/llama.cpp

WORKDIR /build/llama.cpp

RUN cmake -B build \
    -DCMAKE_BUILD_TYPE=Release \
    -DGGML_NATIVE=OFF \
    -DGGML_CPU_AARCH64=OFF \
    -DLLAMA_CURL=OFF \
    -DBUILD_SHARED_LIBS=OFF \
    -DCMAKE_EXE_LINKER_FLAGS="-static-libgcc -static-libstdc++" \
    && cmake --build build --target llama-server -j$(nproc)

# --- Runtime stage: minimal image ---
FROM docker.io/library/ubuntu:24.04

LABEL org.opencontainers.image.title="llama-server-podman"
LABEL org.opencontainers.image.description="Minimal CPU-only llama.cpp inference server — daemonless, rootless"
LABEL org.opencontainers.image.source="https://github.com/karthik-sivadas/llama-server-podman"
LABEL org.opencontainers.image.licenses="MIT"

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates libgomp1 \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -r -s /usr/sbin/nologin -d /nonexistent llama

COPY --from=builder /build/llama.cpp/build/bin/llama-server /usr/local/bin/llama-server

RUN mkdir -p /models && chown llama:llama /models

USER llama

EXPOSE 8080

# Healthcheck requires curl — kept out for minimal image size.
# Use your orchestrator's HTTP health probe against GET /health instead.

ENTRYPOINT ["llama-server"]
CMD ["--model", "/models/model.gguf", "--host", "0.0.0.0", "--port", "8080"]
