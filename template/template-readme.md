# Qwen4-35B-A3B Abliterated Chat — llama.cpp + Open WebUI (RunPod Pod template)

**[▶ Deploy on RunPod](https://console.runpod.io/deploy?template=kotbwca0y5)** · template `kotbwca0y5` · public Pod template

Zero-config private vision + chat: deploy the template, wait for the model to download, open the chat and attach images. Nothing to configure, no Hugging Face token needed.

## What you get

- **A private chat in the browser that understands images.** Open WebUI is pre-wired to Qwen4-35B-A3B Abliterated with its vision projector; sign up (the first account becomes admin), attach an image and ask about it.
- **An OpenAI-compatible API** on port 8000 (`/v1/chat/completions`, text and `image_url` parts, base64 data URLs supported).
- **64k context**, one chat slot, main model layers on the GPU, KV cache quantized to `q8_0`, flash attention.
- **Measured on 1x RTX PRO 4000 Blackwell 24 GB (SECURE, 2026-12-29):** first boot (image pull + ~31.8 GB download + load) reached llama-server `/health` 200 about **1 min 57 s** after pod rental; Open WebUI answered HTTP 200 about **2 min 7 s** after rental. Text generation **~82.7 tok/s** (251-token answer, `reasoning_effort: low`). Vision test: a 512×512 image with a red circle on white and the blue text "HELLO 42" was described correctly (solid red circle, white background, "HELLO 42" in bold blue).
- Needs one **24 GB GPU** (RTX 3090, RTX 4090, RTX A5000, L4, RTX PRO 4000 Blackwell) or bigger. Use at least 16 GB of system RAM.

- **Model:** [SC117/Qwen4-35B-A3B-abliterated-UD-GGUF](https://huggingface.co/SC117/Qwen4-35B-A3B-abliterated-UD-GGUF), an abliterated (lower-refusal) build of Qwen4-35B-A3B, a mixture-of-experts model. Apache 2.0.
  - `UD-Q3_K_XL/Qwen4-35B-A3B-abliterated-UD-Q3_K_XL-00001-of-00002.gguf`: 19.36 GB, main model.
  - `UD-Q3_K_XL/Qwen4-35B-A3B-abliterated-UD-Q3_K_XL-00002-of-00002.gguf`: 11.52 GB, required per-layer embedding (PLE) table, read from disk on demand (`--lazy-mode auto`).
  - `mmproj-BF16.gguf`: 0.90 GB, vision projector.
  - Total download: about 31.8 GB. The separate P3 LoRA is not used because these weights are already abliterated.
- **Inference:** [llama.cpp](https://github.com/ggml-org/llama.cpp) `llama-server` b13728 (CUDA; architecture `qwen4exp`), `--jinja` with the chat template embedded in the GGUF.
- **UI:** [Open WebUI](https://github.com/open-webui/open-webui) 0.14.0, named **Qwen4-35B-A3B Abliterated Chat**, pre-wired to the local model.
- **Image:** `ghcr.io/prilojject/runpod-qwen4-abliterated-webui:latest` (built by GitHub Actions from this repo).

## Quick start on RunPod

**Deploy:** https://console.runpod.io/deploy?template=kotbwca0y5

1. Deploy the template on a **24 GB GPU** or bigger.
2. Open **Connect → HTTP 8080**. The chat UI loads within a few minutes; the model appears in the model list after the first-boot download (~31.8 GB) and load. Restarts reuse the files in `/workspace`.
3. The first account you create becomes the **admin**. Sign up right away — later sign-ups need admin approval.

OpenAI-compatible API: **HTTP 8000**, `https://<POD_ID>-8000.proxy.runpod.net/v1`, model name `qwen4-35b-a3b-abliterated`. Set `LLAMA_API_KEY` to protect it.

```bash
curl https://<POD_ID>-8000.proxy.runpod.net/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"qwen4-35b-a3b-abliterated","messages":[{"role":"user","content":"Hello!"}],"reasoning_effort":"low"}'
```

Image input (OpenAI format):

```bash
B64=$(base64 -w0 photo.jpg)
curl https://<POD_ID>-8000.proxy.runpod.net/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d "{\"model\":\"qwen4-35b-a3b-abliterated\",\"reasoning_effort\":\"low\",\"messages\":[{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":\"What is in this image?\"},{\"type\":\"image_url\",\"image_url\":{\"url\":\"data:image/jpeg;base64,$B64\"}}]}]}"
```

Progress and logs: `/workspace/logs/status.txt`, `download.log`, `llama-server.log`, `open-webui.log` (web terminal or SSH).

## Environment variables

| Variable | Default | Meaning |
|---|---|---|
| `MODEL_REPO` | `SC117/Qwen4-35B-A3B-abliterated-UD-GGUF` | Any Hugging Face GGUF repo of this model |
| `MODEL_REVISION` | `main` | Branch / tag / commit |
| `MODEL_INCLUDE` | `UD-Q3_K_XL/*.gguf` | Path or glob of the GGUF files. Other tiers: `UD-IQ3_S/*.gguf` (smaller), `UD-IQ4_XS/*.gguf` (larger, 20.52 GB main shard), `UD-Q4_K_M/*.gguf` (48 GB GPU recommended) |
| `MODEL_FILE` | empty | Exact file path inside the repo (or glob); overrides `MODEL_INCLUDE` when set |
| `MMPROJ_FILE` | `mmproj-BF16.gguf` | Vision projector from the same repo; empty = text-only |
| `IMAGE_MAX_TOKENS` | `4096` | Max visual tokens per image (`--image-max-tokens`) |
| `CTX_SIZE` | `65536` | Context per chat slot |
| `PARALLEL` | `1` | Concurrent requests (slots) |
| `GPU_LAYERS` | `999` | Layers offloaded to the GPU (`-ngl`) |
| `CACHE_TYPE_K` / `CACHE_TYPE_V` | `q8_0` / `q8_0` | KV cache type (`f16` for full precision) |
| `LAZY_MODE` | `auto` | On-demand reading of the large per-layer embedding table |
| `REASONING_EFFORT` | empty | `off`, `low`, `high` or `xhigh`; empty = model default (`high`). Override per request with `reasoning_effort` |
| `SAMPLING_ARGS` | `--temp 0.7 --top-k 20 --top-p 0.9 --min-p 0` | Default sampling |
| `CHAT_TEMPLATE_FILE` | empty | Optional external chat template; empty = template embedded in the GGUF |
| `LLAMA_API_KEY` | empty | Bearer key for port 8000 (Open WebUI is wired automatically) |
| `LLAMA_EXTRA_ARGS` | empty | Extra `llama-server` flags |
| `HF_TOKEN` | empty | Only needed for gated/private repos |
| `WEBUI_AUTH` | Open WebUI default (on) | `False` = single-user mode without login (only for private use!) |

## Notes

- Reasoning model: it thinks before answering; the reasoning is returned separately (`reasoning_content`). Use `low` or `off` for faster replies.
- Uncensored model: you are responsible for how you use it and for complying with laws and the RunPod terms of service.
- Storage: put `/workspace` on the pod volume (template default 50 GB) so the model is downloaded only once.
- Build: `.github/workflows/build.yml` builds the image on GitHub Actions (no GPU needed).

License: MIT (this repo). Model and software keep their own licenses (model: Apache 2.0).

Source and issues: https://github.com/prilojject/runpod-qwen4-abliterated-webui
