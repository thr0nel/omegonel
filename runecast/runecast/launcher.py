"""Launching the program attached to a rune."""

from __future__ import annotations

import logging
import os
import subprocess
import sys
import webbrowser
from pathlib import Path

from .config import Rune, split_args

log = logging.getLogger(__name__)


def _expand(value: str) -> str:
    value = os.path.expandvars(os.path.expanduser(value.strip()))
    return value


def launch_rune(rune: Rune) -> None:
    """Launch the configured target. Raises RuntimeError with a readable message."""
    target = _expand(rune.target)
    if not target:
        raise RuntimeError("Не указана программа")

    args = [_expand(a) for a in split_args(rune.args)]
    workdir = _expand(rune.workdir) if rune.workdir.strip() else None
    if workdir and not Path(workdir).is_dir():
        workdir = None

    if target.lower().startswith(("http://", "https://", "mailto:")):
        if not webbrowser.open(target):
            raise RuntimeError("Не удалось открыть ссылку")
        return

    if sys.platform == "win32":
        if not args:
            # startfile gives the normal shell behaviour: exe, lnk, documents, URLs.
            try:
                os.startfile(target, cwd=workdir)  # type: ignore[attr-defined]
            except TypeError:
                os.startfile(target)  # type: ignore[attr-defined]
            except OSError as exc:
                raise RuntimeError(f"Не удалось запустить: {exc}") from exc
            return

    executable = target
    if sys.platform.startswith("linux"):
        path = Path(executable)
        if path.suffix.lower() == ".desktop":
            try:
                subprocess.Popen(["gio", "launch", executable], cwd=workdir,
                                 close_fds=True)
                return
            except OSError:
                pass
        if path.exists() and not os.access(executable, os.X_OK):
            try:
                subprocess.Popen(["xdg-open", executable], cwd=workdir,
                                 close_fds=True)
                return
            except OSError:
                pass
    if sys.platform == "win32" and not Path(executable).exists():
        # Let Windows resolve bare command names (notepad, calc, ...).
        pass
    try:
        subprocess.Popen(
            [executable, *args],
            cwd=workdir,
            close_fds=True,
            shell=False,
        )
    except OSError as exc:
        raise RuntimeError(f"Не удалось запустить: {exc}") from exc
