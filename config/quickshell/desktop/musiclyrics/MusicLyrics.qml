// Компактная плашка субтитров в стиле таблеток Waybar.
//
// Вызов: Super + S  (см. ~/.config/hypr/hyprland.lua)
//   qs ipc -c desktop call lyrics toggle
//   qs ipc -c desktop call lyrics open
//   qs ipc -c desktop call lyrics hide
//   qs ipc -c desktop call lyrics refresh
//
// Высота 28 px, радиус 99, шрифт JetBrainsMono Nerd Font 12 px — как таблетки
// бара. Цвета берутся из Theme.qml рядом (генерируется waybar/scripts/theme.py
// из акцентов текущих обоев, та же пара, что у таблетки плеера Waybar).
//
// Трек — из MPRIS (Яндекс Музыка в Firefox). Текст — из LRCLIB. Если текста
// нет, включается live-распознавание слов (live_words.py + whisper.cpp):
// оно слушает monitor текущего аудиовыхода и показывает последнюю фразу.
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Wayland
import QtQuick

Scope {
    id: root

    Theme { id: theme }

    readonly property string home: Quickshell.env("HOME")
    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")
    readonly property string configDir: configHome + "/quickshell/desktop/musiclyrics"
    readonly property string fetcher: configDir + "/fetch_lyrics.py"
    readonly property string liveWords: configDir + "/live_words.py"

    // ------------------------------------------------------------------
    // Активный плеер: играющий, иначе первый доступный.
    // ------------------------------------------------------------------
    readonly property var player: {
        const players = Mpris.players.values
        if (!players || players.length === 0)
            return null
        for (let i = 0; i < players.length; i++)
            if (players[i].isPlaying)
                return players[i]
        return players[0]
    }

    // Firefox отдаёт через MPRIS не только трек, но и заголовок вкладки
    // («Поиск музыки, подкастов и аудиокниг | Яндекс Музыка»).
    readonly property bool validTrack: {
        if (!root.player || !root.player.trackTitle)
            return false
        const title = (root.player.trackTitle || "").trim()
        if (!title)
            return false
        const lowered = title.toLowerCase()
        if (lowered.indexOf("яндекс музыка") !== -1
                || lowered.indexOf("yandex music") !== -1
                || lowered.indexOf("поиск музыки") !== -1)
            return false
        if (!(root.player.trackArtist || "").trim() && !root.player.isPlaying)
            return false
        return true
    }

    readonly property string trackKey: root.validTrack
        ? (root.player.trackArtist || "") + "\u001f"
          + root.player.trackTitle + "\u001f"
          + Math.round(root.player.length || 0)
        : ""

    // Установщик пишет сюда OMEGONEL_LYRICS_ASR=0, если модель live-распознавания
    // не устанавливалась. Без файла живое распознавание считаем разрешённым.
    property string asrChoice: ""
    readonly property bool asrAllowed: root.asrChoice !== "0"

    FileView {
        id: choicesFile

        path: root.configHome + "/omegonel/choices.env"
        watchChanges: true
        printErrors: false

        onFileChanged: reload()
        onTextChanged: root.readAsrChoice()
    }

    function readAsrChoice() {
        const match = /^OMEGONEL_LYRICS_ASR=(0|1)$/m.exec(choicesFile.text() || "")
        root.asrChoice = match ? match[1] : ""
    }

    // ------------------------------------------------------------------
    // Состояние текста
    // ------------------------------------------------------------------
    property string state: "idle"   // idle | loading | synced | plain | instrumental | empty | error
    property var lines: []
    property var plainLines: []
    property int plainIndex: 0
    property int dots: 0
    property string pendingKey: ""

    // Live-распознавание слов, когда текста нет.
    property string liveText: ""
    property bool liveNoWords: false
    property bool liveError: false
    property bool asrFailed: false
    property bool asrRunning: false

    // ------------------------------------------------------------------
    // Время
    // ------------------------------------------------------------------
    property double basePosition: 0
    property double baseStamp: 0
    property double now: Date.now()

    readonly property double position: {
        if (!root.player || !root.player.isPlaying)
            return root.basePosition
        return root.basePosition + Math.max(0, (root.now - root.baseStamp) / 1000)
    }

    readonly property real progress: {
        if (!root.player || !root.player.length || root.player.length <= 0)
            return 0
        return Math.max(0, Math.min(1, root.position / root.player.length))
    }

    readonly property int currentIndex: {
        if (!root.lines || root.lines.length === 0)
            return -1
        const time = root.position
        let low = 0
        let high = root.lines.length - 1
        let found = -1
        while (low <= high) {
            const middle = (low + high) >> 1
            if (root.lines[middle][0] <= time) {
                found = middle
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        return found
    }

    readonly property string currentText: {
        if (root.state === "plain")
            return root.plainLines[root.plainIndex] || ""
        if (root.state !== "synced" || root.currentIndex < 0)
            return ""
        return root.lines[root.currentIndex][1] || ""
    }

    // Процесс live-распознавания живёт всё время, пока играет трек без
    // текста: он только слушает и держит последние 5 секунд в памяти.
    // Когда плашка открыта, QML отправляет ему start — первая фраза
    // появляется почти сразу, без ожидания заполнения буфера.
    readonly property bool asrProcessWanted: root.asrAllowed
        && !root.asrFailed
        && (root.state === "empty" || root.state === "error")
        && root.validTrack
        && root.player && root.player.isPlaying

    readonly property bool wantAsr: window.showing && root.asrProcessWanted

    // ------------------------------------------------------------------
    // Текст в таблетке
    // ------------------------------------------------------------------
    readonly property string pillText: {
        if (root.state === "synced" || root.state === "plain")
            return "♪  " + (root.currentText || "…")
        if (root.state === "loading")
            return "♪  ищу текст" + ".".repeat(root.dots)
        if (root.state === "instrumental")
            return "♪  инструментал"
        if (root.state === "empty" || root.state === "error") {
            if (!root.asrAllowed || root.liveError)
                return "♪  текста для этой песни нет"
            if (!root.player || !root.player.isPlaying)
                return "♪  текста для этой песни нет"
            if (root.liveText)
                return "●  " + root.liveText
            if (root.liveNoWords)
                return "●  не слышно слов"
            return "●  слушаю…"
        }
        return "♪  нет трека"
    }

    readonly property bool showing: window.showing

    // ------------------------------------------------------------------
    // Показ / скрытие
    // ------------------------------------------------------------------
    property double lastToggleAt: 0

    function show() {
        if (window.showing)
            return
        window.showing = true
        root.syncPosition()
        if (root.state === "idle" && root.validTrack)
            root.fetchLyrics()
    }

    function hide() {
        window.showing = false
    }

    function toggle() {
        const nowMs = Date.now()
        if (nowMs - root.lastToggleAt < 300)
            return
        root.lastToggleAt = nowMs
        if (window.showing)
            root.hide()
        else
            root.show()
    }

    function syncPosition() {
        if (root.player) {
            root.basePosition = root.player.positionSupported ? root.player.position : 0
            root.baseStamp = Date.now()
        }
        root.now = Date.now()
    }

    // ------------------------------------------------------------------
    // Загрузка текста
    // ------------------------------------------------------------------
    function resetTrack() {
        root.lines = []
        root.plainLines = []
        root.plainIndex = 0
        root.dots = 0
        root.basePosition = 0
        root.baseStamp = Date.now()
        root.now = root.baseStamp
        root.state = root.validTrack ? "loading" : "idle"
        root.liveText = ""
        root.liveError = false
        root.liveNoWords = false
        root.asrFailed = false
    }

    function fetchLyrics() {
        if (!root.validTrack)
            return
        const artist = root.player.trackArtist || ""
        const title = root.player.trackTitle || ""
        const duration = root.player.length > 0 ? String(Math.round(root.player.length)) : "0"

        root.pendingKey = root.trackKey
        fetchProcess.running = false
        fetchProcess.command = ["python3", root.fetcher, artist, title, duration]
        fetchProcess.running = true
    }

    function applyLyrics(raw) {
        if (root.pendingKey !== root.trackKey)
            return

        let data = null
        try {
            data = JSON.parse(raw)
        } catch (error) {
            data = null
        }

        if (!data) {
            root.state = "error"
            return
        }

        if (data.status === "ok" && data.instrumental === true) {
            root.state = "instrumental"
            return
        }

        if (data.status === "ok" && data.synced === true
                && data.lines && data.lines.length > 0) {
            root.lines = data.lines
            root.state = "synced"
            return
        }

        if (data.status === "ok" && data.plainLines && data.plainLines.length > 0) {
            root.plainLines = data.plainLines
            root.plainIndex = 0
            root.state = "plain"
            return
        }

        if (data.status === "ok" || data.status === "notfound") {
            root.state = "empty"
            return
        }

        root.state = "error"
    }

    onTrackKeyChanged: {
        root.resetTrack()
        if (root.trackKey !== "")
            root.fetchLyrics()
    }

    onPlayerChanged: root.syncPosition()

    // ------------------------------------------------------------------
    // Live-распознавание
    // ------------------------------------------------------------------
    function ensureAsr() {
        if (root.asrProcessWanted && !root.asrFailed && !root.asrRunning)
            root.asrRunning = true
    }

    onAsrProcessWantedChanged: {
        if (root.asrProcessWanted)
            root.ensureAsr()
        else
            root.asrRunning = false
    }

    onWantAsrChanged: {
        if (root.wantAsr) {
            root.asrFailed = false
            root.ensureAsr()
            root.liveText = ""
            root.liveError = false
            root.liveNoWords = false
            noWordsTimer.restart()
            if (asrProcess.running)
                asrProcess.write("start\n")
        } else {
            noWordsTimer.stop()
            root.liveText = ""
            root.liveError = false
            root.liveNoWords = false
            if (asrProcess.running)
                asrProcess.write("stop\n")
        }
    }

    Component.onCompleted: root.ensureAsr()

    function handleAsrLine(line) {
        let data = null
        try {
            data = JSON.parse(line)
        } catch (error) {
            return
        }
        if (data.status === "text" && data.text) {
            root.liveText = data.text
            root.liveError = false
            root.liveNoWords = false
        } else if (data.status === "error") {
            root.liveError = true
            root.asrFailed = true
        }
    }

    Timer {
        id: noWordsTimer

        interval: 20000
        repeat: false
        onTriggered: {
            if (root.wantAsr && !root.liveText)
                root.liveNoWords = true
        }
    }

    Process {
        id: asrProcess

        // Процесс держит последние секунды звука в памяти, даже когда плашка
        // скрыта; распознавание включается командой start по stdin.
        running: root.asrRunning
        command: ["python3", root.liveWords, "--standby"]
        stdinEnabled: true

        stdout: SplitParser {
            onRead: function(line) {
                root.handleAsrLine(line)
            }
        }

        stderr: StdioCollector {}

        onStarted: asrProcess.write(root.wantAsr ? "start\n" : "stop\n")

        onExited: function(exitCode, exitStatus) {
            root.asrRunning = false
            if (root.asrProcessWanted) {
                root.asrFailed = true
                if (root.wantAsr)
                    root.liveError = true
            }
        }
    }

    // ------------------------------------------------------------------
    // MPRIS / таймеры
    // ------------------------------------------------------------------
    Connections {
        target: root.player

        function onPositionChanged() {
            if (!root.player)
                return
            root.basePosition = root.player.position
            root.baseStamp = Date.now()
            root.now = root.baseStamp
        }

        function onPlaybackStateChanged() {
            root.syncPosition()
        }
    }

    Process {
        id: fetchProcess

        stdout: StdioCollector {
            onStreamFinished: root.applyLyrics(this.text)
        }

        stderr: StdioCollector {}

        onExited: function(exitCode, exitStatus) {
            if (exitCode !== 0 && root.state === "loading")
                root.state = "error"
        }
    }

    Timer {
        interval: 100
        repeat: true
        running: window.showing
        onTriggered: root.now = Date.now()
    }

    Timer {
        interval: 420
        repeat: true
        running: root.state === "loading"
        onTriggered: root.dots = (root.dots + 1) % 4
    }

    // Обычный (несинхронизированный) текст листаем в темпе чтения.
    Timer {
        interval: 4600
        repeat: true
        running: window.showing && root.state === "plain"
                 && root.player && root.player.isPlaying
        onTriggered: {
            if (root.plainIndex < root.plainLines.length - 1)
                root.plainIndex += 1
        }
    }

    // ------------------------------------------------------------------
    // Таблетка 28 px, как у Waybar
    // ------------------------------------------------------------------
    TextMetrics {
        id: metrics

        font.family: "JetBrainsMono Nerd Font"
        font.pixelSize: 12
        font.weight: Font.Medium
        text: root.pillText
    }

    PanelWindow {
        id: window

        anchors {
            bottom: true
            left: true
            right: true
        }

        implicitHeight: 44
        color: "transparent"

        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "music-lyrics"

        // Плашка не должна перехватывать клики.
        mask: Region {}

        property bool showing: false

        Item {
            id: pill

            width: Math.min(860, window.width - 32, Math.max(96, metrics.width + 36))
            height: 28

            anchors.horizontalCenter: parent.horizontalCenter
            y: window.showing ? window.height - 3 - height : window.height + 8
            opacity: window.showing ? 1 : 0

            Behavior on width {
                NumberAnimation {
                    duration: 180
                    easing.type: Easing.OutCubic
                }
            }

            Behavior on y {
                NumberAnimation {
                    duration: window.showing ? 320 : 220
                    easing.type: window.showing ? Easing.OutBack : Easing.InCubic
                    easing.overshoot: 1.1
                }
            }

            Behavior on opacity {
                NumberAnimation { duration: 150 }
            }

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: theme.bg
            }

            Text {
                id: label

                anchors.centerIn: parent
                width: parent.width - 32
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                text: root.pillText
                color: theme.fg
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 12
                font.weight: Font.Medium
            }

            // Тонкая полоса прогресса трека — только для текста с таймингами.
            Item {
                visible: root.state === "synced" || root.state === "plain"

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                anchors.bottomMargin: 3
                height: 2

                Rectangle {
                    anchors.fill: parent
                    radius: 1
                    color: theme.track
                }

                Rectangle {
                    width: parent.width * root.progress
                    height: parent.height
                    radius: 1
                    color: theme.dim
                }
            }
        }
    }

    // ------------------------------------------------------------------
    // IPC
    // ------------------------------------------------------------------
    IpcHandler {
        target: "lyrics"

        function toggle(): void { root.toggle() }
        function open(): void { root.show() }
        function hide(): void { root.hide() }
        function refresh(): void {
            if (root.validTrack) {
                root.resetTrack()
                root.fetchLyrics()
            }
        }
        function visible(): bool { return window.showing }
        function status(): string { return root.state }
        function text(): string { return root.pillText }
        function asrEnabled(): bool { return root.asrAllowed }
        function asrDebug(): string {
            return "wanted=" + root.asrProcessWanted
                + " running=" + root.asrRunning
                + " failed=" + root.asrFailed
                + " liveErr=" + root.liveError
        }
    }
}
