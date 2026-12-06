import os
import sys


def _fatal(message: str) -> None:
    try:
        if sys.platform == "win32":
            import ctypes
            ctypes.windll.user32.MessageBoxW(0, message, "RuneCast", 0x10)
    except Exception:
        pass
    print(message, file=sys.stderr)


if __name__ == "__main__":
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    try:
        from runecast.app import main
    except Exception as exc:  # noqa: BLE001
        _fatal(
            "RuneCast не смог запуститься.\n\n"
            f"{exc}\n\n"
            "Скорее всего, не установлены зависимости.\n"
            "Запустите install.bat (нужен Python 3.11+)."
        )
        raise
    raise SystemExit(main())
