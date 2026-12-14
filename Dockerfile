# Derived from the exact image that already provisions the user's Qwen profile.
FROM docker.io/nomadoor/comfy-with-comfyui-runpod:latest
USER root
ENV PROFILE=qwen-image-2-1 COMFY_DIR=/opt/ComfyUI JUPYTER_ENABLE_LAB=yes ENABLE_MANAGER=1

# Isolate Jupyter dependencies from ComfyUI's CUDA/PyTorch environment.
RUN uv venv /opt/jupyter-venv --python /opt/venv/bin/python && \
    uv pip install --python /opt/jupyter-venv/bin/python --no-cache "jupyterlab>=4.4,<5"
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates git && \
    curl -fL --retry 5 --retry-delay 3 https://github.com/gtsteffaniak/filebrowser/releases/latest/download/linux-amd64-filebrowser -o /usr/local/bin/filebrowser && \
    chmod 0755 /usr/local/bin/filebrowser && filebrowser version && rm -rf /var/lib/apt/lists/*

COPY scripts/ /opt/runpod-extended/scripts/
COPY workflows/ /opt/runpod-extended/workflows/
COPY docker/patch_bootstrap.py /opt/runpod-extended/patch_bootstrap.py
COPY docker/prepare-persistent.sh /opt/runpod-extended/prepare-persistent.sh
COPY docker/start-sidecars.sh /opt/runpod-extended/start-sidecars.sh
COPY docker/install-extras.sh /opt/runpod-extended/install-extras.sh
RUN chmod 0755 /opt/runpod-extended/prepare-persistent.sh /opt/runpod-extended/start-sidecars.sh /opt/runpod-extended/install-extras.sh && \
    /opt/venv/bin/python /opt/runpod-extended/patch_bootstrap.py
# Parent image's original entrypoint/CMD are intentionally inherited.
