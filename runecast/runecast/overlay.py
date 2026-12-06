"""Full-screen, click-through drawing overlay and the result toast."""

from __future__ import annotations

import time
from math import hypot

from PySide6.QtCore import QPoint, QRect, QRectF, Qt, QTimer, Signal
from PySide6.QtGui import (
    QColor,
    QCursor,
    QFont,
    QFontMetrics,
    QGuiApplication,
    QPainter,
    QPixmap,
    QRadialGradient,
    QScreen,
)
from PySide6.QtWidgets import QWidget

from . import patterns, render, theme
from .config import AppConfig

_FLAGS = (
    Qt.Tool
    | Qt.FramelessWindowHint
    | Qt.WindowStaysOnTopHint
    | Qt.WindowTransparentForInput
    | Qt.WindowDoesNotAcceptFocus
    | Qt.NoDropShadowWindowHint
)

# Wayland/Linux: the overlay must accept pointer input (we have no global
# click-through hook there) and keyboard focus for Esc.
_INTERACTIVE_FLAGS = (
    Qt.Window
    | Qt.FramelessWindowHint
    | Qt.WindowStaysOnTopHint
    | Qt.NoDropShadowWindowHint
)


class OverlayWindow(QWidget):
    """The Hex-Casting-style drawing surface.

    The window never receives mouse input; the Windows hook feeds the global
    side-button state and the cursor is sampled here. That keeps the desktop
    fully interactive and lets the overlay stay click-through.
    """

    segment_added = Signal()

    def __init__(self, config: AppConfig, interactive: bool = False) -> None:
        super().__init__(None)
        self._interactive = interactive
        self.setWindowFlags(_INTERACTIVE_FLAGS if interactive else _FLAGS)
        self.setAttribute(Qt.WA_TranslucentBackground, True)
        if interactive:
            self.setMouseTracking(True)
            self.setFocusPolicy(Qt.StrongFocus)
        else:
            self.setAttribute(Qt.WA_ShowWithoutActivating, True)
            self.setAttribute(Qt.WA_TransparentForMouseEvents, True)
            self.setFocusPolicy(Qt.NoFocus)

        self._config = config
        self._timer = QTimer(self)
        self._timer.setInterval(16)
        self._timer.timeout.connect(self._tick)
        self._clock = time.monotonic()
        self._screen: QScreen | None = None
        self._screen_geo = QRect()
        self._local_rect = QRectF()
        self._hex = 64.0
        self._origin = (0.0, 0.0)
        self._builder: patterns.PatternBuilder | None = None
        self._cursor_local = QPoint(0, 0)
        self._button = 0
        self._result: str | None = None
        self._final_points: list[tuple[float, float]] = []
        self._final_vertices = 0
        self._used: set[tuple[int, int]] = set()
        self._result_at = 0.0
        self._shown_at = 0.0
        self._alpha = 0.0
        self._active = False
        self._last_dirs = 0
        self._cache: QPixmap | None = None
        self._cache_key: tuple[int, int, float, bool, float] | None = None

    # ------------------------------------------------------------------ api

    @property
    def is_active(self) -> bool:
        return self._active

    def apply_config(self, config: AppConfig) -> None:
        self._config = config
        self._cache_key = None

    def begin(self, screen: QScreen | None = None, button: int = 1,
              start_global: QPoint | None = None) -> bool:
        if self._active:
            # A finished rune may still be fading. Allow an immediate new draw
            # instead of making the user wait for the fade animation.
            if self._builder is not None:
                return False
            self.cancel()
        global_pos = start_global if start_global is not None else QCursor.pos()
        screen = screen or QGuiApplication.screenAt(global_pos) or QGuiApplication.primaryScreen()
        if screen is None:
            return False
        self._screen = screen
        self._screen_geo = screen.geometry()
        self._local_rect = QRectF(0, 0, self._screen_geo.width(), self._screen_geo.height())
        w = max(1.0, self._local_rect.width())
        h = max(1.0, self._local_rect.height())
        local = global_pos - self._screen_geo.topLeft()
        lx = render.clamp(float(local.x()), 0.0, w - 1.0)
        ly = render.clamp(float(local.y()), 0.0, h - 1.0)
        self._hex = render.hex_size_for(w, h, self._config.grid_density)
        self._origin = (w / 2.0, h / 2.0)
        self._cursor_local = QPoint(int(lx), int(ly))
        start = patterns.px_to_coord(lx, ly, self._hex, *self._origin)
        self._builder = patterns.PatternBuilder(start, self._hex, self._origin)
        self._button = button
        self._result = None
        self._final_points = []
        self._final_vertices = 0
        self._used = {start}
        self._active = True
        self._alpha = 0.0
        self._shown_at = time.monotonic()
        self._last_dirs = 0
        self._cache = None
        self._cache_key = None
        if self._interactive:
            self.winId()
            handle = self.windowHandle()
            if handle is not None:
                handle.setScreen(screen)
            self.setGeometry(self._screen_geo)
            self.showFullScreen()
            self.raise_()
            self.activateWindow()
            self.setFocus(Qt.ActiveWindowFocusReason)
        else:
            self.setGeometry(self._screen_geo)
            self.show()
            self.raise_()
        self._timer.start()
        self.update()
        return True

    def end_drawing(self) -> list[list[int]] | None:
        if not self._active or self._builder is None:
            return None
        if self._interactive:
            # The side-button release and the last mouse-move can race in the
            # Qt queue. Sample the pointer once more, but only if it is close
            # to the last event (QCursor can be stale under Wayland).
            local = QCursor.pos() - self._screen_geo.topLeft()
            if hypot(local.x() - self._cursor_local.x(),
                     local.y() - self._cursor_local.y()) <= self._hex * 3.0:
                self._feed_local(local.x(), local.y())
        else:
            self._sample_cursor()
        builder = self._builder
        if builder.empty:
            self.cancel()
            return None
        self._final_points = builder.screen_points()
        self._final_vertices = len(builder.coords)
        self._used = set(builder.coords)
        points = builder.normalized()
        self._builder = None
        self._result = "unresolved"
        self._result_at = time.monotonic()
        self._timer.start()
        self.update()
        return points

    def set_result(self, kind: str) -> None:
        """kind: 'ok' | 'error' (show the completed rune in result colours)."""
        if not self._active:
            return
        self._result = kind
        self._result_at = time.monotonic()
        self.update()

    def cancel(self) -> None:
        self._active = False
        self._builder = None
        self._timer.stop()
        self.hide()
        self._cache = None

    # ------------------------------------------------------------- internals

    def _feed_local(self, x: float, y: float) -> None:
        self._cursor_local = QPoint(int(x), int(y))
        if self._builder is None:
            return
        before = len(self._builder.dirs)
        changed = self._builder.feed(x, y)
        after = len(self._builder.dirs)
        if changed and after > before:
            self.segment_added.emit()
        self._used = set(self._builder.coords)
        self._last_dirs = after

    def _sample_cursor(self) -> None:
        if self._screen is None:
            return
        global_pos = QCursor.pos()
        local = global_pos - self._screen_geo.topLeft()
        self._feed_local(local.x(), local.y())

    def _tick(self) -> None:
        now = time.monotonic()
        if not self._active:
            self._timer.stop()
            return

        if self._builder is not None:
            if not self._interactive:
                self._sample_cursor()
            self._alpha = min(1.0, (now - self._shown_at) / 0.12)
        else:
            hold = 0.55
            fade = 0.38
            age = now - self._result_at
            if age <= hold:
                self._alpha = 1.0
            else:
                self._alpha = max(0.0, 1.0 - (age - hold) / fade)
            if self._alpha <= 0.0:
                self.cancel()
                return
        self.update()

    # On Linux/Wayland the overlay itself owns the pointer, so Qt delivers the
    # movement we need for the pattern.
    def mouseMoveEvent(self, event) -> None:  # noqa: N802
        if self._interactive and self._active:
            pos = event.position()
            self._feed_local(pos.x(), pos.y())
            self.update()
        event.accept()

    def enterEvent(self, event) -> None:  # noqa: N802
        if self._interactive and self._active:
            pos = event.position()
            self._cursor_local = QPoint(int(pos.x()), int(pos.y()))
            self.update()
        super().enterEvent(event)

    def mousePressEvent(self, event) -> None:  # noqa: N802
        if self._interactive and self._active and event.button() == Qt.RightButton:
            self.cancel()
            event.accept()
            return
        event.accept()

    def keyPressEvent(self, event) -> None:  # noqa: N802
        if self._interactive and self._active and event.key() == Qt.Key_Escape:
            self.cancel()
            event.accept()
            return
        super().keyPressEvent(event)

    def _ensure_cache(self) -> None:
        dpr = max(1.0, self.devicePixelRatioF())
        key = (self.width(), self.height(), self._hex, self._config.full_grid, dpr)
        if self._cache is not None and self._cache_key == key:
            return
        pm = QPixmap(int(self.width() * dpr), int(self.height() * dpr))
        pm.setDevicePixelRatio(dpr)
        pm.fill(Qt.transparent)
        p = QPainter(pm)
        p.setRenderHint(QPainter.Antialiasing, True)
        render.paint_veil(p, self._local_rect, None)
        render.paint_grid(
            p,
            self._local_rect,
            self._hex,
            self._origin,
            cursor=None,
            used=None,
            full_grid=self._config.full_grid,
            faint=1.0,
        )
        p.end()
        self._cache = pm
        self._cache_key = key

    def paintEvent(self, event) -> None:  # noqa: N802 (Qt naming)
        if not self._active:
            return
        self._ensure_cache()
        p = QPainter(self)
        p.setRenderHints(QPainter.Antialiasing | QPainter.SmoothPixmapTransform, True)
        p.setOpacity(render.clamp(self._alpha, 0.0, 1.0))
        if self._cache is not None:
            p.drawPixmap(0, 0, self._cache)

        # A local violet glow follows the cursor; the cached veil has a static one.
        halo = QRadialGradient(QPoint(self._cursor_local), self._hex * 4.2)
        halo.setColorAt(0.0, QColor(150, 95, 230, 20))
        halo.setColorAt(1.0, QColor(0, 0, 0, 0))
        p.fillRect(self.rect(), halo)

        cursor = None
        if self._builder is not None:
            cursor = self._cursor_local
        elif self._cursor_local is not None:
            cursor = self._cursor_local
        render.paint_grid(
            p,
            self._local_rect,
            self._hex,
            self._origin,
            cursor=cursor,
            used=self._used,
            full_grid=False,
            faint=1.0,
        )

        clock = time.monotonic() - self._clock
        if self._builder is not None:
            pts = self._builder.screen_points()
            local = (float(self._cursor_local.x()), float(self._cursor_local.y()))
            if hypot(local[0] - pts[-1][0], local[1] - pts[-1][1]) > 1.5:
                pts = [*pts, local]
            render.paint_rune(
                p, pts, self._hex, theme.WIP_TAIL, theme.WIP_HEAD,
                time=clock, alpha=1.0, wobble=1.0,
                node_count=len(self._builder.coords) if self._builder else 0,
            )
        elif self._final_points:
            tail, head = render.palette_for(self._result or "unresolved")
            render.paint_rune(
                p, self._final_points, self._hex, tail, head,
                time=clock, alpha=1.0, wobble=0.55,
                node_count=self._final_vertices,
            )
        p.end()


class ToastWindow(QWidget):
    """Small top-most notification under the overlay."""

    WIDTH = 470
    HEIGHT = 86

    def __init__(self) -> None:
        super().__init__(None)
        self.setWindowFlags(_FLAGS)
        self.setAttribute(Qt.WA_TranslucentBackground, True)
        self.setAttribute(Qt.WA_ShowWithoutActivating, True)
        self.setAttribute(Qt.WA_TransparentForMouseEvents, True)
        self.setFocusPolicy(Qt.NoFocus)
        self._title = ""
        self._subtitle = ""
        self._kind = "info"
        self._shown_at = 0.0
        self._duration = 2.2
        self._alpha = 1.0
        self._logo = render.make_logo(42)
        self._timer = QTimer(self)
        self._timer.setInterval(16)
        self._timer.timeout.connect(self._tick)

    def show_message(self, title: str, subtitle: str = "", kind: str = "info",
                     screen: QScreen | None = None, duration: float = 2.2) -> None:
        self._title = title
        self._subtitle = subtitle
        self._kind = kind
        self._duration = duration
        self._shown_at = time.monotonic()
        screen = screen or QGuiApplication.screenAt(QCursor.pos()) or QGuiApplication.primaryScreen()
        if screen is not None:
            geo = screen.geometry()
            self.resize(self.WIDTH, self.HEIGHT)
            x = geo.x() + (geo.width() - self.WIDTH) // 2
            y = geo.y() + geo.height() - self.HEIGHT - 72
            self.move(x, y)
        else:
            self.resize(self.WIDTH, self.HEIGHT)
        self.show()
        self.raise_()
        self._timer.start()
        self.update()

    def _tick(self) -> None:
        age = time.monotonic() - self._shown_at
        fade_in = 0.13
        fade_out = 0.32
        if age < fade_in:
            alpha = age / fade_in
        elif age < self._duration:
            alpha = 1.0
        else:
            alpha = max(0.0, 1.0 - (age - self._duration) / fade_out)
        if alpha <= 0.0:
            self._timer.stop()
            self.hide()
            return
        self._alpha = alpha
        self.update()

    def paintEvent(self, event) -> None:  # noqa: N802
        p = QPainter(self)
        p.setRenderHints(QPainter.Antialiasing, True)
        p.setOpacity(getattr(self, "_alpha", 1.0))
        accent = {"ok": theme.OK, "error": theme.DANGER}.get(self._kind, theme.ACCENT)
        panel = QRectF(0.5, 0.5, self.width() - 1, self.height() - 1)
        p.setPen(QColor(accent))
        p.setBrush(QColor(11, 8, 19, 242))
        p.drawRoundedRect(panel, 14, 14)

        # Accent sliver on the left.
        p.setPen(Qt.NoPen)
        p.setBrush(QColor(accent))
        p.drawRoundedRect(QRectF(1, 18, 3, self.height() - 36), 1.5, 1.5)

        p.drawPixmap(17, (self.height() - 42) // 2, self._logo)

        text_x = 74
        title_font = QFont(self.font())
        title_font.setPointSizeF(10.5)
        title_font.setWeight(QFont.Weight.DemiBold)
        p.setFont(title_font)
        p.setPen(QColor(theme.TEXT))
        fm = QFontMetrics(title_font)
        p.drawText(text_x, 33, fm.elidedText(self._title, Qt.ElideRight, self.width() - text_x - 20))

        if self._subtitle:
            sub_font = QFont(self.font())
            sub_font.setPointSizeF(8.7)
            p.setFont(sub_font)
            p.setPen(QColor(theme.MUTED))
            fm2 = QFontMetrics(sub_font)
            p.drawText(text_x, 54, fm2.elidedText(self._subtitle, Qt.ElideMiddle,
                                                  self.width() - text_x - 20))
        p.end()
