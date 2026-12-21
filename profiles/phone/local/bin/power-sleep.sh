#!/bin/sh
# Явный переход в сон (SUPER+Tab / мобильный профиль).
# Кнопка Power обрабатывается отдельно сервисом powerkey.service
# (~/.local/bin/powerkey-daemon.py), поэтому здесь никаких проверок не нужно.
exec systemctl suspend
