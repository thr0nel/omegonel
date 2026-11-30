#!/usr/bin/env bash
# Пересобирает packages/*.txt и system/* по текущей системе.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mkdir -p "$REPO/packages" "$REPO/system"

pacman -Qqe > "$REPO/packages/pacman-explicit.txt"
pacman -Qm  > "$REPO/packages/pacman-foreign.txt"
{ flatpak list --app --columns=application,version 2>/dev/null || true; } > "$REPO/packages/flatpak.txt"

cp /proc/cmdline "$REPO/system/kernel-cmdline.txt"
cp /etc/fstab "$REPO/system/fstab.txt"
{ echo '# /etc/default/grub'; cat /etc/default/grub 2>/dev/null || true; } > "$REPO/system/grub-default.txt"
systemctl list-unit-files --state=enabled --no-pager > "$REPO/system/systemd-enabled.txt" 2>/dev/null || true
systemctl --user list-unit-files --state=enabled --no-pager > "$REPO/system/systemd-user-enabled.txt" 2>/dev/null || true

{
  echo "# Система на момент снятия rice"
  echo
  echo "## ОС"
  sed 's/^/    /' /etc/os-release
  echo
  echo "## Железо"
  echo '```'
  echo "CPU: $(lscpu | sed -n 's/^Model name:[[:space:]]*//p' | head -n1)"
  echo "Ядра: $(nproc)"
  echo "RAM: $(free -h | awk '/^Mem:/{print $2}')"
  echo "GPU: $(lspci -nn | grep -iE 'vga|3d|display' | sed 's/^[0-9a-f:. ]*//')"
  for card in /sys/class/drm/card*/device; do
    [[ -e "$card/uevent" ]] || continue
    drv="$(sed -n 's/^DRIVER=//p' "$card/uevent" 2>/dev/null | head -n1)"
    [[ -n "$drv" ]] && echo "Драйвер GPU: $drv"
  done
  echo '```'
  echo
  echo "## GPU (OpenGL / Vulkan)"
  echo '```'
  glxinfo -B 2>/dev/null | grep -E 'OpenGL renderer|OpenGL version' || echo "glxinfo: n/a"
  vulkaninfo --summary 2>/dev/null | grep -E 'deviceName|driverName' | head -6 || true
  echo '```'
  echo
  echo "## Ядро"
  echo '```'
  uname -a
  echo '```'
  echo
  echo "## Версии"
  echo '```'
  echo "Hyprland: $(hyprctl version 2>/dev/null | head -n1 || echo n/a)"
  echo "Waybar:   $(waybar --version 2>/dev/null || echo n/a)"
  echo "Quickshell: $(quickshell --version 2>&1 | head -n1 || echo n/a)"
  echo "Python:   $(python3 --version 2>&1 || echo n/a)"
  echo '```'
  echo
  echo "## Мониторы (на момент снятия)"
  echo '```'
  hyprctl monitors -j 2>/dev/null | jq -r '.[] | "\(.name)  \(.width)x\(.height)@\(.refreshRate)  scale=\(.scale)  pos=\(.x),\(.y)"' 2>/dev/null || true
  echo '```'
  echo
  echo "## Рабочие столы"
  echo '```'
  hyprctl workspaces -j 2>/dev/null | jq -r '.[] | "ws \(.id) на \(.monitor), окон: \(.windows)"' 2>/dev/null || true
  echo '```'
} > "$REPO/system/system-info.md"

echo "Обновлено:"
echo "  $REPO/packages/"
echo "  $REPO/system/"
