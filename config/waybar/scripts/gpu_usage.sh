#!/usr/bin/env bash
# Загрузка GPU в процентах для Waybar (AMD/NVIDIA/Intel).
# AMD читается из sysfs, NVIDIA — через nvidia-smi, остальные — через nvtop.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=gpu-common.sh
. "$SCRIPT_DIR/gpu-common.sh"
gpu_busy 2>/dev/null || echo 0
