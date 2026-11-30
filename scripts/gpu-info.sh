#!/usr/bin/env bash
# Краткая информация о GPU для `omegonel gpu`.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMMON="${XDG_CONFIG_HOME:-$HOME/.config}/waybar/scripts/gpu-common.sh"
[[ -r "$COMMON" ]] || COMMON="$SCRIPT_DIR/../config/waybar/scripts/gpu-common.sh"
# shellcheck source=/dev/null
[[ -r "$COMMON" ]] && . "$COMMON"

vendor="$(gpu_vendor 2>/dev/null || echo unknown)"
name="$(gpu_name 2>/dev/null || echo GPU)"
busy="$(gpu_busy 2>/dev/null || echo '?')"
temp="$(gpu_temp 2>/dev/null || echo '?')"
mem="$(gpu_mem 2>/dev/null || true)"

echo "GPU:      $name"
echo "Драйвер:  $vendor"
echo "Загрузка: ${busy}%"
echo "Температура: ${temp}°C"
if [[ -n "$mem" ]]; then
    read -r used total <<<"$mem"
    echo "VRAM:     ${used} / ${total} MiB"
fi
echo

case "$vendor" in
    amd)
        echo "AMD: используется amdgpu + Mesa (RADV). Проверка:"
        echo "  glxinfo -B | grep -E 'Device|OpenGL renderer'"
        echo "  vulkaninfo --summary | grep -E 'GPU|driverName'"
        ;;
    nvidia)
        echo "NVIDIA: установлены nvidia-utils/nvidia-open-dkms."
        echo "  nvidia-smi"
        ;;
    intel)
        echo "Intel: проверьте mesa / intel-media-driver."
        ;;
    *)
        echo "Производитель не определён. Проверьте: lspci -nnk | grep -A3 -E 'VGA|3D'"
        ;;
esac

if command -v gpu-link >/dev/null 2>&1; then
    echo
    gpu-link || true
fi
