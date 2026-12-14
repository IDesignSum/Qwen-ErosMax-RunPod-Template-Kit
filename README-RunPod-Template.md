# Qwen 2.1 + Eros Max RunPod Template Kit

A derived RunPod image based on the existing Qwen profile image:

`docker.io/nomadoor/comfy-with-comfyui-runpod:latest`

## ComfyUI extensions installed before launch

The first-boot add-on hook installs both extensions into the persistent `custom_nodes` directory after base profile provisioning and before the inherited ComfyUI launcher runs:

- `Comfy-Org/ComfyUI-Manager` for Manager UI and custom-node management. The derived image sets `ENABLE_MANAGER=1`.
- `dchuk/comfyui-batch-image-processing` for batch image loading, saving, and queue processing.

The installer checks these repositories before its completion-marker shortcut on every boot. Therefore, even if the model installer already completed on a previous boot, missing extensions are still installed before ComfyUI starts. There is no Jupyter-based manual restart step.

## Preserved base profile and launch behavior

- `PROFILE=qwen-image-2-1` is retained.
- The original `/opt/runpod/boot.sh`, bootstrap, ComfyUI launcher, and supervisor remain in place.
- ComfyUI stays at `/opt/ComfyUI`, using the existing `/opt/venv`.
- JupyterLab remains isolated in `/opt/jupyter-venv` and does not change ComfyUI's Torch/CUDA environment.
- Existing workflows, models, and Eros Max installation steps remain in the repository.

## Services

| Service | Port |
|---|---:|
| ComfyUI | 8188 |
| File Browser | 8080 |
| JupyterLab | 8888 |

Set `JUPYTER_PASSWORD` and `FILEBROWSER_ADMIN_PASSWORD` as private RunPod environment secrets.

## Persistent data

Attach a RunPod Network Volume at `/workspace`. Custom nodes, workflows, inputs, outputs, and models are stored on that volume, so the Manager and batch nodes persist across pod replacement.

## Build and deploy

Push changes to `main`. The included GitHub Actions workflow builds the Docker image for `linux/amd64` and publishes it to GHCR. After the workflow succeeds, set the RunPod template's image to:

`ghcr.io/idesignsum/qwen-erosmax-runpod-template-kit:latest`

Leave the RunPod start command empty so the inherited base bootstrap remains in control.

## First boot order

1. Prepare persistent custom-node, workflow, input, and output directories.
2. Start JupyterLab and File Browser sidecars.
3. Run the original Qwen profile setup.
4. Install/check ComfyUI-Manager and Batch Image Processing.
5. Run the Eros Max and Qwen add-on model/workflow installation.
6. Let the original bootstrap start ComfyUI with those nodes already present.

The add-on install log is `$DATA_DIR/runpod-boot/qwen-erosmax-install.log`. The installer completion marker is `$DATA_DIR/runpod-boot/qwen-erosmax-v1.done`.
