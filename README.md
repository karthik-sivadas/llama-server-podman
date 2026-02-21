# 🦙 llama-server-docker

**Minimal, CPU-only [llama.cpp](https://github.com/ggml-org/llama.cpp) inference server in a container.**

Run any GGUF model with an OpenAI-compatible API. No GPU required. No Python. No bloat.

```bash
# Pull and run (bring your own model)
docker run -v ./models:/models -p 8080:8080 \
  ghcr.io/karthik-sivadas/llama-server-docker:latest \
  --model /models/your-model.gguf
```

## Why this exists

The official llama.cpp repo doesn't publish CPU-only container images. The GPU variants (CUDA, Vulkan, ROCm) are available on GHCR, but if you're running on a VPS, Raspberry Pi, or any CPU-only machine, you're left building from source.

This image solves that:
- **~95MB** compressed image (Ubuntu 24.04 minimal + statically-linked binary)
- **Zero GPU dependencies** — runs anywhere
- **Weekly automated builds** from latest llama.cpp `master`
- **Non-root** by default (runs as `llama` user)
- **OpenAI-compatible API** at `/v1/chat/completions`

## Quick Start

### 1. Get a model

Download any GGUF model from [HuggingFace](https://huggingface.co/models?library=gguf). Popular choices:

| Model | Size | RAM needed | Good for |
|-------|------|------------|----------|
| [Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B-GGUF) | 500MB | ~1GB | Edge/IoT, simple tasks |
| [Qwen3-1.7B](https://huggingface.co/Qwen/Qwen3-1.7B-GGUF) | 1.4GB | ~2GB | Chatbots, classification |
| [Qwen3-4B](https://huggingface.co/Qwen/Qwen3-4B-GGUF) | 2.5GB | ~4GB | General purpose, tool use |
| [Gemma-3-4B](https://huggingface.co/google/gemma-3-4b-it-qat-q4_0-gguf) | 2.3GB | ~4GB | Instruction following |
| [Llama-3.1-8B](https://huggingface.co/bartowski/Meta-Llama-3.1-8B-Instruct-GGUF) | 4.9GB | ~7GB | High quality, reasoning |

```bash
mkdir -p models
curl -L -o models/Qwen3-4B-Q4_K_M.gguf \
  "https://huggingface.co/Qwen/Qwen3-4B-GGUF/resolve/main/Qwen3-4B-Q4_K_M.gguf"
```

### 2. Run

**Docker:**
```bash
docker run -d --name llama \
  -v ./models:/models:ro \
  -p 8080:8080 \
  ghcr.io/karthik-sivadas/llama-server-docker:latest \
  --model /models/Qwen3-4B-Q4_K_M.gguf \
  --ctx-size 32768 \
  --flash-attn on \
  --threads 4
```

**Podman:**
```bash
podman run -d --name llama \
  -v ./models:/models:ro \
  -p 8080:8080 \
  ghcr.io/karthik-sivadas/llama-server-docker:latest \
  --model /models/Qwen3-4B-Q4_K_M.gguf \
  --ctx-size 32768 \
  --flash-attn on \
  --threads 4
```

### 3. Use

```bash
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "messages": [
      {"role": "system", "content": "You are a helpful assistant."},
      {"role": "user", "content": "Explain Docker in one sentence."}
    ],
    "temperature": 0.7,
    "max_tokens": 100
  }'
```

## API Reference

This server implements the **OpenAI Chat Completions API**:

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/v1/chat/completions` | POST | Chat completion (OpenAI-compatible) |
| `/v1/completions` | POST | Text completion |
| `/health` | GET | Health check (`{"status":"ok"}`) |
| `/metrics` | GET | Prometheus metrics (if `--metrics` enabled) |
| `/slots` | GET | Active inference slot info |

### Request body (chat)

```json
{
  "messages": [
    {"role": "system", "content": "..."},
    {"role": "user", "content": "..."}
  ],
  "temperature": 0.7,
  "top_p": 0.9,
  "max_tokens": 256,
  "stream": false,
  "grammar": "..."
}
```

## Structured Output (GBNF Grammar)

The killer feature of llama.cpp over other serving solutions: **GBNF grammars enforce output structure at the token level**. The model literally *cannot* produce output that doesn't match your schema.

```bash
curl http://localhost:8080/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "messages": [{"role": "user", "content": "Rate this movie: Inception"}],
    "max_tokens": 100,
    "grammar": "root ::= \"{\" ws \"\\\"rating\\\":\" ws num \",\" ws \"\\\"review\\\":\" ws string ws \"}\"\nnum ::= [1-9] | \"10\"\nstring ::= \"\\\"\" [^\"]+ \"\\\"\"\nws ::= [ \\t\\n]*"
  }'
```

This guarantees output like:
```json
{"rating": 9, "review": "A mind-bending masterpiece that redefines sci-fi cinema."}
```

No regex parsing. No "please respond in JSON". No retries. **Guaranteed.**

See [examples/structured-output.json](examples/structured-output.json) for a complete example, and the [GBNF docs](https://github.com/ggml-org/llama.cpp/blob/master/grammars/README.md) for grammar syntax.

## Performance Tuning

### Key flags

| Flag | Default | Description |
|------|---------|-------------|
| `--ctx-size` | 2048 | Context window. Higher = more RAM. |
| `--threads` | auto | CPU threads for inference. Set to physical cores. |
| `--flash-attn on` | auto | Flash Attention — faster, less memory. |
| `--cache-type-k q8_0` | f16 | KV cache key quantization. Saves ~50% cache RAM. |
| `--cache-type-v q4_0` | f16 | KV cache value quantization. Saves ~75% cache RAM. |
| `--batch-size` | 2048 | Prompt processing batch size. |
| `--ubatch-size` | 512 | Micro-batch size for prompt processing. |
| `--cont-batching` | off | Continuous batching for concurrent requests. |
| `--metrics` | off | Expose Prometheus metrics at `/metrics`. |
| `--n-predict` | -1 | Max tokens to generate (-1 = unlimited). |

### Memory estimates

Rough formula: `RAM ≈ model_size + kv_cache_size`

KV cache size depends on context length and quantization:

| Context | f16 (default) | q8_0 keys + q4_0 values | Savings |
|---------|---------------|-------------------------|---------|
| 4K | ~256MB | ~96MB | 62% |
| 8K | ~512MB | ~192MB | 62% |
| 32K | ~2GB | ~750MB | 62% |
| 128K | ~8GB | ~3GB | 62% |

### Recommended configs

**Tiny (1-2GB RAM):**
```bash
--model model-0.5b.gguf --ctx-size 4096 --threads 2
```

**Small VPS (4GB RAM):**
```bash
--model model-4b-q4.gguf --ctx-size 8192 --threads 4 --flash-attn on \
--cache-type-k q8_0 --cache-type-v q4_0
```

**Beefy server (16GB+ RAM):**
```bash
--model model-8b-q4.gguf --ctx-size 32768 --threads 8 --flash-attn on \
--cache-type-k q8_0 --cache-type-v q4_0 --cont-batching --batch-size 512 --metrics
```

## Deployment Examples

### Docker Compose

See [examples/docker-compose.yml](examples/docker-compose.yml)

### Kubernetes

See [examples/kubernetes.yaml](examples/kubernetes.yaml) — includes init container for automatic model download from HuggingFace.

## Building from Source

```bash
# Default: latest llama.cpp master
docker build -t llama-server .

# Pin to a specific llama.cpp release
docker build --build-arg LLAMA_CPP_VERSION=b4726 -t llama-server .

# Using Podman
podman build -t llama-server .
```

## How it works

```
┌─────────────────────────────────────────────────┐
│                   Container                      │
│                                                  │
│  ┌─────────────┐    ┌────────────────────────┐  │
│  │ llama-server │    │ /models/model.gguf     │  │
│  │ (static bin) │◄───│ (mounted volume)       │  │
│  │  :8080       │    └────────────────────────┘  │
│  └──────┬──────┘                                 │
│         │ OpenAI-compatible API                   │
└─────────┼───────────────────────────────────────┘
          │
    ┌─────▼─────┐
    │  Clients   │  curl, Python, JS, any OpenAI SDK
    └───────────┘
```

1. **Build stage:** Clones llama.cpp, compiles `llama-server` with static linking (no .so deps)
2. **Runtime stage:** Minimal Ubuntu 24.04 + the binary + `libgomp` (OpenMP for threading)
3. **Your model:** Mounted as a volume — the image contains no model data
4. **API:** Full OpenAI compatibility — drop-in replacement for `api.openai.com`

## Security

- Runs as non-root user (`llama`)
- No model data baked into the image
- No network tools installed (no curl, wget, etc.)
- Static binary — minimal attack surface
- Weekly Trivy security scans via GitHub Actions
- Base image: `ubuntu:24.04` (LTS, regularly patched)

## Compared to Ollama

| | This image | Ollama |
|---|---|---|
| **Image size** | ~95MB | ~500MB+ |
| **Runtime overhead** | ~5MB (C++ binary) | ~200MB (Go runtime) |
| **KV cache quantization** | ✅ Full control | ❌ Not exposed |
| **GBNF grammars** | ✅ Per-request | ❌ Limited JSON mode |
| **Model management** | BYO (mount volume) | Built-in pull/push |
| **Multi-model** | One model per instance | Auto load/unload |
| **Ease of use** | Moderate | Very easy |
| **GPU support** | ❌ CPU only | ✅ CUDA, ROCm, Metal |

**Use this if:** You want maximum control, minimal overhead, and structured output on CPU.
**Use Ollama if:** You want simplicity and don't need GBNF grammars or KV cache tuning.

## License

MIT — see [LICENSE](LICENSE).

The underlying [llama.cpp](https://github.com/ggml-org/llama.cpp) is also MIT licensed.

Model weights have their own licenses — check the model card on HuggingFace before deploying.

---

Built by [Karthik Sivadas](https://karthik.page) • Running in production on a single VPS serving [karthik.page](https://karthik.page)'s AI terminal
