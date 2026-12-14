H3 / EROS MAX MASTER INSTALLER v2
=================================

This version adds the missing AdaLN SiLU timestep grid and verifies it by SHA256.
It also pins ComfyUI-H3-PowerLoraStack to the exact fix commit supplied by you:
016b4b3f9ff1580bc31272dc82f986a7e47af8db

IMPORTANT WORKFLOW PRESERVATION
-------------------------------
The installer does NOT edit or replace your workflow JSON files. It does not
change your first-pass setting (you said you use 0.5), second-pass settings, or
RTX upscale setting (you said you keep it enabled). It only installs/updates
custom nodes, Python requirements, model files, LoRAs, and the AdaLN grid.

WHERE THE ADA LN GRID GOES
--------------------------
/workspace/ComfyUI/models/h3_adaln/h3_silu_temb_grid.safetensors

Source revision:
Larryvrh/ComfyUI-MiniMax-H3-Turbo
commit a7624b4c00626a8ae7e78860769389d706565190

Expected SHA256:
30eb3c2cc7fb6b470d9717ff840d359313ac27cd64b705e32da1baa10f72d6a8

The Power LoRA Stack searches models/h3_adaln automatically. The installer
checks the file header, payload bounds, and checksum. The actual AdaLN basis
fit remains model-dependent: after restarting ComfyUI, check the Power LoRA
Stack report/log. A fit residual <= 5e-3 is accepted by this extension. If the
extension reports that the residual exceeds 5e-3, do not force the conversion;
the supplied grid may not match that checkpoint's bake.

ONE-TIME SETUP
--------------
1. In RunPod Jupyter File Browser, upload:
   H3_ErosMax_MASTER_INSTALLER_v2.sh
   into /workspace/ComfyUI/

2. In Jupyter Terminal, run this single command:

   cd /workspace/ComfyUI && sh H3_ErosMax_MASTER_INSTALLER_v2.sh

The script uses POSIX /bin/sh and the ComfyUI Python interpreter:
/opt/venv/bin/python

RESUME / RE-RUN
---------------
Run the same command again. Valid files are skipped; incomplete files resume
with curl; repositories already cloned are updated; failures are listed.

VERIFY ONLY (NO DOWNLOADS / NO INSTALLS)
----------------------------------------
After the installer finishes, run:

   cd /workspace/ComfyUI && sh H3_ErosMax_MASTER_INSTALLER_v2.sh --verify-only

REPORT FILES
------------
Full report:
/workspace/ComfyUI/H3_MASTER_INSTALL_REPORT.log

Failures only:
/workspace/ComfyUI/H3_MASTER_INSTALL_FAILURES.log

The summary prints SUCCESS, SKIPPED, WARNINGS, FAILURES, and valid LoRA count.
A zero installer failure count means file/repository checks passed; it does not
prove that every LoRA is semantically compatible or that the RTX VFX runtime is
usable on the currently allocated GPU.

CIVITAI
-------
If either Civitai LoRA requires authentication, set CIVITAI_TOKEN in the
Jupyter Terminal before running the installer. Do not paste the token into
chat. Example (replace the placeholder locally):

   export CIVITAI_TOKEN='YOUR_CIVITAI_TOKEN'
   cd /workspace/ComfyUI && sh H3_ErosMax_MASTER_INSTALLER_v2.sh

AFTER INSTALLATION
------------------
1. Fully restart ComfyUI (not just refresh the browser).
2. Load your existing workflow.
3. In the Power LoRA Stack report/log, look for a line similar to:

   H3 PowerLoraStack: adaLN basis from /workspace/ComfyUI/models/h3_adaln/h3_silu_temb_grid.safetensors, residual 1.7e-03

   The exact residual varies by checkpoint. The extension accepts fits <= 5e-3.
4. If the old "adaLN porting unavailable" warning remains, send the relevant
   ComfyUI startup/queue log. Do not delete or replace the Eros checkpoint.

WHAT THE SCRIPT DOES
--------------------
- Installs apt tools, build tools, ffmpeg and Python development headers
  (python3.12-dev, with python3-dev fallback).
- Updates H3 Power LoRA Stack and checks out your exact fix commit first.
- Clones/updates NVIDIA VFX Nodes, Lokken VideoTools, the H3 latent upscaler,
  KJNodes and rgthree-comfy.
- Installs declared Python requirements into /opt/venv (not system Python).
- Downloads/verifies the Eros INT8 checkpoint, H3 VAEs, native Qwen3-VL text
  encoder, TAEH3 preview decoder, latent upscaler weights, AdaLN grid and the
  15 LoRAs previously identified in your workflow.
- Validates safetensors headers and payload lengths without loading tensors
  into RAM; SHA256-checks files for which a published checksum is available.
- Writes a pass/fail report and continues through independent tasks so it can
  report more than one failure in a single run.

LIMITS
-----
No installer can guarantee zero network/authentication failures. Civitai may
require a token. NVIDIA VFX also depends on a supported RTX GPU and compatible
CUDA/PyTorch runtime. The installer reports these separately; it does not
silently replace or reinstall your PyTorch build.
