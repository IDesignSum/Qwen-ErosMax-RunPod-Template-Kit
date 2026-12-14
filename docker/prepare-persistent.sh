#!/usr/bin/env bash
set -Eeuo pipefail
COMFY_DIR="${COMFY_DIR:-/opt/ComfyUI}"
DATA_DIR="${DATA_DIR:-/workspace}"
mkdir -p "$DATA_DIR"

# Keep ComfyUI files that would otherwise live on the disposable container disk.
# This runs before the base profile setup, so its workflows and custom nodes write
# directly into the Network Volume from the beginning of each boot.
persist_dir() {
  local live="$1" target="$2" resolved
  mkdir -p "$(dirname "$target")" "$(dirname "$live")"
  if [[ -L "$live" ]]; then
    resolved="$(readlink -f "$live" || true)"
    if [[ "$resolved" == "$target" ]]; then return 0; fi
    echo "ERROR: $live is already a symlink to $resolved, expected $target" >&2
    exit 20
  fi
  if [[ -d "$live" ]]; then
    if [[ -d "$target" ]]; then
      cp -au "$live/." "$target/"
      rm -rf "$live"
    else
      mv "$live" "$target"
    fi
  else
    mkdir -p "$target"
  fi
  ln -s "$target" "$live"
  echo "Persistent path: $live -> $target"
}

persist_dir "$COMFY_DIR/custom_nodes" "$DATA_DIR/custom_nodes"
persist_dir "$COMFY_DIR/input" "$DATA_DIR/comfyui-input"
persist_dir "$COMFY_DIR/output" "$DATA_DIR/comfyui-output"
persist_dir "$COMFY_DIR/user/default/workflows" "$DATA_DIR/comfyui-workflows"

mkdir -p "$DATA_DIR/runpod-boot"
echo "Persistent ComfyUI paths prepared at $(date -Is) (DATA_DIR=$DATA_DIR)" >> "$DATA_DIR/runpod-boot/persistent-paths.log"
