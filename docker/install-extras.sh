#!/usr/bin/env bash
set -Eeuo pipefail
COMFY_DIR="${COMFY_DIR:-/opt/ComfyUI}"
PY=/opt/venv/bin/python
if [[ -z "${DATA_DIR:-}" ]]; then if [[ -d /workspace ]]; then DATA_DIR=/workspace; else DATA_DIR=/data; fi; fi
MODEL_DIR="$DATA_DIR/models"; CUSTOM="$COMFY_DIR/custom_nodes"; WF_DIR="$COMFY_DIR/user/default/workflows"
STATE="$DATA_DIR/runpod-boot/qwen-erosmax-v1.done"; LOG="$DATA_DIR/runpod-boot/qwen-erosmax-install.log"
mkdir -p "$DATA_DIR/runpod-boot" "$MODEL_DIR" "$CUSTOM" "$WF_DIR"
exec > >(tee -a "$LOG") 2>&1
echo "=== Qwen + Eros Max extension ==="; echo "COMFY_DIR=$COMFY_DIR DATA_DIR=$DATA_DIR"
[[ -f "$COMFY_DIR/main.py" ]] || { echo "ComfyUI not found: $COMFY_DIR"; exit 2; }

# These extensions must exist before the inherited bootstrap launches ComfyUI.
# Install/check them before the add-on completion-marker shortcut.
ensure_custom_node() {
  local name="$1" url="$2" path="$CUSTOM/$name"
  if [[ -d "$path/.git" ]]; then
    echo "[OK] Custom node already present: $name"
  elif [[ -e "$path" ]]; then
    echo "ERROR: $path exists but is not a Git checkout; refusing to overwrite it."
    exit 9
  else
    echo "[INSTALL] Custom node: $name"
    git clone --depth 1 "$url" "$path"
  fi
}
ensure_custom_node "comfyui-manager" "https://github.com/Comfy-Org/ComfyUI-Manager.git"
ensure_custom_node "comfyui-batch-image-processing" "https://github.com/dchuk/comfyui-batch-image-processing.git"

expected=(
 "$MODEL_DIR/diffusion_models/qwen-image-2.1-UC-BF16.gguf"
 "$MODEL_DIR/text_encoders/qwen3vl_8b_bf16.safetensors"
 "$MODEL_DIR/vae/qwen_image_2.1_vae_bf16.safetensors"
 "$MODEL_DIR/diffusion_models/10Eros_Max_v1_ref2va_INT8.safetensors"
 "$MODEL_DIR/vae/minimax_h3_mt_video_vae_int8_convrot.safetensors"
 "$MODEL_DIR/vae/minimax_h3_audio_vae_fp32.safetensors"
 "$MODEL_DIR/text_encoders/qwen3vl_32b_minimax_h3_native_w4g128_w6protected_15.35gb.safetensors"
 "$MODEL_DIR/vae_approx/taeh3_2d_kijai.safetensors"
 "$MODEL_DIR/latent_upscale_models/minimax_h3_latent_upscaler_2d_conv_v1_fp16.safetensors"
 "$MODEL_DIR/h3_adaln/h3_silu_temb_grid.safetensors"
)
node_dirs=(
 "$CUSTOM/comfyui-manager"
 "$CUSTOM/comfyui-batch-image-processing"
 "$CUSTOM/ComfyUI-H3-PowerLoraStack"
 "$CUSTOM/ComfyUI_Nvidia_VFX_Nodes"
 "$CUSTOM/ComfyUI-Lokken-VideoTools"
 "$CUSTOM/Comfyui_Minimax_h3_latent_Upscaler"
 "$CUSTOM/ComfyUI-KJNodes"
 "$CUSTOM/rgthree-comfy"
 "$CUSTOM/ComfyUI-GGUF"
)
workflows=(
 "$WF_DIR/ErosMax_2Pass_I2V_READY.json"
 "$WF_DIR/Qwen21_Reference_Edit_Current_Profile.json"
 "$WF_DIR/Qwen21_Uncensored_BF16_Ref3Image.json"
)
if [[ -f "$STATE" ]]; then
  ok=1
  for f in "${expected[@]}" "${workflows[@]}"; do [[ -s "$f" ]] || ok=0; done
  for d in "${node_dirs[@]}"; do [[ -f "$d/__init__.py" ]] || ok=0; done
  if [[ "$ok" == 1 ]]; then
    echo '[SKIP] All add-on model files, workflows and custom nodes are present on the persistent volume.'
    exit 0
  fi
fi
export COMFY_DIR DATA_DIR MODEL_DIR
bash /opt/runpod-extended/scripts/ErosMax_MASTER_INSTALLER_ADAPTED.sh
GGUF_DIR="$CUSTOM/ComfyUI-GGUF"
if [[ ! -d "$GGUF_DIR/.git" ]]; then [[ ! -e "$GGUF_DIR" ]] || { echo "Existing non-git GGUF folder: $GGUF_DIR"; exit 3; }; git clone --depth 1 https://github.com/leejet/ComfyUI-GGUF.git "$GGUF_DIR"; else git -C "$GGUF_DIR" pull --ff-only; fi
if [[ -f "$GGUF_DIR/requirements.txt" ]]; then "$PY" -m pip install -r "$GGUF_DIR/requirements.txt"; else "$PY" -m pip install gguf; fi
fetch_asset() {
 local name="$1" url="$2" dest="$3" min="$4"; mkdir -p "$(dirname "$dest")"
 if [[ -s "$dest" ]] && (( $(stat -c%s "$dest") >= min )); then echo "[SKIP] $name"; return; fi
 local part="$dest.part"; echo "[DOWNLOAD] $name"
 curl -fL --retry 8 --retry-delay 4 --retry-connrefused --connect-timeout 30 -C - -o "$part" "$url"
 local sz; sz=$(stat -c%s "$part"); if (( sz < min )); then echo "Incomplete $name ($sz bytes); partial retained."; exit 4; fi
 mv "$part" "$dest"; echo "[OK] $name ($sz bytes)"
}
# Refuse to start Qwen downloads unless the persistent volume can fit them.
# This check runs after Eros/H3 installation and counts only missing bytes.
QWEN_NEED=5368709120
need_qwen() {
  local file="$1" target="$2" have=0
  if [[ -s "$file" ]]; then have=$(stat -c%s "$file"); fi
  if (( have < target )); then QWEN_NEED=$((QWEN_NEED + target - have)); fi
}
need_qwen "$MODEL_DIR/diffusion_models/qwen-image-2.1-UC-BF16.gguf" 14230000000
need_qwen "$MODEL_DIR/text_encoders/qwen3vl_8b_bf16.safetensors" 17530000000
need_qwen "$MODEL_DIR/vae/qwen_image_2.1_vae_bf16.safetensors" 676000000
QWEN_FREE=$(df -Pk "$MODEL_DIR" | awk 'END{print $4*1024}')
if (( QWEN_FREE < QWEN_NEED )); then
  echo "ERROR: not enough free persistent storage for Qwen BF16; need about $((QWEN_NEED/1073741824)) GiB including 5 GiB reserve."
  exit 8
fi

REPO=https://huggingface.co/0xSojalSec/Qwen-Image-2.1-Uncensored-HF/resolve/main
fetch_asset 'Qwen UC BF16 GGUF' "$REPO/qwen-image-2.1-UC-BF16.gguf" "$MODEL_DIR/diffusion_models/qwen-image-2.1-UC-BF16.gguf" 13500000000
fetch_asset 'Qwen3-VL BF16 encoder' "$REPO/text_encoders/qwen3vl_8b_bf16.safetensors" "$MODEL_DIR/text_encoders/qwen3vl_8b_bf16.safetensors" 16500000000
fetch_asset 'Qwen BF16 VAE' "$REPO/vae/qwen_image_2.1_vae_bf16.safetensors" "$MODEL_DIR/vae/qwen_image_2.1_vae_bf16.safetensors" 600000000
install -m 0644 /opt/runpod-extended/workflows/Qwen21_Reference_Edit_Current_Profile.json "$WF_DIR/Qwen21_Reference_Edit_Current_Profile.json"
install -m 0644 /opt/runpod-extended/workflows/Qwen21_Uncensored_BF16_Ref3Image.json "$WF_DIR/Qwen21_Uncensored_BF16_Ref3Image.json"
"$PY" - "$WF_DIR/Qwen21_Uncensored_BF16_Ref3Image.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p)); by={n.get('id'):n for n in d['nodes']}
assert by[37]['type']=='UnetLoaderGGUF' and by[37]['widgets_values'][0]=='qwen-image-2.1-UC-BF16.gguf'
assert by[38]['widgets_values'][0]=='qwen3vl_8b_bf16.safetensors'
assert by[39]['widgets_values'][0]=='qwen_image_2.1_vae_bf16.safetensors'
assert by[64]['type']=='TextEncodeQwenImage21'
print('Qwen BF16 GGUF workflow graph validated.')
PY
for f in "${expected[@]}"; do [[ -s "$f" ]] || { echo "Missing required file: $f"; exit 5; }; done

# The base profile writes the primary model path file before this extension runs.
# Add only the extra H3 categories used by the saved Eros workflow.
PATHS="$COMFY_DIR/extra_model_paths.yaml"
if ! grep -q 'qwen_erosmax_extra_paths:' "$PATHS" 2>/dev/null; then
  cat >> "$PATHS" <<YAML

# Added by Qwen + Eros Max template extension.
qwen_erosmax_extra_paths:
  base_path: $MODEL_DIR
  vae_approx: vae_approx/
  latent_upscale_models: latent_upscale_models/
  h3_adaln: h3_adaln/
YAML
fi

for f in "${workflows[@]}"; do [[ -s "$f" ]] || { echo "Missing workflow: $f"; exit 6; }; done
for d in "${node_dirs[@]}"; do [[ -f "$d/__init__.py" ]] || { echo "Missing custom-node entrypoint: $d/__init__.py"; exit 7; }; done
printf 'installed=%s\n' "$(date -Is)" > "$STATE"
echo '=== Qwen + Eros Max installation completed ==='
