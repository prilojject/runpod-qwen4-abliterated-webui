#!/usr/bin/env bash
# Starts llama-server (OpenAI API with vision, port 8000) and Open WebUI (port 8080).
# Everything persistent lives under /workspace (models, chats, logs).
set -uo pipefail

MODEL_REPO="${MODEL_REPO:-SC117/Qwen4-35B-A3B-abliterated-UD-GGUF}"
MODEL_REVISION="${MODEL_REVISION:-main}"
# MODEL_FILE (exact path inside the repo, or a glob) overrides MODEL_INCLUDE when set.
MODEL_INCLUDE="${MODEL_INCLUDE:-UD-Q3_K_XL/*.gguf}"
[ -n "${MODEL_FILE:-}" ] && MODEL_INCLUDE="$MODEL_FILE"
# Vision projector (image input). Set MMPROJ_FILE="" for text-only.
MMPROJ_FILE="${MMPROJ_FILE-mmproj-BF16.gguf}"
IMAGE_MAX_TOKENS="${IMAGE_MAX_TOKENS:-4096}"
MODEL_ALIAS="${MODEL_ALIAS:-qwen4-35b-a3b-abliterated}"
CTX_SIZE="${CTX_SIZE:-65536}"
PARALLEL="${PARALLEL:-1}"
GPU_LAYERS="${GPU_LAYERS:-999}"
CACHE_TYPE_K="${CACHE_TYPE_K:-q8_0}"
CACHE_TYPE_V="${CACHE_TYPE_V:-q8_0}"
LLAMA_PORT="${LLAMA_PORT:-8000}"
WEBUI_PORT="${WEBUI_PORT:-8080}"
LLAMA_API_KEY="${LLAMA_API_KEY:-}"
# Same sampling as the previous Qwen4 template
SAMPLING_ARGS="${SAMPLING_ARGS:---temp 0.7 --top-k 20 --top-p 0.9 --min-p 0}"
# Reasoning effort: off | low | high | xhigh. Empty = model default (high).
REASONING_EFFORT="${REASONING_EFFORT:-}"
# The large per-layer embedding table (second shard) is read from disk on demand.
LAZY_MODE="${LAZY_MODE:-auto}"
# Optional external chat template file; empty = template embedded in the GGUF.
CHAT_TEMPLATE_FILE="${CHAT_TEMPLATE_FILE:-}"
LLAMA_EXTRA_ARGS="${LLAMA_EXTRA_ARGS:-}"
WS="${WORKSPACE_DIR:-/workspace}"
MODEL_DIR="${MODEL_DIR:-$WS/models/${MODEL_REPO//\//__}/$MODEL_REVISION}"
LOG_DIR="$WS/logs"
mkdir -p "$MODEL_DIR" "$LOG_DIR" "$WS/open-webui" "$WS/.cache"
STATUS="$LOG_DIR/status.txt"
status() { echo "$(date -u '+%F %T UTC') $*" | tee -a "$STATUS"; }

# --- optional SSH (RunPod injects PUBLIC_KEY) ---
if [ -n "${PUBLIC_KEY:-}" ]; then
  mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo "$PUBLIC_KEY" >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys
  ssh-keygen -A >/dev/null 2>&1; /usr/sbin/sshd || true
fi

nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader 2>/dev/null | tee -a "$STATUS"

# --- Open WebUI starts right away (model shows up when llama-server is ready) ---
export HF_HOME="$WS/.cache/huggingface"
export DATA_DIR="$WS/open-webui"
if [ ! -f "$DATA_DIR/.secret_key" ]; then head -c 32 /dev/urandom | base64 > "$DATA_DIR/.secret_key"; fi
export WEBUI_SECRET_KEY="${WEBUI_SECRET_KEY:-$(cat "$DATA_DIR/.secret_key")}"
export OPENAI_API_BASE_URL="http://127.0.0.1:$LLAMA_PORT/v1"
export OPENAI_API_KEY="${LLAMA_API_KEY:-none}"
export ENABLE_OLLAMA_API="${ENABLE_OLLAMA_API:-False}"
export DEFAULT_MODELS="${DEFAULT_MODELS:-$MODEL_ALIAS}"
export WEBUI_NAME="${WEBUI_NAME:-Qwen4-35B-A3B Abliterated Chat}"
export ANONYMIZED_TELEMETRY=False DO_NOT_TRACK=True SCARF_NO_ANALYTICS=True
( cd "$DATA_DIR" && exec open-webui serve --host 0.0.0.0 --port "$WEBUI_PORT" ) >> "$LOG_DIR/open-webui.log" 2>&1 &
status "open-webui starting on :$WEBUI_PORT"

# --- download model + projector (resumable, skipped when already present) ---
export HF_XET_HIGH_PERFORMANCE=1
find_files() {
  find "$MODEL_DIR" -path "$MODEL_DIR/.cache" -prune -o -type f \( -path "$MODEL_DIR/$1" -o -name "$1" \) -print 2>/dev/null | sort
}
have() {
  local first base n i
  first=$(find_files "$1" | grep -v '/mmproj' | head -1)
  [ -n "$first" ] || return 1
  if [[ "$first" =~ ^(.*)-[0-9]+-of-([0-9]+)\.gguf$ ]]; then
    base="${BASH_REMATCH[1]}"; n=$((10#${BASH_REMATCH[2]}))
    for ((i=1;i<=n;i++)); do
      [ -f "$(printf '%s-%05d-of-%05d.gguf' "$base" "$i" "$n")" ] || return 1
    done
  fi
  if [ -n "$MMPROJ_FILE" ]; then
    [ -n "$(find_files "$MMPROJ_FILE")" ] || return 1
  fi
  return 0
}
dl() {
  local t0=$(date +%s) args=()
  for pat in "$@"; do args+=(--include "$pat"); done
  status "downloading $MODEL_REPO@$MODEL_REVISION ($*) -> $MODEL_DIR"
  ( while sleep 60; do status "download progress: $(du -sh "$MODEL_DIR" 2>/dev/null | cut -f1) on disk"; done ) & local mon=$!
  for i in 1 2 3 4 5; do
    if hf download "$MODEL_REPO" --revision "$MODEL_REVISION" --local-dir "$MODEL_DIR" "${args[@]}" >> "$LOG_DIR/download.log" 2>&1 \
       && have "$MODEL_INCLUDE"; then break; fi
    status "download attempt $i failed (tail: $(tail -c 300 "$LOG_DIR/download.log" | tr '\n' ' ')), retrying in 15s"; sleep 15
  done
  kill $mon 2>/dev/null
  status "download step done in $(( $(date +%s) - t0 ))s, $(du -sh "$MODEL_DIR" | cut -f1) on disk"
}
inc=("$MODEL_INCLUDE")
[ -n "$MMPROJ_FILE" ] && inc+=("$MMPROJ_FILE")
dl "${inc[@]}"

MAIN=$(find_files "$MODEL_INCLUDE" | grep -v '/mmproj' | head -1)
if [[ "$MAIN" =~ ^(.*)-[0-9]+-of-([0-9]+)\.gguf$ ]]; then MAIN="${BASH_REMATCH[1]}-00001-of-${BASH_REMATCH[2]}.gguf"; fi
if [ -z "$MAIN" ] || ! have "$MODEL_INCLUDE"; then status "ERROR: missing or incomplete model/projector download ($MODEL_INCLUDE, $MMPROJ_FILE) in $MODEL_DIR"; sleep infinity; fi
status "model file: $MAIN ($(du -sh "$MODEL_DIR" | cut -f1) on disk)"

MMPROJ_PATH=""
if [ -n "$MMPROJ_FILE" ]; then
  MMPROJ_PATH=$(find "$MODEL_DIR" \( -path "*$MMPROJ_FILE" -o -name "$MMPROJ_FILE" \) | sort | head -1)
  if [ -n "$MMPROJ_PATH" ]; then status "vision projector: $MMPROJ_PATH"; else status "WARNING: MMPROJ_FILE $MMPROJ_FILE not found, starting text-only"; fi
fi

ARGS=(-m "$MAIN" --host 0.0.0.0 --port "$LLAMA_PORT" --alias "$MODEL_ALIAS"
      -c $(( CTX_SIZE * PARALLEL )) -np "$PARALLEL" -ngl "$GPU_LAYERS" -fa on --jinja --metrics
      -ctk "$CACHE_TYPE_K" -ctv "$CACHE_TYPE_V" --lazy-mode "$LAZY_MODE")
[ -n "$MMPROJ_PATH" ] && ARGS+=(--mmproj "$MMPROJ_PATH") && [ -n "$IMAGE_MAX_TOKENS" ] && ARGS+=(--image-max-tokens "$IMAGE_MAX_TOKENS")
[ -n "$CHAT_TEMPLATE_FILE" ] && [ -f "$CHAT_TEMPLATE_FILE" ] && ARGS+=(--chat-template-file "$CHAT_TEMPLATE_FILE")
[ -n "$REASONING_EFFORT" ] && ARGS+=(--reasoning-effort "$REASONING_EFFORT")
[ -n "$LLAMA_API_KEY" ] && ARGS+=(--api-key "$LLAMA_API_KEY")
# shellcheck disable=SC2206
ARGS+=($SAMPLING_ARGS $LLAMA_EXTRA_ARGS)

status "starting llama-server on :$LLAMA_PORT ctx/slot=$CTX_SIZE slots=$PARALLEL ngl=$GPU_LAYERS kv=$CACHE_TYPE_K/$CACHE_TYPE_V mmproj=${MMPROJ_PATH:-none}"
while true; do
  /app/llama-server "${ARGS[@]}" >> "$LOG_DIR/llama-server.log" 2>&1
  status "llama-server exited with code $?, restarting in 10s (see $LOG_DIR/llama-server.log)"
  sleep 10
done
