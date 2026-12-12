"""Head tracking toggle for the DMS status notifier tray."""

import signal
import subprocess
import sys

from PyQt6.QtCore import QPoint, QProcess, QTimer, Qt
from PyQt6.QtGui import QColor, QIcon, QPainter, QPixmap, QPolygon
from PyQt6.QtWidgets import QApplication, QMenu, QSystemTrayIcon


CONTROL = "@control@"
LABELS = {
    "off": ("Off", "#8a8a8a"),
    "starting": ("Starting", "#58a6ff"),
    "stopping": ("Stopping", "#8a8a8a"),
    "tracking": ("Tracking", "#3fb950"),
    "waiting": ("Waiting for a face", "#d29922"),
    "dictating": ("Focus paused for dictation", "#d29922"),
    "paused": ("Paused", "#d29922"),
}


def icon(color):
    pixmap = QPixmap(48, 48)
    pixmap.fill(Qt.GlobalColor.transparent)
    painter = QPainter(pixmap)
    painter.setRenderHint(QPainter.RenderHint.Antialiasing)
    painter.setPen(Qt.PenStyle.NoPen)
    painter.setBrush(QColor(color))
    painter.drawRoundedRect(4, 12, 27, 24, 4, 4)
    painter.drawPolygon(QPolygon([QPoint(30, 20), QPoint(43, 13), QPoint(43, 35), QPoint(30, 28)]))
    painter.end()
    return QIcon(pixmap)


class HeadTrackingTray:
    def __init__(self):
        self.state = None
        self.tray = QSystemTrayIcon()
        self.menu = QMenu()
        self.label = self.menu.addAction("")
        self.label.setEnabled(False)
        self.toggle = self.menu.addAction("", lambda: self.run("toggle"))
        self.menu.addAction("Recalibrate", lambda: self.run("calibrate"))
        self.tray.setContextMenu(self.menu)
        self.tray.activated.connect(self.clicked)
        self.timer = QTimer()
        self.timer.timeout.connect(self.refresh)
        self.timer.start(1000)
        self.refresh()
        self.tray.show()

    def run(self, action):
        QProcess.startDetached(CONTROL, [action])
        QTimer.singleShot(150, self.refresh)

    def clicked(self, reason):
        if reason == QSystemTrayIcon.ActivationReason.Trigger:
            self.run("toggle")

    def refresh(self):
        try:
            status = subprocess.check_output([CONTROL, "status"], text=True, timeout=1).strip()
        except (OSError, subprocess.SubprocessError):
            status = "paused: Status unavailable"
        if status == self.state:
            return
        self.state = status
        state, _, reason = status.partition(": ")
        title, color = LABELS.get(state, LABELS["off"])
        label = f"Head tracking · {title}"
        if reason:
            label += f" · {reason}"
        self.tray.setIcon(icon(color))
        self.tray.setToolTip(label)
        self.label.setText(label)
        self.toggle.setText("Turn off" if state in ("starting", "tracking", "waiting", "dictating") else "Turn on")


def main():
    app = QApplication(sys.argv)
    app.setApplicationName("Head tracking")
    app.setQuitOnLastWindowClosed(False)
    signal.signal(signal.SIGTERM, signal.SIG_DFL)
    tray = HeadTrackingTray()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
