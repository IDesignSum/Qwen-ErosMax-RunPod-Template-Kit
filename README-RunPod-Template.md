# Qwen 2.1 + Eros Max RunPod Template Kit

A derived RunPod image based on the user's existing image:

`docker.io/nomadoor/comfy-with-comfyui-runpod:latest`

## ComfyUI-Manager and batch image processing

The base image already integrates ComfyUI-Manager. This derived image explicitly sets `ENABLE_MANAGER=1`; the base bootstrap installs the matching `manager_requirements.txt`, configures Manager for its private RunPod proxy, and adds `--enable-manager` to ComfyUI's launch arguments. No second Manager repository is cloned, avoiding duplicate installations.

The add-on installer clones `dchuk/comfyui-batch-image-processing` into the persistent `custom_nodes` directory **after the base Qwen profile setup and before the inherited ComfyUI launcher starts**. Its Batch Image Loader, Batch Image Saver, and Batch Progress Formatter are therefore available on the first ComfyUI launch. The batch node is checked before the add-on completion-marker shortcut on every boot, so it is recovered even when the Eros/Qwen model setup has already completed. No Jupyter terminal restart is required.

## What is retained from the original image

- `PROFILE=qwen-image-2-1` remains selected.
- The original `/opt/runpod/boot.sh` and bootstrap remain the container entrypoint.
- The original profile download, ComfyUI update, model download, custom-node dependency install, frontend preparation, and Qwen workflow provisioning still run.
- The parent's ComfyUI launch and process supervision remain in place.
- Original profile workflows remain available; this kit adds workflows rather than replacing them.

## Added services and models

### Browser services

- ComfyUI: HTTP `8188`.
- File Browser Quantum: HTTP `8080`, user `admin`, password from `FILEBROWSER_ADMIN_PASSWORD`.
- JupyterLab: HTTP `8888`, token from `JUPYTER_PASSWORD`.

JupyterLab uses a separate `/opt/jupyter-venv`, preserving the ComfyUI CUDA/PyTorch environment.

### Qwen Image 2.1 Uncensored BF16

- Diffusion GGUF: `qwen-image-2.1-UC-BF16.gguf`.
- Text encoder: `qwen3vl_8b_bf16.safetensors`.
- VAE: `qwen_image_2.1_vae_bf16.safetensors`.
- GGUF node: `leejet/ComfyUI-GGUF`.
- Workflow: `Qwen21_Uncensored_BF16_Ref3Image.json`, retaining the three reference image slots and existing graph settings while configuring the BF16 model loaders.

### Eros Max / MiniMax H3

Uses the user's saved Eros Max installer adapted for `/opt/ComfyUI` and the persistent `$DATA_DIR/models` directory. It retains the original node list, pinned Power LoRA commit, model sources, integrity checks, and `ErosMax_2Pass_I2V_READY.json` workflow.

The saved installer installs H3 Power LoRA Stack, NVIDIA VFX Nodes, Lokken Video Tools, MiniMax H3 Latent Upscaler, KJNodes, rgthree, Eros Max/H3 model assets, and the two-pass I2V workflow.

## Persistent layout

Attach a RunPod Network Volume at `/workspace`. The base image selects `/workspace` when mounted and otherwise falls back to `/data`.

The image makes these paths persistent before the original profile setup:

- `/opt/ComfyUI/custom_nodes` → `$DATA_DIR/custom_nodes`
- `/opt/ComfyUI/input` → `$DATA_DIR/comfyui-input`
- `/opt/ComfyUI/output` → `$DATA_DIR/comfyui-output`
- `/opt/ComfyUI/user/default/workflows` → `$DATA_DIR/comfyui-workflows`
- Model assets → `$DATA_DIR/models`

Recommended storage: 250 GB Network Volume; 200 GB is a practical minimum depending on retained outputs and LoRAs.

## Build and publish

The GitHub Actions workflow builds the derived image for `linux/amd64` and publishes it to GHCR after a relevant push to `main`.

After the workflow succeeds, use:

`ghcr.io/idesignsum/qwen-erosmax-runpod-template-kit:latest`

as the RunPod container image. Keep the RunPod start command empty to preserve the inherited bootstrap.

## RunPod settings

- HTTP ports: `8188`, `8080`, `8888`.
- Network Volume: mount at `/workspace`.
- Set `JUPYTER_PASSWORD` and `FILEBROWSER_ADMIN_PASSWORD` as private RunPod environment secrets.
- Keep `PROFILE=qwen-image-2-1`, `ENABLE_MANAGER=1`, `BOOT_TIMEOUT_MINUTES=360`, `FAIL_STOP_MINUTES=15`, and `DL_CONCURRENCY=8`.
- Leave `DATA_DIR` unset so the base startup selects the attached volume.

## First boot sequence

1. Prepare persistent ComfyUI custom-node, workflow, input, and output directories.
2. Start JupyterLab and File Browser sidecars.
3. Run the original Qwen profile setup, including built-in Manager configuration.
4. The add-on installer checks/installs Batch Image Processing, then installs Eros Max/H3 and the uncensored Qwen BF16 add-ons.
5. The inherited bootstrap starts ComfyUI on port `8188` with Manager enabled and the batch nodes already installed.

The add-on log is `$DATA_DIR/runpod-boot/qwen-erosmax-install.log`. Batch Image Processing is checked on every boot, before the Eros/Qwen completion marker is considered.
