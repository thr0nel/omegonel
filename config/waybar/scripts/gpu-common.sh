#!/usr/bin/env bash
# ============================================================================
#  gpu-common.sh — общие функции определения GPU для Waybar и утилит
# ============================================================================
#  Поддерживает AMD (amdgpu), NVIDIA (nvidia-smi) и Intel (nvtop/ sysfs).
#  Подключать: . "$(dirname "$0")/gpu-common.sh"
# ============================================================================

# Число из произвольной строки nvidia-smi/nvtop (иногда с дробью).
_gpu_num() {
    awk -v v="$1" 'BEGIN {
        if (v == "") exit 1
        printf "%d\n", v
    }' 2>/dev/null
}

# Первая дискретная/интегрированная видеокарта в sysfs.
gpu_card_dir() {
    local card
    for card in /sys/class/drm/card[0-9]*/device; do
        [[ -e "$card/uevent" ]] || continue
        # Пропускаем виртуальные (virtio) и не-GPU устройства.
        if grep -qE '^DRIVER=(amdgpu|nvidia|i915|xe|radeon)$' "$card/uevent" 2>/dev/null; then
            printf '%s\n' "$card"
            return 0
        fi
    done
    return 1
}

gpu_vendor() {
    local card driver
    card="$(gpu_card_dir 2>/dev/null || true)"
    if [[ -n "$card" ]]; then
        driver="$(sed -n 's/^DRIVER=//p' "$card/uevent" 2>/dev/null | head -n1)"
        case "$driver" in
            amdgpu|radeon) echo amd; return 0 ;;
            nvidia) echo nvidia; return 0 ;;
            i915|xe) echo intel; return 0 ;;
        esac
    fi
    if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
        echo nvidia
        return 0
    fi
    if lspci 2>/dev/null | grep -qiE 'VGA.*(AMD|ATI)|3D.*(AMD|ATI)'; then
        echo amd
        return 0
    fi
    if lspci 2>/dev/null | grep -qiE 'VGA.*Intel|3D.*Intel'; then
        echo intel
        return 0
    fi
    echo unknown
}

gpu_name() {
    local name
    name="$(lspci 2>/dev/null | grep -E 'VGA compatible controller|3D controller' | head -n1 | sed 's/.*: //')"
    printf '%s\n' "${name:-GPU}"
}

# Загрузка GPU в процентах (0..100).
gpu_busy() {
    local card val
    card="$(gpu_card_dir 2>/dev/null || true)"
    if [[ -n "$card" && -r "$card/gpu_busy_percent" ]]; then
        val="$(cat "$card/gpu_busy_percent" 2>/dev/null || true)"
        if [[ "$val" =~ ^[0-9]+$ ]]; then
            printf '%s\n' "$val"
            return 0
        fi
    fi
    if command -v nvidia-smi >/dev/null 2>&1; then
        val="$(timeout 2 nvidia-smi --query-gpu=utilization.gpu \
            --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -d ' ')"
        if [[ -n "$val" ]]; then
            _gpu_num "$val"
            return 0
        fi
    fi
    if command -v nvtop >/dev/null 2>&1; then
        val="$(timeout 2 nvtop -s 2>/dev/null \
            | jq -r '.[0].gpu_util // empty' 2>/dev/null)"
        if [[ -n "$val" ]]; then
            _gpu_num "$val"
            return 0
        fi
    fi
    return 1
}

# Привести значение hwmon к градусам: AMD/Intel отдают миллиградусы
# (62000), NVIDIA — уже градусы, иногда с дробью (62.31).
_gpu_temp_to_c() {
    awk -v t="$1" 'BEGIN {
        if (t == "") exit 1
        if (t > 1000) t = t / 1000
        printf "%d\n", t
    }' 2>/dev/null
}

# Температура GPU в градусах Цельсия.
gpu_temp() {
    local card hw t val
    card="$(gpu_card_dir 2>/dev/null || true)"
    if [[ -n "$card" ]]; then
        for hw in "$card"/hwmon/hwmon*; do
            [[ -r "$hw/temp1_input" ]] || continue
            t="$(cat "$hw/temp1_input" 2>/dev/null || true)"
            if [[ "$t" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
                _gpu_temp_to_c "$t"
                return 0
            fi
        done
    fi
    if command -v nvidia-smi >/dev/null 2>&1; then
        val="$(timeout 2 nvidia-smi --query-gpu=temperature.gpu \
            --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -d ' ')"
        if [[ -n "$val" ]]; then
            _gpu_temp_to_c "$val"
            return 0
        fi
    fi
    return 1
}

# Использованная/общая видеопамять в MiB: "used total".
gpu_mem() {
    local card used total
    card="$(gpu_card_dir 2>/dev/null || true)"
    if [[ -n "$card" && -r "$card/mem_info_vram_used" && -r "$card/mem_info_vram_total" ]]; then
        used="$(cat "$card/mem_info_vram_used" 2>/dev/null || echo 0)"
        total="$(cat "$card/mem_info_vram_total" 2>/dev/null || echo 0)"
        if [[ "$total" =~ ^[0-9]+$ && "$total" -gt 0 ]]; then
            printf '%s %s\n' "$((used / 1024 / 1024))" "$((total / 1024 / 1024))"
            return 0
        fi
    fi
    if command -v nvidia-smi >/dev/null 2>&1; then
        used="$(timeout 2 nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -d ' ')"
        total="$(timeout 2 nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -d ' ')"
        if [[ -n "$used" && -n "$total" ]]; then
            used="$(_gpu_num "$used")"
            total="$(_gpu_num "$total")"
            printf '%s %s\n' "$used" "$total"
            return 0
        fi
    fi
    return 1
}
