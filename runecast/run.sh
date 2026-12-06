#!/usr/bin/env bash
# Start RuneCast from this checkout.
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ ! -x "$DIR/.venv/bin/python" ]; then
    echo "RuneCast ещё не установлен. Запустите ./install.sh" >&2
    exit 1
fi
exec "$DIR/.venv/bin/python" "$DIR/run.py" "$@"
