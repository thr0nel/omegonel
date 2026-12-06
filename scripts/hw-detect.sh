#!/usr/bin/env bash
# ============================================================================
#  hw-detect.sh — профиль железа для установщика и команды `omegonel`
# ============================================================================
#  Скрипт можно подключать (source) — при этом он только объявляет функции и
#  ничего не печатает. При прямом запуске показывает профиль:
#
#      ./scripts/hw-detect.sh              # человекочитаемо
#      ./scripts/hw-detect.sh --summary    # то же
#      ./scripts/hw-detect.sh --json       # JSON для скриптов
#      ./scripts/hw-detect.sh --shell      # переменные HW_* для eval
#
#  Поддерживаются десктопы и ноутбуки: AMD / Intel / NVIDIA, гибридная
#  графика, встроенная панель eDP, внешние мониторы, ASUS ROG/TUF/Zephyrus,
#  подсветка клавиатуры, батарея, platform_profile и PWM-вентиляторы.
# ============================================================================

_hw_read() {
    local file="$1"
    [[ -r "$file" ]] || return 0
    cat "$file" 2>/dev/null | tr -d '\r\n' || true
}

_hw_dmi() {
    _hw_read "/sys/class/dmi/id/$1"
}

_hw_exists() {
    [[ -e "$1" ]]
}

# ---------------------------------------------------------------------------
#  Форм-фактор и производитель
# ---------------------------------------------------------------------------
hw_chassis_type() {
    _hw_dmi chassis_type
}

hw_form_factor() {
    local type model vendor
    type="$(hw_chassis_type)"
    case "$type" in
        8|9|10|14|30|31|32) printf 'laptop\n'; return 0 ;;
        3|4|5|6|7|15|16|17|23|24) printf 'desktop\n'; return 0 ;;
    esac

    # Нет DMI chassis_type (или значение 1/2) — смотрим батарею и название.
    if compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then
        printf 'laptop\n'
        return 0
    fi
    model="$(_hw_dmi product_name) $(_hw_dmi board_name)"
    case "$model" in
        *[Nn]ote*|*[Ll]aptop*|*[Pp]ortable*|*[Uu]ltrabook*|*[Zz]enbook*|*[Vv]ivobook*|*[Rr]og*|*[Tt]uf*|*[Tt]hink[Pp]ad*|*[Ii]dea[Pp]ad*|*[Ss]wift*|*[Nn]itro*|*[Pp]redator*|*[Ss]pectre*|*[Pp]avilion*|*[Bb]ook*)
            printf 'laptop\n'
            return 0
            ;;
    esac
    if [[ -d /sys/class/power_supply ]] && compgen -G "/sys/class/power_supply/BAT*" >/dev/null; then
        printf 'laptop\n'
        return 0
    fi
    printf 'desktop\n'
}

hw_is_laptop() {
    [[ "$(hw_form_factor)" == laptop ]]
}

hw_vendor() {
    local v b
    v="$(_hw_dmi sys_vendor)"
    b="$(_hw_dmi board_vendor)"
    case "$v$b" in
        *ASUSTeK*|*ASUS*|*ASUSTeK*) printf 'asus\n' ;;
        *LENOVO*)                  printf 'lenovo\n' ;;
        *Dell*|*DELL*)             printf 'dell\n' ;;
        *Hewlett*|*HP*)            printf 'hp\n' ;;
        *Acer*|*ACER*)             printf 'acer\n' ;;
        *Micro-Star*|*MSI*)        printf 'msi\n' ;;
        *Gigabyte*|*AORUS*)        printf 'gigabyte\n' ;;
        *TUXEDO*|*Schenker*)       printf 'tuxedo\n' ;;
        *Framework*)               printf 'framework\n' ;;
        *Apple*)                   printf 'apple\n' ;;
        *HUAWEI*)                  printf 'huawei\n' ;;
        *Samsung*)                 printf 'samsung\n' ;;
        *Xiaomi*)                  printf 'xiaomi\n' ;;
        *)                         printf 'other\n' ;;
    esac
}

hw_is_asus() {
    [[ "$(hw_vendor)" == asus ]]
}

hw_model() {
    local name version
    name="$(_hw_dmi product_name)"
    version="$(_hw_dmi product_version)"
    if [[ -n "$version" && "$version" != "$name" ]]; then
        printf '%s (%s)\n' "${name:-unknown}" "$version"
    else
        printf '%s\n' "${name:-unknown}"
    fi
}

hw_cpu_vendor() {
    local vendor
    vendor="$(sed -n 's/^vendor_id[[:space:]]*:[[:space:]]*//p' /proc/cpuinfo 2>/dev/null | head -n1)"
    case "$vendor" in
        GenuineIntel) printf 'intel\n' ;;
        AuthenticAMD) printf 'amd\n' ;;
        *)
            case "$(uname -m 2>/dev/null)" in
                aarch64|arm64) printf 'arm\n' ;;
                *) printf 'other\n' ;;
            esac
            ;;
    esac
}

# ---------------------------------------------------------------------------
#  GPU: все карты, а не только первая
# ---------------------------------------------------------------------------
_hw_pci_norm() {
    local pci="$1"
    # sysfs отдаёт 0000:01:00.0, lspci — 01:00.0. Приводим к одному виду.
    case "$pci" in
        *:*:*) pci="${pci#*:}" ;;
    esac
    printf '%s\n' "$pci"
}

# Формат строки: vendor|driver|name|pci
hw_gpu_records() {
    local card driver pci name vendor seen=""
    for card in /sys/class/drm/card[0-9]*/device; do
        [[ -e "$card/uevent" ]] || continue
        driver="$(sed -n 's/^DRIVER=//p' "$card/uevent" 2>/dev/null | head -n1)"
        case "$driver" in
            amdgpu|radeon) vendor=amd ;;
            nvidia|nouveau) vendor=nvidia ;;
            i915|xe) vendor=intel ;;
            *) continue ;;
        esac
        pci="$(basename "$(readlink -f "$card" 2>/dev/null || printf '%s' "$card")")"
        pci="$(_hw_pci_norm "$pci")"
        name="$(lspci -s "$pci" 2>/dev/null | sed 's/.*: //')"
        [[ -n "$name" ]] || name="$driver"
        case " $seen " in *" $pci "*) continue ;; esac
        seen="$seen $pci"
        printf '%s|%s|%s|%s\n' "$vendor" "$driver" "$name" "$pci"
    done

    # Всегда дополняем lspci: dGPU в гибридном ноутбуке может быть выключен
    # и не иметь DRM-карты, но физически присутствовать в системе.
    local line pci2
    while IFS= read -r line; do
        case "$line" in
            *VGA*|*3D*|*Display*) ;;
            *) continue ;;
        esac
        pci2="$(printf '%s\n' "$line" | awk '{print $1}')"
        pci2="$(_hw_pci_norm "$pci2")"
        case " $seen " in *" $pci2 "*) continue ;; esac
        seen="$seen $pci2"
        vendor=unknown
        case "$line" in
            *NVIDIA*) vendor=nvidia ;;
            *AMD*|*ATI*) vendor=amd ;;
            *Intel*) vendor=intel ;;
        esac
        printf '%s|lspci|%s|%s\n' "$vendor" "$(printf '%s\n' "$line" | sed 's/.*: //')" "$pci2"
    done < <(lspci 2>/dev/null || true)
}

hw_gpu_vendors_all() {
    hw_gpu_records 2>/dev/null | cut -d'|' -f1 | awk 'NF && !seen[$0]++'
}

hw_gpu_primary_vendor() {
    local vendor
    vendor="$(hw_gpu_records 2>/dev/null | head -n1 | cut -d'|' -f1)"
    printf '%s\n' "${vendor:-unknown}"
}

hw_gpu_has() {
    hw_gpu_vendors_all 2>/dev/null | grep -qx "$1"
}

hw_hybrid() {
    local count
    count="$(hw_gpu_vendors_all 2>/dev/null | wc -l | tr -d ' ')"
    (( count > 1 ))
}

hw_gpu_summary() {
    local vendor driver name pci first=1
    while IFS='|' read -r vendor driver name pci; do
        [[ -n "$vendor" ]] || continue
        if (( first )); then first=0; else printf '; '; fi
        printf '%s (%s)' "$name" "$vendor"
    done < <(hw_gpu_records 2>/dev/null)
}

# NVIDIA Turing (RTX 20xx / GTX 16xx) и новее поддерживают открытый модуль.
# Старым картам нужен проприетарный nvidia-dkms.
hw_nvidia_open_supported() {
    local id found=0
    while IFS= read -r id; do
        [[ -n "$id" ]] || continue
        found=1
        if (( 16#$id >= 16#1e00 )); then
            printf 'yes\n'
            return 0
        fi
    done < <(lspci -n 2>/dev/null | awk '
        {
            for (i = 1; i <= NF; i++) {
                if ($i ~ /^10de:/) {
                    split($i, a, ":")
                    print a[2]
                }
            }
        }')
    if (( found )); then
        printf 'no\n'
    else
        # Не смогли определить — для нового железа открытый модуль безопаснее.
        printf 'yes\n'
    fi
}

hw_nvidia_package() {
    if [[ "$(hw_nvidia_open_supported)" == yes ]]; then
        printf 'nvidia-open-dkms\n'
    else
        printf 'nvidia-dkms\n'
    fi
}

# ---------------------------------------------------------------------------
#  Подсветка: панель, клавиатура
# ---------------------------------------------------------------------------
hw_backlights() {
    local d
    for d in /sys/class/backlight/*; do
        [[ -e "$d" ]] || continue
        basename "$d"
    done
}

hw_backlight() {
    local want d base
    # Приоритет: реальная панель GPU/платформы, а не acpi_video-обёртка.
    for want in amdgpu_bl intel_backlight nvidia_ radeon_bl asus_ dell_ gmux_backlight; do
        for d in /sys/class/backlight/${want}*; do
            [[ -e "$d" ]] || continue
            base="$(basename "$d")"
            case "${base,,}" in
                *screenpad*|*keyboard*|*kbd*) continue ;;
            esac
            printf '%s\n' "$base"
            return 0
        done
    done
    for d in /sys/class/backlight/*; do
        [[ -e "$d" ]] || continue
        base="$(basename "$d")"
        case "${base,,}" in
            *screenpad*|*keyboard*|*kbd*) continue ;;
        esac
        printf '%s\n' "$base"
        return 0
    done
    # acpi_video — только как последний вариант.
    for d in /sys/class/backlight/acpi_video*; do
        [[ -e "$d" ]] || continue
        basename "$d"
        return 0
    done
}

hw_kbd_backlights() {
    local d
    for d in /sys/class/leds/*; do
        [[ -e "$d" ]] || continue
        case "$(basename "$d")" in
            *kbd_backlight*|*keyboard_backlight*|*kbd*backlight*) basename "$d" ;;
        esac
    done
}

hw_kbd_backlight() {
    local preferred
    for preferred in 'asus::kbd_backlight' 'asus::kbd_backlight2' 'platform::kbd_backlight' 'smc::kbd_backlight' 'dell::kbd_backlight' 'hp::kbd_backlight' 'lenovo::kbd_backlight'; do
        [[ -e "/sys/class/leds/$preferred" ]] && { printf '%s\n' "$preferred"; return 0; }
    done
    hw_kbd_backlights | head -n1
}

# ---------------------------------------------------------------------------
#  Батарея, профили питания, Bluetooth, сеть
# ---------------------------------------------------------------------------
hw_batteries() {
    local d
    for d in /sys/class/power_supply/BAT*; do
        [[ -e "$d" ]] || continue
        basename "$d"
    done
}

hw_battery_capacity() {
    local bat="$1" cap
    [[ -n "$bat" ]] || bat="$(hw_batteries | head -n1)"
    [[ -n "$bat" ]] || return 1
    cap="$(_hw_read "/sys/class/power_supply/$bat/capacity")"
    [[ "$cap" =~ ^[0-9]+$ ]] || return 1
    printf '%s\n' "$cap"
}

hw_platform_profile() {
    if [[ -r /sys/firmware/acpi/platform_profile ]]; then
        _hw_read /sys/firmware/acpi/platform_profile
    fi
}

hw_platform_profile_choices() {
    if [[ -r /sys/firmware/acpi/platform_profile_choices ]]; then
        _hw_read /sys/firmware/acpi/platform_profile_choices
    fi
}

hw_has_bluetooth() {
    compgen -G "/sys/class/bluetooth/*" >/dev/null 2>&1 && return 0
    if command -v lsusb >/dev/null 2>&1; then
        lsusb 2>/dev/null | grep -qiE 'bluetooth|wireless.*radio' && return 0
    fi
    return 1
}

# Пакеты прошивок для Wi-Fi/Ethernet/Bluetooth по PCI/USB-вендорам.
hw_network_firmware_pkgs() {
    local ids="" out=""
    if command -v lspci >/dev/null 2>&1; then
        ids+="$(lspci -nn 2>/dev/null | grep -iE 'network controller|ethernet controller|wireless' || true)"
    fi
    if command -v lsusb >/dev/null 2>&1; then
        ids+="$(lsusb 2>/dev/null | grep -iE 'wireless|bluetooth|wifi|wlan' || true)"
    fi

    case "$ids" in *8086*|*Intel*) out+=" linux-firmware-intel" ;; esac
    case "$ids" in *10ec*|*Realtek*) out+=" linux-firmware-realtek" ;; esac
    case "$ids" in *168c*|*Atheros*|*Qualcomm*) out+=" linux-firmware-atheros" ;; esac
    case "$ids" in *14e4*|*Broadcom*) out+=" linux-firmware-broadcom" ;; esac
    case "$ids" in *14c3*|*MediaTek*) out+=" linux-firmware-mediatek" ;; esac

    # shellcheck disable=SC2086
    printf '%s\n' $out | awk 'NF && !seen[$0]++'
}

hw_pwm_count() {
    local hw pwm count=0
    for hw in /sys/class/hwmon/hwmon*; do
        [[ -d "$hw" ]] || continue
        case "$(_hw_read "$hw/name")" in
            amdgpu|nvidia|nouveau|radeon|i915|xe|acpi_video*|*backlight*) continue ;;
        esac
        for pwm in "$hw"/pwm[0-9]*; do
            [[ -e "$pwm" ]] && count=$((count + 1))
        done
    done
    printf '%s\n' "$count"
}

hw_has_i2c_dev() {
    [[ -d /sys/class/i2c-dev ]] || lsmod 2>/dev/null | grep -q '^i2c_dev'
}

# ---------------------------------------------------------------------------
#  Итоговый профиль
# ---------------------------------------------------------------------------
_hw_json_escape() {
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//$'\n'/\\n}"
    s="${s//$'\r'/}"
    s="${s//$'\t'/\\t}"
    printf '%s' "$s"
}

_hw_json_array() {
    local first=1 item
    printf '['
    for item in "$@"; do
        (( first )) || printf ','
        printf '"%s"' "$(_hw_json_escape "$item")"
        first=0
    done
    printf ']'
}

hw_json() {
    local form vendor model cpu asus hybrid primary profile backlight
    local -a gpu_vendors gpus backlights kbd batteries network_fw
    form="$(hw_form_factor)"
    vendor="$(hw_vendor)"
    model="$(hw_model)"
    cpu="$(hw_cpu_vendor)"
    asus="false"; if hw_is_asus; then asus="true"; fi
    hybrid="false"; if hw_hybrid; then hybrid="true"; fi
    primary="$(hw_gpu_primary_vendor)"
    profile="$(hw_platform_profile)"
    backlight="$(hw_backlight)"

    mapfile -t gpu_vendors < <(hw_gpu_vendors_all 2>/dev/null || true)
    mapfile -t gpus < <(hw_gpu_records 2>/dev/null | awk -F'|' 'NF {print $1" "$2": "$3" ("$4")"}')
    mapfile -t backlights < <(hw_backlights 2>/dev/null || true)
    mapfile -t kbd < <(hw_kbd_backlights 2>/dev/null || true)
    mapfile -t batteries < <(hw_batteries 2>/dev/null || true)
    mapfile -t network_fw < <(hw_network_firmware_pkgs 2>/dev/null || true)

    printf '{'
    printf '"form_factor":"%s",' "$(_hw_json_escape "$form")"
    printf '"vendor":"%s",' "$(_hw_json_escape "$vendor")"
    printf '"model":"%s",' "$(_hw_json_escape "$model")"
    printf '"cpu_vendor":"%s",' "$(_hw_json_escape "$cpu")"
    printf '"asus":%s,' "$asus"
    printf '"laptop":%s,' "$([[ "$form" == laptop ]] && echo true || echo false)"
    printf '"hybrid":%s,' "$hybrid"
    printf '"gpu_primary":"%s",' "$(_hw_json_escape "$primary")"
    printf '"gpu_vendors":%s,' "$(_hw_json_array "${gpu_vendors[@]}")"
    printf '"gpus":%s,' "$(_hw_json_array "${gpus[@]}")"
    printf '"backlight":"%s",' "$(_hw_json_escape "$backlight")"
    printf '"backlights":%s,' "$(_hw_json_array "${backlights[@]}")"
    printf '"kbd_backlights":%s,' "$(_hw_json_array "${kbd[@]}")"
    printf '"batteries":%s,' "$(_hw_json_array "${batteries[@]}")"
    printf '"platform_profile":"%s",' "$(_hw_json_escape "$profile")"
    printf '"bluetooth":%s,' "$(hw_has_bluetooth && echo true || echo false)"
    printf '"network_firmware":%s,' "$(_hw_json_array "${network_fw[@]}")"
    printf '"fans":%s' "$(hw_pwm_count)"
    printf '}\n'
}

hw_shell() {
    local vendors backlights kbd batteries fw
    vendors="$(hw_gpu_vendors_all 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')"
    backlights="$(hw_backlights 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')"
    kbd="$(hw_kbd_backlights 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')"
    batteries="$(hw_batteries 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')"
    fw="$(hw_network_firmware_pkgs 2>/dev/null | tr '\n' ' ' | sed 's/ *$//')"
    printf 'HW_FORM_FACTOR=%q\n' "$(hw_form_factor)"
    printf 'HW_VENDOR=%q\n' "$(hw_vendor)"
    printf 'HW_MODEL=%q\n' "$(hw_model)"
    printf 'HW_CPU_VENDOR=%q\n' "$(hw_cpu_vendor)"
    printf 'HW_IS_ASUS=%q\n' "$(hw_is_asus && echo 1 || echo 0)"
    printf 'HW_IS_LAPTOP=%q\n' "$(hw_is_laptop && echo 1 || echo 0)"
    printf 'HW_HYBRID=%q\n' "$(hw_hybrid && echo 1 || echo 0)"
    printf 'HW_GPU_PRIMARY=%q\n' "$(hw_gpu_primary_vendor)"
    printf 'HW_GPU_VENDORS=%q\n' "$vendors"
    printf 'HW_BACKLIGHT=%q\n' "$(hw_backlight)"
    printf 'HW_BACKLIGHTS=%q\n' "$backlights"
    printf 'HW_KBD_BACKLIGHTS=%q\n' "$kbd"
    printf 'HW_BATTERIES=%q\n' "$batteries"
    printf 'HW_BLUETOOTH=%q\n' "$(hw_has_bluetooth && echo 1 || echo 0)"
    printf 'HW_PLATFORM_PROFILE=%q\n' "$(hw_platform_profile)"
    printf 'HW_NETWORK_FIRMWARE=%q\n' "$fw"
    printf 'HW_FANS=%q\n' "$(hw_pwm_count)"
}

hw_summary() {
    local gpu vendor driver name pci first=1
    local profile profile_choices kbd batteries netfw

    printf '\n  Железо\n'
    printf '  %-16s %s\n' "Форм-фактор" "$(hw_form_factor)"
    printf '  %-16s %s\n' "Производитель" "$(hw_vendor)"
    printf '  %-16s %s\n' "Модель" "$(hw_model)"
    printf '  %-16s %s\n' "CPU" "$(hw_cpu_vendor)"
    printf '  %-16s ' "GPU"
    while IFS='|' read -r vendor driver name pci; do
        [[ -n "$vendor" ]] || continue
        if (( first )); then first=0; else printf '\n  %-16s ' ""; fi
        printf '%s [%s/%s]' "$name" "$vendor" "$driver"
    done < <(hw_gpu_records 2>/dev/null)
    (( first )) && printf 'не найдено'
    printf '\n'
    printf '  %-16s %s\n' "Гибридная" "$(hw_hybrid && echo да || echo нет)"
    printf '  %-16s %s\n' "Подсветка" "$(hw_backlight || echo нет)"
    printf '  %-16s %s\n' "Клавиатура" "$(hw_kbd_backlights | tr '\n' ' ' | sed 's/ *$//' || true)"
    printf '  %-16s %s\n' "Батареи" "$(hw_batteries | tr '\n' ' ' | sed 's/ *$//' || true)"
    profile="$(hw_platform_profile)"
    profile_choices="$(hw_platform_profile_choices)"
    if [[ -n "$profile" ]]; then
        printf '  %-16s %s (%s)\n' "Профиль" "${profile:-—}" "${profile_choices:-?}"
    fi
    printf '  %-16s %s\n' "Bluetooth" "$(hw_has_bluetooth && echo да || echo нет)"
    printf '  %-16s %s\n' "PWM-каналы" "$(hw_pwm_count)"
    netfw="$(hw_network_firmware_pkgs | tr '\n' ' ' | sed 's/ *$//')"
    [[ -n "$netfw" ]] && printf '  %-16s %s\n' "Прошивки Wi-Fi" "$netfw"
    if hw_gpu_has nvidia; then
        if [[ "$(hw_nvidia_open_supported)" == yes ]]; then
            printf '  %-16s %s\n' "NVIDIA модуль" "nvidia-open-dkms"
        else
            printf '  %-16s %s\n' "NVIDIA модуль" "nvidia-dkms (старая карта)"
        fi
    fi
    printf '\n'
}

hw_main() {
    case "${1:---summary}" in
        --summary|summary|"") hw_summary ;;
        --json|json)          hw_json ;;
        --shell|shell)        hw_shell ;;
        -h|--help)
            sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
            ;;
        *)
            printf 'hw-detect: неизвестный аргумент: %s\n' "$1" >&2
            printf 'Использование: %s [--summary|--json|--shell]\n' "$0" >&2
            exit 2
            ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    hw_main "$@"
fi
