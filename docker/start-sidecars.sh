#!/usr/bin/env bash
set -Eeuo pipefail
if [[ -z "${DATA_DIR:-}" ]]; then
  if [[ -d /workspace ]]; then DATA_DIR=/workspace; else DATA_DIR=/data; fi
fi
mkdir -p "$DATA_DIR/runpod-boot" /tmp/filebrowser-cache
JUPYTER_PASSWORD="${JUPYTER_PASSWORD:-}"
FB_PASSWORD="${FILEBROWSER_ADMIN_PASSWORD:-${FILEBROWSER_PASSWORD:-}}"
if [[ -n "$JUPYTER_PASSWORD" ]]; then
  nohup /opt/jupyter-venv/bin/python -m jupyter lab --ip=0.0.0.0 --port=8888 --no-browser --allow-root \
    --ServerApp.root_dir="$DATA_DIR" --ServerApp.token="$JUPYTER_PASSWORD" \
    --ServerApp.allow_remote_access=True --ServerApp.trust_xheaders=True \
    >> "$DATA_DIR/runpod-boot/jupyter.log" 2>&1 &
  echo $! > "$DATA_DIR/runpod-boot/jupyter.pid"
else
  echo 'JUPYTER_PASSWORD missing; JupyterLab not started.' >> "$DATA_DIR/runpod-boot/sidecars.log"
fi
if [[ -n "$FB_PASSWORD" ]]; then
  export FILEBROWSER_ADMIN_PASSWORD="$FB_PASSWORD"
  cat > "$DATA_DIR/runpod-boot/filebrowser.yaml" <<YAML
http:
  port: 8080
  listen: "0.0.0.0"
  disableWebDAV: false
  trustProxyHeaders: true
server:
  database:
    path: "$DATA_DIR/runpod-boot/filebrowser.sqlite"
  cacheDir: "/tmp/filebrowser-cache"
  sources:
    - path: "$DATA_DIR"
      config:
        defaultEnabled: true
    - path: "/opt/ComfyUI/user/default/workflows"
      config:
        defaultEnabled: true
    - path: "/opt/ComfyUI/input"
      config:
        defaultEnabled: true
    - path: "/opt/ComfyUI/output"
      config:
        defaultEnabled: true
auth:
  adminUsername: admin
  methods:
    password:
      enabled: true
YAML
  nohup /usr/local/bin/filebrowser -c "$DATA_DIR/runpod-boot/filebrowser.yaml" >> "$DATA_DIR/runpod-boot/filebrowser.log" 2>&1 &
  echo $! > "$DATA_DIR/runpod-boot/filebrowser.pid"
else
  echo 'FILEBROWSER_ADMIN_PASSWORD missing; FileBrowser not started.' >> "$DATA_DIR/runpod-boot/sidecars.log"
fi
echo "Sidecars requested $(date -Is), DATA_DIR=$DATA_DIR" >> "$DATA_DIR/runpod-boot/sidecars.log"
