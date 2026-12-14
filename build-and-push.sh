#!/usr/bin/env bash
set -Eeuo pipefail
: "${IMAGE:?Set IMAGE, e.g. yourname/qwen-erosmax-runpod:latest}"
docker buildx build --pull --platform linux/amd64 -t "$IMAGE" --push .
