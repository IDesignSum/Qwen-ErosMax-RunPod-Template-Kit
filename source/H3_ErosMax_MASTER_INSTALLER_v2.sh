#!/bin/sh
# H3 / Eros Max master installer for RunPod Jupyter Terminal.
# POSIX sh only. Fixed ComfyUI root: /workspace/ComfyUI
# Uses the ComfyUI venv: /opt/venv/bin/python
# Includes the checksum-pinned AdaLN SiLU timestep grid.

set +e
ROOT="/workspace/ComfyUI"
CUSTOM="$ROOT/custom_nodes"
PY="/opt/venv/bin/python"
FIX_COMMIT="016b4b3f9ff1580bc31272dc82f986a7e47af8db"
GRID_URL="https://raw.githubusercontent.com/Larryvrh/ComfyUI-MiniMax-H3-Turbo/a7624b4c00626a8ae7e78860769389d706565190/h3_silu_temb_grid.safetensors"
GRID_SHA="30eb3c2cc7fb6b470d9717ff840d359313ac27cd64b705e32da1baa10f72d6a8"
LOG="$ROOT/H3_MASTER_INSTALL_REPORT.log"
FAILLOG="$ROOT/H3_MASTER_INSTALL_FAILURES.log"
SUCCESS_COUNT=0
SKIP_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0
MODE="install"

for arg in "$@"; do
  case "$arg" in
    --verify-only) MODE="verify" ;;
    --help|-h)
      echo "Usage: sh H3_ErosMax_MASTER_INSTALLER_v2.sh [--verify-only]"
      echo "Default: install/update packs, models, LoRAs and AdaLN grid, then verify."
      echo "--verify-only: check existing files/repos without downloading or installing."
      exit 0
      ;;
    *) echo "Unknown option: $arg"; exit 2 ;;
  esac
done

if [ ! -d "$ROOT" ]; then
  echo "ERROR: $ROOT does not exist. Nothing changed."
  exit 2
fi

: > "$LOG"
: > "$FAILLOG"
say() { printf '%s\n' "$*" | tee -a "$LOG"; }
ok() { SUCCESS_COUNT=$((SUCCESS_COUNT + 1)); say "[OK] $*"; }
skip() { SKIP_COUNT=$((SKIP_COUNT + 1)); say "[SKIP] $*"; }
warn() { WARN_COUNT=$((WARN_COUNT + 1)); say "[WARN] $*"; }
fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  say "[FAIL] $*"
  printf '[FAIL] %s\n' "$*" >> "$FAILLOG"
}

say "============================================================"
say "H3 / EROS MAX MASTER INSTALLER v2"
say "Mode: $MODE"
say "ComfyUI: $ROOT"
say "Python: $PY"
say "Power LoRA fix commit: $FIX_COMMIT"
say "AdaLN grid SHA256: $GRID_SHA"
say "Started: $(date 2>/dev/null)"
say "============================================================"

# Parse and validate the full safetensors header + payload bounds using Python stdlib.
# This catches truncated downloads without loading model tensors into RAM.
check_safetensors_header() {
  f="$1"
  "$PY" - "$f" <<'PYHDR'
import json, os, struct, sys
p = sys.argv[1]
with open(p, "rb") as f:
    raw = f.read(8)
    if len(raw) != 8:
        raise SystemExit("file shorter than safetensors header prefix")
    n = struct.unpack("<Q", raw)[0]
    size = os.path.getsize(p)
    if n < 2 or n > 100_000_000 or 8 + n > size:
        raise SystemExit(f"invalid header length {n} for file size {size}")
    header = json.loads(f.read(n).decode("utf-8"))
keys = [k for k in header if k != "__metadata__"]
if not keys:
    raise SystemExit("no tensor keys in safetensors header")
max_end = 0
for key in keys:
    item = header[key]
    offsets = item.get("data_offsets")
    if not isinstance(offsets, list) or len(offsets) != 2:
        raise SystemExit(f"missing data_offsets for {key}")
    start, end = offsets
    if not isinstance(start, int) or not isinstance(end, int) or start < 0 or end < start:
        raise SystemExit(f"invalid data_offsets for {key}")
    max_end = max(max_end, end)
if 8 + n + max_end > size:
    raise SystemExit(f"truncated tensor payload: needs {8+n+max_end} bytes, file has {size}")
print(f"safetensors OK: {len(keys)} tensors, payload {max_end} bytes")
PYHDR
}

if [ "$MODE" = "install" ]; then
  # -------- 0. STORAGE PREFLIGHT --------
  say ""
  say "========== 0/7 STORAGE PREFLIGHT =========="
  df -h "$ROOT" | tee -a "$LOG"
  FREE_KB=$(df -Pk "$ROOT" 2>/dev/null | awk 'END {print $4}')
  if [ -z "$FREE_KB" ]; then
    fail "Could not read free storage for $ROOT; stopping before install."
    exit 2
  fi
  FREE_BYTES=$((FREE_KB * 1024))
  NEED_BYTES=0

  reserve_file() {
    f="$1"; estimate="$2"; minbytes="$3"; have=0
    if [ -f "$f" ]; then have=$(stat -c%s "$f" 2>/dev/null || echo 0); fi
    if [ "$have" -lt "$minbytes" ]; then NEED_BYTES=$((NEED_BYTES + estimate)); fi
  }

  reserve_file "$ROOT/models/diffusion_models/10Eros_Max_v1_ref2va_INT8.safetensors" 20500000000 19000000000
  reserve_file "$ROOT/models/vae/minimax_h3_mt_video_vae_int8_convrot.safetensors" 3000000000 2500000000
  reserve_file "$ROOT/models/vae/minimax_h3_audio_vae_fp32.safetensors" 650000000 500000000
  reserve_file "$ROOT/models/text_encoders/qwen3vl_32b_minimax_h3_native_w4g128_w6protected_15.35gb.safetensors" 16500000000 14000000000
  reserve_file "$ROOT/models/vae_approx/taeh3_2d_kijai.safetensors" 15000000 8000000
  reserve_file "$ROOT/models/latent_upscale_models/minimax_h3_latent_upscaler_2d_conv_v1_fp16.safetensors" 400000000 300000000
  reserve_file "$ROOT/models/h3_adaln/h3_silu_temb_grid.safetensors" 7000000 4000000

  LORA_MISSING=0
  for f in \
    MMH3-RealismSlider-V1.safetensors \
    h3_Vibrant_slider_rank4.safetensors \
    motion_booster_v2_mlp_e995_r8.safetensors \
    plora_mlp_e995_r4.safetensors \
    silver_anel_warmup_mlp_e995_r8.safetensors \
    slop_bounce_e995_r8.safetensors \
    cum_merge_e995_r8.safetensors \
    final_cut_e995_r6.safetensors \
    animeNSFW_e995_r8.safetensors \
    ass_jiggle_e995_r13.safetensors \
    NSFWunlocked3_e995_r12.safetensors \
    lactation-minimax_h3-v1.e02850_rank6.safetensors \
    slop_twerk_e995_r8.safetensors \
    synth_pussy_e995_r8.safetensors \
    titfuck101_e995_r8.safetensors
  do
    fpath="$ROOT/models/loras/$f"; have=0
    if [ -f "$fpath" ]; then have=$(stat -c%s "$fpath" 2>/dev/null || echo 0); fi
    if [ "$have" -lt 1000000 ]; then LORA_MISSING=$((LORA_MISSING + 1)); fi
  done
  # Approximate allowance for 15 LoRAs and temporary/partial files, plus 4 GiB reserve.
  NEED_BYTES=$((NEED_BYTES + LORA_MISSING * 500000000 + 4294967296))
  FREE_GB=$(awk -v b="$FREE_BYTES" 'BEGIN {printf "%.1f", b/1024/1024/1024}')
  NEED_GB=$(awk -v b="$NEED_BYTES" 'BEGIN {printf "%.1f", b/1024/1024/1024}')
  say "Estimated remaining download space incl. 4 GiB safety reserve: ${NEED_GB} GiB"
  say "Available: ${FREE_GB} GiB"
  if [ "$FREE_BYTES" -lt "$NEED_BYTES" ]; then
    fail "Insufficient disk space. No installation/download started. Need approx ${NEED_GB} GiB, have ${FREE_GB} GiB."
    say "Free space or increase the /workspace volume, then rerun this same script."
    exit 2
  fi
  ok "Storage preflight passed"

  # -------- 1. OS TOOLS / PYTHON --------
  say ""
  say "========== 1/7 SYSTEM PACKAGES + PYTHON =========="
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update >> "$LOG" 2>&1
    if [ $? -eq 0 ]; then ok "apt-get update"; else fail "apt-get update failed (see $LOG)"; fi

    apt-get install -y git curl wget ca-certificates build-essential pkg-config ffmpeg python3.12-dev >> "$LOG" 2>&1
    if [ $? -eq 0 ]; then
      ok "System tools and python3.12-dev installed"
    else
      warn "python3.12-dev bundle unavailable; retrying with python3-dev fallback"
      apt-get install -y git curl wget ca-certificates build-essential pkg-config ffmpeg python3-dev >> "$LOG" 2>&1
      if [ $? -eq 0 ]; then ok "System tools and python3-dev fallback installed"; else fail "System packages could not be installed (see $LOG)"; fi
    fi
  else
    fail "apt-get unavailable; skipped OS package setup"
  fi

  if [ -x "$PY" ]; then
    "$PY" --version 2>&1 | tee -a "$LOG"
    "$PY" -m pip --version 2>&1 | tee -a "$LOG"
    ok "Found ComfyUI Python environment at $PY"
  else
    fail "ComfyUI Python interpreter missing at $PY"
  fi

  # -------- Git helpers --------
  git_default() {
    name="$1"; url="$2"; dir="$CUSTOM/$name"
    say ""
    say "Git repository: $name"
    if [ -d "$dir/.git" ]; then
      git -C "$dir" fetch --all --prune >> "$LOG" 2>&1
      if [ $? -ne 0 ]; then fail "$name fetch failed"; return; fi
      git -C "$dir" pull --ff-only >> "$LOG" 2>&1
      if [ $? -eq 0 ]; then ok "$name updated"; else fail "$name fast-forward update failed; local changes/divergence may exist"; fi
    elif [ -e "$dir" ]; then
      fail "$name target exists but is not a Git repo; left untouched ($dir)"
    else
      git clone "$url" "$dir" >> "$LOG" 2>&1
      if [ $? -eq 0 ]; then ok "$name cloned"; else fail "$name clone failed"; fi
    fi
  }

  git_powerlora_fix() {
    name="ComfyUI-H3-PowerLoraStack"
    dir="$CUSTOM/$name"
    url="https://github.com/cicalooo/ComfyUI-H3-PowerLoraStack.git"
    say ""
    say "Git repository: $name (exact supplied fix commit)"
    if [ ! -d "$dir/.git" ]; then
      if [ -e "$dir" ]; then fail "$name exists but is not a Git repository"; return; fi
      git clone "$url" "$dir" >> "$LOG" 2>&1
      if [ $? -ne 0 ]; then fail "$name clone failed"; return; fi
    fi
    git -C "$dir" fetch origin master --prune >> "$LOG" 2>&1
    if [ $? -ne 0 ]; then warn "$name master fetch failed; trying exact commit fetch"; fi
    git -C "$dir" cat-file -e "$FIX_COMMIT^{commit}" 2>/dev/null
    if [ $? -ne 0 ]; then
      git -C "$dir" fetch origin "$FIX_COMMIT" >> "$LOG" 2>&1
      if [ $? -ne 0 ]; then fail "$name could not fetch requested fix commit"; return; fi
    fi
    git -C "$dir" checkout --detach "$FIX_COMMIT" >> "$LOG" 2>&1
    if [ $? -ne 0 ]; then fail "$name could not checkout exact fix commit"; return; fi
    actual=$(git -C "$dir" rev-parse HEAD 2>/dev/null)
    if [ "$actual" = "$FIX_COMMIT" ]; then ok "$name pinned to $FIX_COMMIT"; else fail "$name commit mismatch: $actual"; fi
  }

  # -------- 2. CUSTOM NODE PACKS: core requested fixes first --------
  say ""
  say "========== 2/7 CUSTOM NODE PACKS =========="
  mkdir -p "$CUSTOM"
  git_powerlora_fix
  git_default "ComfyUI_Nvidia_VFX_Nodes" "https://github.com/Comfy-Org/ComfyUI_Nvidia_VFX_Nodes.git"
  git_default "ComfyUI-Lokken-VideoTools" "https://github.com/LordLocksley/ComfyUI-Lokken-VideoTools.git"
  git_default "Comfyui_Minimax_h3_latent_Upscaler" "https://github.com/LBH-123-AI/Comfyui_Minimax_h3_latent_Upscaler.git"
  git_default "ComfyUI-KJNodes" "https://github.com/kijai/ComfyUI-KJNodes.git"
  git_default "rgthree-comfy" "https://github.com/rgthree/rgthree-comfy.git"

  # -------- 3. PYTHON REQUIREMENTS --------
  say ""
  say "========== 3/7 PYTHON DEPENDENCIES =========="
  install_requirements() {
    name="$1"; req="$CUSTOM/$name/requirements.txt"
    if [ -f "$req" ]; then
      say "Installing $name requirements"
      "$PY" -m pip install -r "$req" >> "$LOG" 2>&1
      if [ $? -eq 0 ]; then ok "$name requirements"; else fail "$name requirements install failed"; fi
    else
      skip "$name has no requirements.txt"
    fi
  }
  if [ -x "$PY" ]; then
    install_requirements "ComfyUI_Nvidia_VFX_Nodes"
    install_requirements "ComfyUI-Lokken-VideoTools"
    install_requirements "Comfyui_Minimax_h3_latent_Upscaler"
    install_requirements "ComfyUI-KJNodes"
    install_requirements "rgthree-comfy"
    install_requirements "ComfyUI-H3-PowerLoraStack"
    "$PY" -m pip install safetensors einops >> "$LOG" 2>&1
    if [ $? -eq 0 ]; then ok "safetensors and einops present"; else fail "safetensors/einops install failed"; fi
  else
    fail "Python requirements not installed because $PY is missing"
  fi

  # -------- 4. MODEL DOWNLOADS --------
  say ""
  say "========== 4/7 MODEL FILES + ADALN BASIS =========="
  mkdir -p "$ROOT/models/diffusion_models" "$ROOT/models/vae" "$ROOT/models/text_encoders" "$ROOT/models/vae_approx" "$ROOT/models/latent_upscale_models" "$ROOT/models/loras" "$ROOT/models/h3_adaln"

  add_civitai_token() {
    u="$1"
    case "$u" in
      *civitai*)
        if [ -n "${CIVITAI_TOKEN:-}" ]; then
          case "$u" in *\?*) u="${u}&token=${CIVITAI_TOKEN}" ;; *) u="${u}?token=${CIVITAI_TOKEN}" ;; esac
        fi
        ;;
    esac
    TOKEN_URL="$u"
  }

  download_file() {
    label="$1"; url="$2"; dest="$3"; minbytes="$4"; sha="$5"
    size=0
    if [ -f "$dest" ]; then size=$(stat -c%s "$dest" 2>/dev/null || echo 0); fi
    if [ "$size" -ge "$minbytes" ]; then
      header_ok=0
      check_safetensors_header "$dest" >/dev/null 2>&1 && header_ok=1
      if [ "$header_ok" -eq 1 ]; then
        if [ -n "$sha" ]; then
          actual=$(sha256sum "$dest" 2>/dev/null | awk '{print $1}')
          if [ "$actual" = "$sha" ]; then skip "$label already present, header + SHA256 verified"; return; fi
          warn "$label existing file has wrong SHA256; replacing it"
          rm -f "$dest"
        else
          skip "$label already present, header verified"; return
        fi
      else
        warn "$label existing file has invalid safetensors header; replacing it"
        rm -f "$dest"
      fi
    fi

    say "Downloading $label"
    add_civitai_token "$url"
    url="$TOKEN_URL"
    mkdir -p "$(dirname "$dest")"
    if command -v curl >/dev/null 2>&1; then
      curl -fL --retry 5 --retry-delay 5 --retry-connrefused --connect-timeout 30 -C - -o "$dest" "$url" >> "$LOG" 2>&1
      rc=$?
    else
      fail "curl not available for $label; install curl and rerun"
      return
    fi
    size=0
    if [ -f "$dest" ]; then size=$(stat -c%s "$dest" 2>/dev/null || echo 0); fi
    if [ "$rc" -ne 0 ] || [ "$size" -lt "$minbytes" ]; then
      fail "$label download failed/undersized (${size} bytes); partial file kept for resume at $dest"
      return
    fi
    if ! check_safetensors_header "$dest" >> "$LOG" 2>&1; then
      fail "$label is not a valid safetensors file/header; removing invalid response"
      rm -f "$dest"
      return
    fi
    if [ -n "$sha" ]; then
      actual=$(sha256sum "$dest" 2>/dev/null | awk '{print $1}')
      if [ "$actual" != "$sha" ]; then
        fail "$label SHA256 mismatch (expected $sha, got $actual); removing bad file"
        rm -f "$dest"
        return
      fi
    fi
    ok "$label downloaded and validated (${size} bytes)"
  }

  # Eros Max INT8 selected by user. Kept under the workflow-friendly alias.
  download_file "Eros Max Ref2VA Orthfix INT8 diffusion checkpoint" \
    "https://huggingface.co/TenStrip/10Eros-Max/resolve/main/10Eros_Max_8stepTurbo_v1.0_ref2va_orthfix_int8.safetensors" \
    "$ROOT/models/diffusion_models/10Eros_Max_v1_ref2va_INT8.safetensors" \
    19000000000 "267331410282a5dab628632d62db1fbac4e96f4e3f8d488099cf33a58bb8e1d2"

  download_file "MiniMax H3 video VAE" \
    "https://huggingface.co/Kijai/MiniMax-H3-experimental/resolve/main/minimax_h3_mt_video_vae_int8_convrot.safetensors" \
    "$ROOT/models/vae/minimax_h3_mt_video_vae_int8_convrot.safetensors" \
    2500000000 "76b98fe3e0730541f18afbe38ebd698f06352e84f491acbadae1925674a8384b"

  download_file "MiniMax H3 audio VAE" \
    "https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/main/vae/minimax_h3_audio_vae_fp32.safetensors" \
    "$ROOT/models/vae/minimax_h3_audio_vae_fp32.safetensors" \
    500000000 "8e505d95dd1561d47abd43d4238fd40d9bb1ae9e147ed0a4cba778d76ae4db48"

  download_file "Qwen3-VL native H3 text encoder" \
    "https://huggingface.co/LokkenJP/TenEros_Max_optimized_learned/resolve/main/text_encoder/qwen3vl_32b_minimax_h3_native_w4g128_w6protected_15.35gb.safetensors" \
    "$ROOT/models/text_encoders/qwen3vl_32b_minimax_h3_native_w4g128_w6protected_15.35gb.safetensors" \
    14000000000 ""

  download_file "TAEH3 2D approximate preview decoder" \
    "https://huggingface.co/t8star/Taeh3-Comfy/resolve/main/models/vae_approx/taeh3_2d_kijai.safetensors" \
    "$ROOT/models/vae_approx/taeh3_2d_kijai.safetensors" \
    8000000 "f0f60fa072089997f817402098c2fd90777cb2660dd79cf5df42fc1e3e08e527"

  download_file "MiniMax H3 latent upscaler 2D FP16 weights" \
    "https://huggingface.co/LBH-123-AI/Minimax_h3_latent_Upscaler/resolve/main/minimax_h3_latent_upscaler_2d_conv_v1/minimax_h3_latent_upscaler_2d_conv_v1_fp16.safetensors" \
    "$ROOT/models/latent_upscale_models/minimax_h3_latent_upscaler_2d_conv_v1_fp16.safetensors" \
    300000000 "6e0f35692784ba2376704a48a90fb07f90aef76ef21200d5525d6627a54fe909"

  # AdaLN dense <-> curve basis used by the Power LoRA Stack fallback.
  download_file "H3 AdaLN SiLU timestep grid (pinned + SHA256)" \
    "$GRID_URL" \
    "$ROOT/models/h3_adaln/h3_silu_temb_grid.safetensors" \
    4000000 "$GRID_SHA"

  # -------- 5. ALL 15 WORKFLOW LORAS --------
  say ""
  say "========== 5/7 ALL 15 WORKFLOW LORAS =========="
  HF_LORA="https://huggingface.co/TenStrip/MMH3_Sulphur3Eros_Loras-MLP-energy-patches/resolve/main"
  download_file "MMH3 Realism Slider LoRA" "https://civitai.red/api/download/models/3421124?fileId=3315156" "$ROOT/models/loras/MMH3-RealismSlider-V1.safetensors" 1000000 ""
  download_file "H3 Vibrant Slider LoRA" "https://civitai.com/api/download/models/3338755?fileId=3225353" "$ROOT/models/loras/h3_Vibrant_slider_rank4.safetensors" 1000000 ""
  download_file "motion booster LoRA" "$HF_LORA/motion_booster_v2_mlp_e995_r8.safetensors" "$ROOT/models/loras/motion_booster_v2_mlp_e995_r8.safetensors" 1000000 ""
  download_file "plora LoRA" "$HF_LORA/plora_mlp_e995_r4.safetensors" "$ROOT/models/loras/plora_mlp_e995_r4.safetensors" 1000000 ""
  download_file "silver anel warmup LoRA" "$HF_LORA/silver_anel_warmup_mlp_e995_r8.safetensors" "$ROOT/models/loras/silver_anel_warmup_mlp_e995_r8.safetensors" 1000000 ""
  download_file "slop bounce LoRA" "$HF_LORA/slop_bounce_e995_r8.safetensors" "$ROOT/models/loras/slop_bounce_e995_r8.safetensors" 1000000 ""
  download_file "cum merge LoRA" "$HF_LORA/cum_merge_e995_r8.safetensors" "$ROOT/models/loras/cum_merge_e995_r8.safetensors" 1000000 ""
  download_file "final cut LoRA" "$HF_LORA/final_cut_e995_r6.safetensors" "$ROOT/models/loras/final_cut_e995_r6.safetensors" 1000000 ""
  download_file "anime NSFW LoRA" "$HF_LORA/animeNSFW_e995_r8.safetensors" "$ROOT/models/loras/animeNSFW_e995_r8.safetensors" 1000000 ""
  download_file "ass jiggle LoRA" "$HF_LORA/ass_jiggle_e995_r13.safetensors" "$ROOT/models/loras/ass_jiggle_e995_r13.safetensors" 1000000 ""
  download_file "NSFW unlocked LoRA" "$HF_LORA/NSFWunlocked3_e995_r12.safetensors" "$ROOT/models/loras/NSFWunlocked3_e995_r12.safetensors" 1000000 ""
  download_file "lactation LoRA" "$HF_LORA/lactation-minimax_h3-v1.e02850_rank6.safetensors" "$ROOT/models/loras/lactation-minimax_h3-v1.e02850_rank6.safetensors" 1000000 ""
  download_file "slop twerk LoRA" "$HF_LORA/slop_twerk_e995_r8.safetensors" "$ROOT/models/loras/slop_twerk_e995_r8.safetensors" 1000000 ""
  download_file "synth pussy LoRA" "$HF_LORA/synth_pussy_e995_r8.safetensors" "$ROOT/models/loras/synth_pussy_e995_r8.safetensors" 1000000 ""
  download_file "titfuck LoRA" "$HF_LORA/titfuck101_e995_r8.safetensors" "$ROOT/models/loras/titfuck101_e995_r8.safetensors" 1000000 ""
fi

# -------- 6. VERIFY EXISTING INSTALLATION --------
say ""
say "========== 6/7 VERIFICATION =========="

verify_repo_file() {
  label="$1"; dir="$2"; file="$3"
  if [ -f "$dir/$file" ]; then ok "$label: $file present"; else fail "$label missing $file"; fi
}
verify_file() {
  label="$1"; file="$2"; minbytes="$3"; sha="$4"
  size=0
  if [ -f "$file" ]; then size=$(stat -c%s "$file" 2>/dev/null || echo 0); fi
  if [ "$size" -lt "$minbytes" ]; then fail "$label missing/undersized ($size bytes): $file"; return; fi
  if ! check_safetensors_header "$file" >> "$LOG" 2>&1; then fail "$label invalid safetensors header: $file"; return; fi
  if [ -n "$sha" ]; then
    actual=$(sha256sum "$file" 2>/dev/null | awk '{print $1}')
    if [ "$actual" != "$sha" ]; then fail "$label SHA256 mismatch: $file"; return; fi
  fi
  ok "$label verified (${size} bytes)"
}

verify_repo_file "H3 Power LoRA Stack" "$CUSTOM/ComfyUI-H3-PowerLoraStack" "__init__.py"
actual=$(git -C "$CUSTOM/ComfyUI-H3-PowerLoraStack" rev-parse HEAD 2>/dev/null)
if [ "$actual" = "$FIX_COMMIT" ]; then ok "H3 Power LoRA exact fix commit verified"; else fail "H3 Power LoRA commit mismatch (expected $FIX_COMMIT, got $actual)"; fi
verify_repo_file "NVIDIA VFX Nodes" "$CUSTOM/ComfyUI_Nvidia_VFX_Nodes" "__init__.py"
verify_repo_file "Lokken VideoTools" "$CUSTOM/ComfyUI-Lokken-VideoTools" "__init__.py"
verify_repo_file "H3 Latent Upscaler" "$CUSTOM/Comfyui_Minimax_h3_latent_Upscaler" "__init__.py"
verify_repo_file "KJNodes" "$CUSTOM/ComfyUI-KJNodes" "__init__.py"
verify_repo_file "rgthree-comfy" "$CUSTOM/rgthree-comfy" "__init__.py"

verify_file "Eros Max INT8 checkpoint" "$ROOT/models/diffusion_models/10Eros_Max_v1_ref2va_INT8.safetensors" 19000000000 "267331410282a5dab628632d62db1fbac4e96f4e3f8d488099cf33a58bb8e1d2"
verify_file "H3 video VAE" "$ROOT/models/vae/minimax_h3_mt_video_vae_int8_convrot.safetensors" 2500000000 "76b98fe3e0730541f18afbe38ebd698f06352e84f491acbadae1925674a8384b"
verify_file "H3 audio VAE" "$ROOT/models/vae/minimax_h3_audio_vae_fp32.safetensors" 500000000 "8e505d95dd1561d47abd43d4238fd40d9bb1ae9e147ed0a4cba778d76ae4db48"
verify_file "Qwen3-VL text encoder" "$ROOT/models/text_encoders/qwen3vl_32b_minimax_h3_native_w4g128_w6protected_15.35gb.safetensors" 14000000000 ""
verify_file "TAEH3 preview decoder" "$ROOT/models/vae_approx/taeh3_2d_kijai.safetensors" 8000000 "f0f60fa072089997f817402098c2fd90777cb2660dd79cf5df42fc1e3e08e527"
verify_file "H3 latent upscaler weights" "$ROOT/models/latent_upscale_models/minimax_h3_latent_upscaler_2d_conv_v1_fp16.safetensors" 300000000 "6e0f35692784ba2376704a48a90fb07f90aef76ef21200d5525d6627a54fe909"
verify_file "H3 AdaLN SiLU grid" "$ROOT/models/h3_adaln/h3_silu_temb_grid.safetensors" 4000000 "$GRID_SHA"

LORA_OK=0
LORA_BAD=0
for f in \
  MMH3-RealismSlider-V1.safetensors \
  h3_Vibrant_slider_rank4.safetensors \
  motion_booster_v2_mlp_e995_r8.safetensors \
  plora_mlp_e995_r4.safetensors \
  silver_anel_warmup_mlp_e995_r8.safetensors \
  slop_bounce_e995_r8.safetensors \
  cum_merge_e995_r8.safetensors \
  final_cut_e995_r6.safetensors \
  animeNSFW_e995_r8.safetensors \
  ass_jiggle_e995_r13.safetensors \
  NSFWunlocked3_e995_r12.safetensors \
  lactation-minimax_h3-v1.e02850_rank6.safetensors \
  slop_twerk_e995_r8.safetensors \
  synth_pussy_e995_r8.safetensors \
  titfuck101_e995_r8.safetensors
do
  fpath="$ROOT/models/loras/$f"; size=0
  if [ -f "$fpath" ]; then size=$(stat -c%s "$fpath" 2>/dev/null || echo 0); fi
  if [ "$size" -ge 1000000 ] && check_safetensors_header "$fpath" >/dev/null 2>&1; then
    LORA_OK=$((LORA_OK + 1)); ok "LoRA valid: $f"
  else
    LORA_BAD=$((LORA_BAD + 1)); fail "LoRA missing/invalid: $f ($size bytes)"
  fi
done
say "LoRAs valid: $LORA_OK / 15; missing/invalid: $LORA_BAD"

# Python syntax checks for custom node modules.
if [ -x "$PY" ]; then
  for d in \
    "$CUSTOM/ComfyUI-H3-PowerLoraStack" \
    "$CUSTOM/ComfyUI_Nvidia_VFX_Nodes" \
    "$CUSTOM/ComfyUI-Lokken-VideoTools" \
    "$CUSTOM/Comfyui_Minimax_h3_latent_Upscaler" \
    "$CUSTOM/ComfyUI-KJNodes" \
    "$CUSTOM/rgthree-comfy"
  do
    if [ -d "$d" ]; then
      "$PY" -m compileall -q "$d" >> "$LOG" 2>&1
      if [ $? -eq 0 ]; then ok "Python syntax check: $(basename "$d")"; else fail "Python syntax check: $(basename "$d")"; fi
    fi
  done
  if "$PY" -c 'import torch, safetensors, einops; print("torch",torch.__version__,"CUDA build",torch.version.cuda,"CUDA available",torch.cuda.is_available())' >> "$LOG" 2>&1; then
    ok "ComfyUI torch/safetensors/einops import check"
  else
    fail "ComfyUI Python imports failed; see $LOG"
  fi
  if "$PY" -m pip show nvidia-vfx >> "$LOG" 2>&1; then
    ok "NVIDIA VFX Python distribution installed"
  else
    warn "nvidia-vfx distribution not detected; RTX VFX nodes may not run until requirements install succeeds"
  fi
else
  fail "Cannot run Python verification; $PY missing"
fi

if command -v node >/dev/null 2>&1 && [ -f "$CUSTOM/ComfyUI-H3-PowerLoraStack/web/h3_power_lora_stack.js" ]; then
  node --check "$CUSTOM/ComfyUI-H3-PowerLoraStack/web/h3_power_lora_stack.js" >> "$LOG" 2>&1
  if [ $? -eq 0 ]; then ok "Power LoRA Stack frontend JavaScript syntax"; else fail "Power LoRA Stack frontend JavaScript syntax check"; fi
else
  skip "Node.js unavailable or Power LoRA frontend file not found; skipped JS syntax check"
fi

# GPU diagnostics are informative, not an install failure if the pod currently exposes no GPU.
if [ -x "$PY" ]; then
  "$PY" - <<'PY' >> "$LOG" 2>&1
import torch
print("PyTorch:", torch.__version__)
print("CUDA build:", torch.version.cuda)
print("CUDA available:", torch.cuda.is_available())
if torch.cuda.is_available():
    print("GPU:", torch.cuda.get_device_name(0))
PY
  if [ $? -eq 0 ]; then ok "GPU diagnostic completed (details in report)"; else warn "GPU diagnostic unavailable"; fi
fi

# -------- 7. FINAL SUMMARY --------
say ""
say "========== 7/7 FINAL REPORT =========="
say "SUCCESS: $SUCCESS_COUNT"
say "SKIPPED / ALREADY PRESENT: $SKIP_COUNT"
say "WARNINGS: $WARN_COUNT"
say "FAILURES: $FAIL_COUNT"
say "LoRAs valid: ${LORA_OK:-not-run}/15"
say "AdaLN basis: $ROOT/models/h3_adaln/h3_silu_temb_grid.safetensors"
say "Failure log: $FAILLOG"
say "Full log: $LOG"
df -h "$ROOT" | tee -a "$LOG"
if [ "$FAIL_COUNT" -eq 0 ]; then
  say "RESULT: ALL INSTALLER CHECKS PASSED. Fully restart ComfyUI before testing the Power LoRA Stack."
  exit 0
else
  say "RESULT: $FAIL_COUNT FAILURE(S). Open $FAILLOG and fix those exact items; rerun the installer to resume."
  exit 1
fi
