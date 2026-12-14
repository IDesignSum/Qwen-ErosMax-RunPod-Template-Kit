# Qwen 2.1 + Eros Max RunPod Template Kit

A derived RunPod image based on the user's existing image, without replacing its Qwen profile or boot sequence:

`docker.io/nomadoor/comfy-with-comfyui-runpod:latest`

## What is retained from the original image

- `PROFILE=qwen-image-2-1` remains the selected profile.
- The original `/opt/runpod/boot.sh` and bootstrap remain the container entrypoint.
- The original profile download, ComfyUI update, model download, custom-node dependency install, frontend preparation, and Qwen workflow provisioning still run.
- The parent's ComfyUI launch and process supervision remain in place. The derived image only adds hooks before profile setup and after profile setup.
- The original profile workflows remain available through the same Workflows tab. This kit adds workflows; it does not replace the profile workflow set.

## Added services and models

### Browser services

- ComfyUI: HTTP `8188`.
- File Browser Quantum: HTTP `8080`, user `admin`, password from `FILEBROWSER_ADMIN_PASSWORD`.
- JupyterLab: HTTP `8888`, token from `JUPYTER_PASSWORD`.

JupyterLab is installed into a separate `/opt/jupyter-venv`, not ComfyUI's `/opt/venv`, so its Python dependencies do not modify the ComfyUI CUDA/PyTorch environment.

File Browser and Jupyter start before the long model add-on stage. File Browser can browse the persistent data volume, ComfyUI workflows, inputs, and outputs. WebDAV is enabled for compatible desktop transfer clients. FileBrowser's temporary cache stays on local `/tmp` storage, while uploads and model files go directly to the persistent volume. JupyterLab opens at the persistent data root; its terminal can also access `/opt/ComfyUI`. Upload throughput is still bounded by your connection and the RunPod proxy/network-volume path; the file manager cannot exceed those limits.

### Qwen Image 2.1 Uncensored BF16

- Diffusion GGUF: `qwen-image-2.1-UC-BF16.gguf`.
- Text encoder: `qwen3vl_8b_bf16.safetensors`.
- VAE: `qwen_image_2.1_vae_bf16.safetensors`.
- GGUF node: maintained `leejet/ComfyUI-GGUF`.
- Workflow: `Qwen21_Uncensored_BF16_Ref3Image.json`, based on the user's uploaded three-reference workflow. It retains all three image input slots, prompt, resolution, and sampler graph; only the model/encoder/VAE loader selection is configured for the BF16 uncensored set.

The model card lists the BF16 GGUF at 14.23 GB, the BF16 encoder at 17.53 GB, and the VAE at 676 MB. The repository specifies the Qwen Research License. Review that license for your intended use.

### Eros Max / MiniMax H3

Uses the user's saved Dec 9 `ErosMax_MASTER_INSTALLER.sh` as the source. The adapted copy changes only the installation roots so it targets `/opt/ComfyUI` and the RunPod persistent `$DATA_DIR/models` directory. It keeps the installer’s node list, pinned Power LoRA commit, model sources, integrity checks, and embedded `ErosMax_2Pass_I2V_READY.json` workflow.

The saved installer installs:

- `ComfyUI-H3-PowerLoraStack`, pinned to `016b4b3f9ff1580bc31272dc82f986a7e47af8db`.
- `ComfyUI_Nvidia_VFX_Nodes`.
- `ComfyUI-Lokken-VideoTools`.
- `Comfyui_Minimax_h3_latent_Upscaler`.
- `ComfyUI-KJNodes` and `rgthree-comfy`.
- Eros Max INT8 Orthfix checkpoint, H3 video/audio VAEs, H3 Qwen3-VL encoder, TAEH3 preview decoder, latent upscaler, and checksum-pinned AdaLN SiLU grid.
- The saved two-pass I2V workflow. Its 15 optional LoRA slots remain off by default, as in the source installer.

## Persistent layout

Attach a RunPod Network Volume at `/workspace`. The base image automatically selects `/workspace` when mounted and otherwise falls back to `/data`.

This image makes the following paths persistent on that volume before the original Qwen profile setup runs:

- `/opt/ComfyUI/custom_nodes` → `$DATA_DIR/custom_nodes`
- `/opt/ComfyUI/input` → `$DATA_DIR/comfyui-input`
- `/opt/ComfyUI/output` → `$DATA_DIR/comfyui-output`
- `/opt/ComfyUI/user/default/workflows` → `$DATA_DIR/comfyui-workflows`
- All model assets → `$DATA_DIR/models`

The add-on appends the extra H3 model categories (`vae_approx`, `latent_upscale_models`, and `h3_adaln`) to the base image's `extra_model_paths.yaml`; it does not overwrite the base profile's model path configuration.

Recommended storage: **250 GB Network Volume**. 200 GB is a practical minimum, depending on how many outputs and optional LoRAs you retain. The original Qwen profile, uncensored Qwen BF16 set, and Eros/H3 weights together require a large first-boot download.

## Build and publish the derived image

The kit is a Docker build context, not a pre-published image. It cannot be pushed into your Docker Hub/GHCR account from this chat because no registry credentials or account access are available.

### Easiest route: GitHub Actions + GHCR

1. Create a new GitHub repository.
2. Upload the contents of this kit to the repository root, including the `.github` directory.
3. Push to the `main` branch. The included workflow `.github/workflows/build-and-publish.yml` builds the image for `linux/amd64` and publishes it to GitHub Container Registry using the repository's `GITHUB_TOKEN`.
4. After the action succeeds, use `ghcr.io/OWNER/REPOSITORY:latest` as the RunPod container image. Make the GHCR package public, or configure RunPod registry authentication if you keep it private.

### Alternative: build locally with Docker Buildx

```bash
export IMAGE=YOUR_DOCKERHUB_USERNAME/qwen-erosmax-runpod:latest
docker login
docker buildx build --pull --platform linux/amd64 -t "$IMAGE" --push .
```

## RunPod template settings

- Container image: your newly published derived image (not the original base image).
- HTTP ports: `8188`, `8080`, `8888`.
- Network Volume: mount at `/workspace`, 250 GB recommended.
- Container disk: 150 GB is fine for this arrangement; model files, workflows, custom nodes, inputs, and outputs go to the volume.
- Start command: leave empty. The original image startup command is inherited.

Environment variables:

| Name | Value |
|---|---|
| `PROFILE` | `qwen-image-2-1` |
| `JUPYTER_PASSWORD` | Private long random token/password |
| `FILEBROWSER_ADMIN_PASSWORD` | Different private strong password |
| `BOOT_TIMEOUT_MINUTES` | `360` |
| `FAIL_STOP_MINUTES` | `15` |
| `DL_CONCURRENCY` | `8` |

Leave `DATA_DIR` unset so the base `boot.sh` selects the attached `/workspace` volume. Do not place passwords in a public/shared template; use private RunPod environment secrets. These services are exposed through RunPod HTTP proxy URLs and must remain password-protected.

## First boot sequence

1. The extension links ComfyUI custom nodes, input/output folders, and workflow folder onto the Network Volume.
2. JupyterLab and File Browser start.
3. The original Qwen profile installs as before, including its existing models and workflows.
4. The Eros Max installer installs its original node/model/workflow stack.
5. The extension installs Leejet GGUF support and downloads the uncensored Qwen BF16 GGUF, BF16 encoder, and VAE.
6. The original bootstrap starts ComfyUI on port `8188`.

The add-on writes logs under `$DATA_DIR/runpod-boot/`:

- `persistent-paths.log`
- `jupyter.log`
- `filebrowser.log`
- `sidecars.log`
- `qwen-erosmax-install.log`

A completion marker skips repeat add-on model downloads when the persistent model files, workflows, and node repositories are all present. Partial `.part` downloads are retained for resumption.

## Validation boundary

The included kit has local static checks for shell syntax, Python syntax, JSON parsing, workflow loader/model settings, and the exact base-bootstrap patch points confirmed from the original base-image source. It has **not** been built in Docker or launched on a live RunPod account in this session. A published image and RunPod template still need to be created in your registry/account using the included GitHub Actions workflow or Docker Buildx command. CUDA execution of H3's NVIDIA VFX feature depends on the allocated GPU and runtime compatibility.
