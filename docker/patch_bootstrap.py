#!/usr/bin/env python3
from pathlib import Path
import os

p = Path(os.environ.get('RUNPOD_BOOTSTRAP_PATH', '/opt/runpod/bootstrap/__main__.py'))
if not p.is_file():
    raise SystemExit(f'Base bootstrap not found: {p}')
s = p.read_text()
marker = '# QWEN_EROSMAX_EXTENSIONS_HOOK_V2'
if marker in s:
    print('Extension hook already installed.')
    raise SystemExit(0)

# Prepare persistent directories before profile setup, so the original Qwen
# profile installs its workflows and custom nodes directly onto the volume.
pre = '    Path(config.data_dir).mkdir(parents=True, exist_ok=True)\n'
if s.count(pre) != 1:
    raise SystemExit('Base bootstrap setup point changed; refusing unsafe patch.')
pre_insert = '''    Path(config.data_dir).mkdir(parents=True, exist_ok=True)
    # QWEN_EROSMAX_EXTENSIONS_HOOK_V2
    subprocess.run(["/bin/bash", "/opt/runpod-extended/prepare-persistent.sh"],
                   env=os.environ.copy(), check=True)
    subprocess.Popen(["/bin/bash", "/opt/runpod-extended/start-sidecars.sh"],
                     env=os.environ.copy(), start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
'''
s = s.replace(pre, pre_insert, 1)

# Keep the parent's full Qwen provisioning first. Only after it completes do
# the Eros and uncensored-Qwen add-ons install, then the original launcher runs.
post = '        setup(boot)\n'
if s.count(post) != 1:
    raise SystemExit('Base bootstrap setup(boot) point changed; refusing unsafe patch.')
post_insert = '''        setup(boot)
        # Add-on installation is deliberately non-fatal to the base Qwen
        # profile. A failed optional model/node download must not prevent the
        # original ComfyUI launcher or the Jupyter/File Browser sidecars from
        # starting. Full stderr/stdout is captured by install-extras.sh.
        extras_env = os.environ.copy()
        extras_env.setdefault("DATA_DIR", str(config.data_dir))
        extras_result = subprocess.run(
            ["/bin/bash", "/opt/runpod-extended/install-extras.sh"],
            env=extras_env, check=False,
        )
        if extras_result.returncode:
            print(
                "WARNING: Qwen/Eros Max add-on setup returned "
                f"{extras_result.returncode}. Continuing with the original "
                "Qwen profile. Inspect "
                f"{config.data_dir}/runpod-boot/qwen-erosmax-install.log "
                "for the exact failed step."
            )
'''
s = s.replace(post, post_insert, 1)
p.write_text(s)
print('Installed persistent-volume and model-extension hooks; original parent launcher preserved.')
