import Quickshell
import QtQuick
import QtQuick.Controls
import Quickshell.Io
import Quickshell.Bluetooth
import qs.components
import qs.core
import qs.services

// Right column — brightness slider + scrollable quick-settings grid.

StatCard {
    id: root
    padding: 0
    focus: true

    // ─────────────────────────────────────────────────────────────────────────
    //  Brightness
    // ─────────────────────────────────────────────────────────────────────────
    property real _brightVal:  1.0
    property int  _brightMax:  100
    property bool _brightBusy: false

    // Écran externe via ddcutil (DDC/CI, VCP 0x10). ddcutil est lent → debounce
    // large + pas de polling (lecture au démarrage et à l'ouverture du dashboard).
    Process {
        id: brightRead; command: ["bash", "-c", "ddcutil getvcp 10 --brief 2>/dev/null"]; running: false
        stdout: SplitParser {
            onRead: function(line) {
                // "VCP 10 C <current> <max>"
                var p = line.trim().split(/\s+/)
                if (p.length >= 5 && p[0] === "VCP") {
                    var cur = parseInt(p[3]); var max = parseInt(p[4])
                    if (max > 0) { root._brightMax = max; root._brightVal = cur / max }
                }
            }
        }
    }
    Process {
        id: brightWrite
        command: ["bash", "-c", "ddcutil setvcp 10 " +
            Math.max(0, Math.round(root._brightVal * 100)) + " --noverify 2>/dev/null"]
        running: false
        onRunningChanged: if (!running) root._brightBusy = false
    }
    Timer { id: brightDebounce; interval: 300; repeat: false
        onTriggered: { root._brightBusy = true; brightWrite.running = true } }
    function _setBright(v) {
        root._brightVal = Math.max(0.0, Math.min(1.0, v))
        brightDebounce.restart()
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  Wi-Fi
    // ─────────────────────────────────────────────────────────────────────────
    property bool   wifiOn:   false
    property string wifiSSID: ""

    Process { id: wifiRadioRead; command: ["bash", "-c", "nmcli radio wifi"]; running: false
        stdout: SplitParser { onRead: function(l) {
            root.wifiOn = l.trim() === "enabled"
            // Expose to ShellState — suppressed while hotspot owns the interface
            ShellState.wifiOn = root.wifiOn && !ShellState.hotspot
        } } }
    Process { id: wifiSSIDRead
        command: ["bash", "-c",
            "nmcli -t -f ACTIVE,SSID dev wifi 2>/dev/null | grep '^yes:' | head -1 | cut -d: -f2"]
        running: false
        stdout: SplitParser { onRead: function(l) { root.wifiSSID = l.trim() } } }
    Process { id: wifiToggleProc; command: []; running: false
        onRunningChanged: if (!running) _wifiPoll() }
    function _wifiPoll() {
        wifiRadioRead.running = false; wifiRadioRead.running = true
        wifiSSIDRead.running  = false; wifiSSIDRead.running  = true
    }
    function _wifiToggle() {
        // Do not allow wifi toggle while hotspot is using the interface
        if (root.hotspotOn || root.hotspotBusy) return
        root.wifiOn = !root.wifiOn           // optimistic — tile updates now
        ShellState.wifiOn = root.wifiOn
        wifiToggleProc.command = ["bash", "-c",
            "nmcli radio wifi " + (root.wifiOn ? "on" : "off")]
        wifiToggleProc.running = false
        wifiToggleProc.running = true
    }

    // Lance une application externe détachée (clic droit sur une tuile) et ferme le dashboard
    Process { id: launchProc; running: false }
    function _launch(cmd) {
        Popups.dashboardOpen = false
        launchProc.command = ["bash", "-c", "setsid -f " + cmd + " >/dev/null 2>&1"]
        launchProc.running = false
        launchProc.running = true
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  Bluetooth
    // ─────────────────────────────────────────────────────────────────────────
    property bool   btOn:     false
    property string btDevice: ""

    // Bluetooth natif (Quickshell.Bluetooth) : état de l'adaptateur et appareil connecté, sans bluetoothctl
    readonly property var btAdapter: Bluetooth.defaultAdapter
    function _btRead() {
        root.btOn = !!root.btAdapter && root.btAdapter.enabled
        const d = Bluetooth.devices.values.find(x => x.connected)
        root.btDevice = d ? (d.name || d.deviceName || "") : ""      // vidé quand plus rien n'est connecté
    }
    Connections { target: root.btAdapter; function onEnabledChanged() { root._btRead() } }
    Instantiator {
        model: Bluetooth.devices
        onObjectAdded: root._btRead()
        onObjectRemoved: root._btRead()
        delegate: Connections { required property var modelData; target: modelData; function onConnectedChanged() { root._btRead() } }
    }
    Process { id: btToggleProc; command: []; running: false
        onRunningChanged: if (!running) {
            _btPoll()
            ShellState.btPowered = root.btOn
            if (!root.btOn) ShellState.btConnected = false
        }
    }
    function _btPoll() {
        _btRead()
    }
    function _btToggle() {
        var turningOn = !root.btOn
        root.btOn = turningOn                // optimistic
        // Mirror to ShellState immediately so Network.qml bar icon reacts
        ShellState.btPowered = turningOn
        if (!turningOn) ShellState.btConnected = false

        btToggleProc.command = ["bash", "-c",
            "bluetoothctl power " + (turningOn ? "on" : "off")]
        btToggleProc.running = false
        btToggleProc.running = true
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  Night Light  (hyprsunset)
    // ─────────────────────────────────────────────────────────────────────────
    property bool nightLightOn: false

    Process { id: nlCheck; command: ["bash", "-c", "pgrep -x hyprsunset"]; running: false
        stdout: SplitParser { onRead: function(l) { if (l.trim() !== "") root.nightLightOn = true } } }
    Process { id: nlProc; command: ["hyprsunset", "-t", "5600"]; running: false }
    Process { id: nlKill; command: ["bash", "-c", "pkill hyprsunset"]; running: false }
    function _nightLightToggle() {
        if (root.nightLightOn) {
            nlProc.running = false; nlKill.running = false; nlKill.running = true
            root.nightLightOn = false
        } else { nlProc.running = true; root.nightLightOn = true }
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  Caffeine  (systemd-inhibit)
    // ─────────────────────────────────────────────────────────────────────────
    property bool caffeineOn: false

    Process { id: caffeineCheck
        command: ["bash", "-c", "pgrep -f 'systemd-inhibit.*Caffeine'"]; running: false
        stdout: SplitParser { onRead: function(l) { if (l.trim() !== "") root.caffeineOn = true } } }
    Process { id: caffeineProc
        command: ["systemd-inhibit","--what=idle:sleep",
                  "--who=Brain Shell","--why=Caffeine mode","sleep","infinity"]
        running: false }
    Process { id: caffeineKill
        command: ["bash", "-c", "pkill -f 'systemd-inhibit.*Caffeine'"]; running: false
        onRunningChanged: if (!running) root.caffeineOn = false }
    function _caffeineToggle() {
        if (root.caffeineOn) {
            caffeineProc.running = false
            caffeineKill.running = false; caffeineKill.running = true
        } else { caffeineProc.running = true; root.caffeineOn = true }
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  Do Not Disturb
    // ─────────────────────────────────────────────────────────────────────────
    function _dndToggle() {
        ShellState.dnd = !ShellState.dnd
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  Hotspot — direct toggle; requires ethernet connection
    // ─────────────────────────────────────────────────────────────────────────
    property bool   hotspotOn:     false
    property bool   hotspotBusy:   false
    property bool   _hsWifiWasOff: false  // wifi radio was off when hotspot started; restore on stop
    property string hotspotLabel:  ""    // sublabel: "Active" | "Not on ethernet" | ""
    property string _hsSSID:       "BrainShell"
    property string _hsPassword:   "changeme1"
    property string _hsWifiIface:  "wlan0"

    readonly property string _hsCfgPath:
        Quickshell.env("HOME") + "/.config/quickshell/Quick-Bar/user_data/hotspot.json"

    // Load config on startup
    Process {
        id: hsCfgLoadProc
        command: ["bash", "-c",
            "[ -f '" + root._hsCfgPath + "' ] || " +
            "(mkdir -p \"$(dirname '" + root._hsCfgPath + "')\" && " +
            "printf '%s' '{\"ssid\":\"BrainShell\",\"password\":\"changeme1\"}' > '" + root._hsCfgPath + "'); " +
            "cat '" + root._hsCfgPath + "'"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var o = JSON.parse(text.trim())
                    if (o.ssid)     root._hsSSID     = o.ssid
                    if (o.password) root._hsPassword = o.password
                } catch(e) {}
            }
        }
    }

    // Detect WiFi interface name
    Process {
        id: hsIfaceProc
        command: ["bash", "-c",
            "nmcli -g DEVICE,TYPE dev 2>/dev/null | awk -F: '$2==\"wifi\"{print $1; exit}'"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var n = text.trim()
                if (n !== "") root._hsWifiIface = n
            }
        }
    }

    // Check if ethernet is connected
    Process {
        id: hsEthernetCheck
        command: ["bash", "-c",
            "nmcli -t -f TYPE,STATE dev 2>/dev/null | grep -c 'ethernet:connected'"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var hasEth = parseInt(text.trim()) > 0
                if (!hasEth) {
                    root.hotspotLabel = "Not on ethernet"
                    root.hotspotBusy  = false
                    return
                }
                // Remember whether wifi radio was off so we can restore it on stop
                root._hsWifiWasOff = !root.wifiOn
                // Ethernet confirmed — start hotspot
                root._hsDoStart()
            }
        }
    }

    // Check hotspot status
    Process {
        id: hotspotCheck
        command: ["bash", "-c",
            "nmcli -t -f TYPE,STATE dev 2>/dev/null | grep -c 'wifi:connected'"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                // If WiFi device shows 'connected' in AP mode that's our hotspot
                // Cross-check with ap-like connection
                hsActiveCheckProc.running = false; hsActiveCheckProc.running = true
            }
        }
    }

    Process {
        id: hsActiveCheckProc
        command: ["bash", "-c",
            "nmcli -t -f NAME,STATE,DEVICE con show --active 2>/dev/null" +
            " | awk -F: '$1~/[Hh]otspot/{found=1} END{print found+0}'"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                root.hotspotOn     = parseInt(text.trim()) > 0
                ShellState.hotspot = root.hotspotOn
                root.hotspotLabel  = root.hotspotOn ? "Active" : ""
                // WiFi interface is owned by hotspot — suppress from ShellState
                if (root.hotspotOn) ShellState.wifiOn = false
            }
        }
    }

    // Start hotspot
    Process {
        id: hsStartProc
        command: []
        running: false
        stderr: StdioCollector { id: hsStartErr }
        onRunningChanged: if (!running) {
            root.hotspotBusy = false
            // Re-check actual state after nmcli exits
            hsActiveCheckProc.running = false; hsActiveCheckProc.running = true
        }
        onExited: function(code, status) {
            if (code === 0) {
                root.hotspotOn     = true
                root.hotspotLabel  = "Active"
                ShellState.hotspot = true
                // WiFi interface now owned by hotspot
                ShellState.wifiOn  = false
            } else {
                root.hotspotOn    = false
                root.hotspotLabel = "Failed"
                ShellState.hotspot = false
                hsLabelResetTimer.restart()
            }
        }
    }

    // Stop hotspot
    Process {
        id: hsStopProc
        // Disconnect by interface — works regardless of what nmcli named the connection
        command: ["bash", "-c",
            "nmcli device disconnect " + root._hsWifiIface + " 2>/dev/null; " +
            "nmcli con delete BrainShellHotspot 2>/dev/null; true"]
        running: false
        onRunningChanged: if (!running) {
            root.hotspotBusy   = false
            root.hotspotOn     = false
            ShellState.hotspot = false
            if (root._hsWifiWasOff) {
                // Wifi radio was off before hotspot started — restore that state.
                // Turn the radio back off so the interface cycle is clean.
                root.wifiOn       = false
                ShellState.wifiOn = false
                wifiToggleProc.command = ["bash", "-c", "nmcli radio wifi off"]
                wifiToggleProc.running = false
                wifiToggleProc.running = true
                root._hsWifiWasOff = false
            } else {
                // Radio was already on — just re-expose wifi state and re-poll for SSID
                ShellState.wifiOn = root.wifiOn
                _wifiPoll()
            }
        }
    }

    Timer { id: hsLabelResetTimer; interval: 3000; repeat: false
        onTriggered: { if (root.hotspotLabel === "Failed") root.hotspotLabel = "" } }

    // Ethernet disconnect watcher — runs during polling when hotspot is active
    Process {
        id: hsEthernetLiveCheck
        command: ["bash", "-c",
            "nmcli -t -f TYPE,STATE dev 2>/dev/null | grep -c 'ethernet:connected'"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.hotspotOn || root.hotspotBusy) return
                var hasEth = parseInt(text.trim()) > 0
                if (!hasEth) {
                    // Ethernet lost — tear down hotspot automatically
                    root.hotspotLabel = "Ethernet lost"
                    root.hotspotBusy  = true
                    // Rebuild stop command with current iface before running
                    hsStopProc.command = ["bash", "-c",
                        "nmcli device disconnect " + root._hsWifiIface + " 2>/dev/null; " +
                        "nmcli con delete BrainShellHotspot 2>/dev/null; true"]
                    hsStopProc.running = false; hsStopProc.running = true
                    hsLabelResetTimer.restart()
                }
            }
        }
    }

    function _hsDoStart() {
        var ssid = root._hsSSID
        var pass = root._hsPassword
        var iface = root._hsWifiIface
        hsStartProc.command = ["bash", "-c",
            // Silently bring the wifi radio up if it was off (ethernet-only scenario).
            // nmcli needs the radio enabled before it can create an AP connection.
            "nmcli radio wifi on 2>/dev/null; " +
            "sleep 1; " +
            // Disconnect whatever is currently on the interface
            "nmcli device disconnect \"" + iface + "\" 2>/dev/null; " +
            "nmcli con delete BrainShellHotspot 2>/dev/null; " +
            "nmcli device wifi hotspot " +
                "ifname \"" + iface + "\" " +
                "ssid \"" + ssid + "\" " +
                "password \"" + pass + "\" " +
                "con-name BrainShellHotspot 2>&1"]
        hsStartProc.running = false; hsStartProc.running = true
    }

    function _hotspotToggle() {
        if (root.hotspotBusy) return
        if (root.hotspotOn) {
            root.hotspotBusy  = true
            root.hotspotLabel = ""
            // Rebuild with current iface (detected after startup)
            hsStopProc.command = ["bash", "-c",
                "nmcli device disconnect \"" + root._hsWifiIface + "\" 2>/dev/null; " +
                "nmcli con delete BrainShellHotspot 2>/dev/null; true"]
            hsStopProc.running = false; hsStopProc.running = true
        } else {
            root.hotspotBusy  = true
            root.hotspotLabel = ""
            // Check ethernet first, then start
            hsEthernetCheck.running = false; hsEthernetCheck.running = true
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  Airplane Mode  (rfkill)
    // ─────────────────────────────────────────────────────────────────────────
    property bool airplaneOn: false

    Process { id: airplaneCheck
        command: ["bash", "-c",
            // Airplane = ALL radios soft-blocked.
            // nmcli radio wifi off blocks only wifi via rfkill — not bluetooth/wwan.
            // So count devices that are NOT blocked; if zero, airplane mode is on.
            "notBlocked=$(rfkill list all 2>/dev/null | grep -c 'Soft blocked: no');" +
            " total=$(rfkill list all 2>/dev/null | grep -c 'Soft blocked:');" +
            " [ \"$total\" -gt 0 ] && [ \"$notBlocked\" -eq 0 ] && echo yes || echo no"]
        running: false
        stdout: SplitParser {
            onRead: function(l) { root.airplaneOn = l.trim() === "yes" }
        }
    }
    Process { id: airplaneOn_proc
        command: ["bash", "-c", "rfkill block all"]; running: false
        onRunningChanged: if (!running) root.airplaneOn = true }
    Process { id: airplaneOff_proc
        command: ["bash", "-c", "rfkill unblock all"]; running: false
        onRunningChanged: if (!running) root.airplaneOn = false }
    function _airplaneToggle() {
        if (root.airplaneOn) {
            airplaneOff_proc.running = false; airplaneOff_proc.running = true
        } else {
            airplaneOn_proc.running = false; airplaneOn_proc.running = true
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  Focus Mode  (hyprctl gaps)
    // ─────────────────────────────────────────────────────────────────────────
    // Mode focus : services/FocusMode.qml (marges à 0, notifications coupées, fond figé, barre masquée)
    function _focusToggle() { FocusMode.toggle() }

    // ── IPC Handle ─────────────────────────────────────────────
	IpcHandler {
    	target: "screenrec-on"
        function toggle() {
            if (ScreenRecService.recording) {
                 ScreenRecService.stopRecording()
             } else if (ShellState.screenRecord) {
                 ScreenRecService.cancelSetup()
             } else {
                 Popups.closeAll()
                 ShellState.screenRecord = true
             }
        }
    }
    IpcHandler {
        target: "focus-toggle"
        function toggle() {
                root._focusToggle()
        }
    }

// ─────────────────────────────────────────────────────────────────────────
    //  Filter  (Native Hyprland Lua)
    //
    //  Tile click: runs bash `find`, opens picker popup above the tile.
    //  Picker has "Off" at top + all available shaders.
    //  Selecting a shader: resolves absolute path and uses `hyprctl eval hl.config()`
    //  Selecting the active shader or "Off": clears the shader in Hyprland.
    // ─────────────────────────────────────────────────────────────────────────
    property string currentFilter:    ""
    property var    filterList:       []
    property bool   filterPickerOpen: false

    // Add your standard shader directories here (space-separated)
    property string shaderPaths: "~/.config/hypr/shaders ~/.local/share/hypr/shaders /usr/share/hyprshade/shaders"

    // Check process stays exactly the same — it already reads cleanly from Hyprland!
    Process {
        id: filterCheckProc
        command: ["bash", "-c",
            "hyprctl getoption decoration:screen_shader -j 2>/dev/null" +
            " | python3 -c \"" +
            "import sys,json,os;" +
            "d=json.load(sys.stdin);" +
            "s=d.get('str','').strip();" +
            "print('' if s in ('','[[EMPTY]]') else os.path.splitext(os.path.basename(s))[0])\""]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                root.currentFilter = text.trim()
            }
        }
    }

    Process {
        id: filterApplyProc
        command: []
        running: false
        onRunningChanged: if (!running) {
            filterCheckProc.running = false
            filterCheckProc.running = true
        }
    }

    function _filterApply(name) {
        var turningOff = (name === "" || name === root.currentFilter)
        root.currentFilter = turningOff ? "" : name

        var isLua = ShellState.configProvider === "lua"

        // Handle DPMS toggling based on provider
        var damageCmd = isLua
            ? ` && hyprctl dispatch 'hl.dsp.dpms({ action = "disable" })' && hyprctl dispatch 'hl.dsp.dpms({ action = "enable" })'`
            : ` && hyprctl dispatch dpms off && hyprctl dispatch dpms on`

        if (turningOff) {
            var offCmd = isLua
                ? "hyprctl eval \"hl.config({ decoration = { screen_shader = '' } })\""
                : "hyprctl keyword decoration:screen_shader '[[EMPTY]]'"

            filterApplyProc.command = ["bash", "-c", offCmd + damageCmd]
        } else {
            var resolveCmd =
                "TARGET=$(find " + root.shaderPaths +
                " -maxdepth 1 -type f \\( -name '" + name + ".glsl' -o -name '" + name + ".frag' \\)" +
                " 2>/dev/null | head -n 1); "

            var onCmd = isLua
                ? "if [ -n \"$TARGET\" ]; then hyprctl eval \"hl.config({ decoration = { screen_shader = '$TARGET' } })\"" + damageCmd + "; fi"
                : "if [ -n \"$TARGET\" ]; then hyprctl keyword decoration:screen_shader \"$TARGET\"" + damageCmd + "; fi"

            filterApplyProc.command = ["bash", "-c", resolveCmd + onCmd]
        }

        filterApplyProc.running = false
        filterApplyProc.running = true
        root.filterPickerOpen = false
    }

    Connections {
        target: WallpaperService
        function onWallpaperApplied(path) {
            filterCheckProc.running = false
            filterCheckProc.running = true
        }
    }

    Connections {
        target: Popups
        function onDashboardOpenChanged() {
            if (!Popups.dashboardOpen) root.filterPickerOpen = false
            else if (!root._brightBusy) brightRead.running = true
        }
    }

    Process {
        id: filterListProc
        // Replaces `hyprshade ls` by searching your directories and stripping the file extensions
        command: ["bash", "-c", "find " + root.shaderPaths + " -maxdepth 1 -type f \\( -name '*.glsl' -o -name '*.frag' \\) 2>/dev/null | rev | cut -d/ -f1 | rev | sed 's/\\.[^.]*$//' | sort -u"]
        running: false
        stdout: SplitParser {
            onRead: function(l) {
                var n = l.trim()
                if (n !== "") root.filterList = root.filterList.concat([n])
            }
        }
    }

    function _filterOpen() {
        root.filterList = []
        filterListProc.running = false
        filterListProc.running = true
        root.filterPickerOpen  = true
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  Polling timer
    // ─────────────────────────────────────────────────────────────────────────
    // Événements au lieu du sondage de 5 s : NetworkManager (Wi-Fi, connexions, hotspot, Ethernet) et rfkill
    // (mode avion, radios) ont un flux d'événements ; chaque rafale = une seule relecture. Relancés s'ils s'arrêtent.
    Process {
        id: nmMon; running: true; command: ["setpriv", "--pdeathsig", "TERM", "nmcli", "monitor"]   // meurt avec Quick-Bar
        stdout: SplitParser { onRead: netKick.restart() }
        onRunningChanged: if (!running) monRestart.start()
    }
    Process {
        id: rfMon; running: true; command: ["setpriv", "--pdeathsig", "TERM", "rfkill", "event"]
        stdout: SplitParser { onRead: radioKick.restart() }
        onRunningChanged: if (!running) monRestart.start()
    }
    Timer { id: monRestart; interval: 5000; onTriggered: { nmMon.running = true; rfMon.running = true } }
    Timer {
        id: netKick; interval: 400
        onTriggered: {
            _wifiPoll()
            hsActiveCheckProc.running = false; hsActiveCheckProc.running = true
            if (root.hotspotOn && !root.hotspotBusy) { hsEthernetLiveCheck.running = false; hsEthernetLiveCheck.running = true }
        }
    }
    Timer {
        id: radioKick; interval: 300
        onTriggered: { _wifiPoll(); _btPoll(); airplaneCheck.running = false; airplaneCheck.running = true }
    }
    Timer {   // secours : une relecture complète par minute
        interval: 60000; running: true; repeat: true
        onTriggered: {
            _wifiPoll(); _btPoll()
            hsActiveCheckProc.running = false; hsActiveCheckProc.running = true
            airplaneCheck.running = false; airplaneCheck.running = true
            // Monitor ethernet while hotspot is active
            if (root.hotspotOn && !root.hotspotBusy) {
                hsEthernetLiveCheck.running = false; hsEthernetLiveCheck.running = true
            }
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  Flou Hyprland · profil d'alimentation · JARVIS — lus à l'ouverture, mis à jour à chaque clic
    // ─────────────────────────────────────────────────────────────────────────
    property bool   blurOn:       true
    property string powerProfile: ""            // performance | balanced | power-saver ("" = pas de powerprofilesctl)
    property bool   jarvisOn:     false
    property bool   transparentOn: true          // false = fenêtres opaques (scripts/system/opacity.sh)
    readonly property var _powerCycle: ["performance", "balanced", "power-saver"]
    readonly property var _powerNames: ({ "performance": "Performance", "balanced": "Équilibré", "power-saver": "Économie" })
    Process {
        id: extraCheck
        command: ["sh", "-c", "hyprctl getoption decoration:blur:enabled -j | jq -r .int; powerprofilesctl get 2>/dev/null || echo; systemctl --user is-active jarvis.service; test -f ~/.cache/quickbar/opaque && echo opaque || echo transparent"]
        stdout: StdioCollector {
            onStreamFinished: {
                const l = text.split("\n")
                root.blurOn = l[0] === "1"
                root.powerProfile = (l[1] || "").trim()
                root.jarvisOn = (l[2] || "").trim() === "active"
                root.transparentOn = (l[3] || "").trim() !== "opaque"
            }
        }
    }
    function _run(args) { Quickshell.execDetached(args) }
    function _blurToggle() {
        root.blurOn = !root.blurOn
        _run(["hyprctl", "eval", "hl.config({ decoration = { blur = { enabled = " + root.blurOn + " } } })"])
    }
    function _powerNext() {
        const i = root._powerCycle.indexOf(root.powerProfile)
        root.powerProfile = root._powerCycle[(i + 1) % root._powerCycle.length]
        _run(["powerprofilesctl", "set", root.powerProfile])
    }
    function _opacityToggle() {
        root.transparentOn = !root.transparentOn
        _run([Quickshell.shellDir + "/scripts/system/opacity.sh", root.transparentOn ? "restore" : "opaque"])
    }
    function _jarvisToggle() {
        root.jarvisOn = !root.jarvisOn
        _run(["systemctl", "--user", root.jarvisOn ? "start" : "stop", "jarvis.service"])
        if (root.jarvisOn) _run([Quickshell.env("HOME") + "/.local/bin/jarvis-idle-stop", "arm"])   // arrêt auto après 10 min
    }

    Component.onCompleted: {
        extraCheck.running      = true
        brightRead.running      = true
        _wifiPoll(); _btPoll()
        nlCheck.running         = true
        caffeineCheck.running   = true
        hotspotCheck.running    = true
        airplaneCheck.running   = true
        filterCheckProc.running = true
        hsCfgLoadProc.running   = true
        hsIfaceProc.running     = true
        hsActiveCheckProc.running = true
    }

    // ─────────────────────────────────────────────────────────────────────────
    //  UI
    // ─────────────────────────────────────────────────────────────────────────
    Column {
        anchors { fill: parent; margins: 12 }
        spacing: 0

        // ── Brightness ────────────────────────────────────────────────────────
        Item {
            width: parent.width
            height: 52

            Text {
                id: brightLbl
                anchors { left: parent.left; top: parent.top }
                text: "BRIGHTNESS"; font.pixelSize: 9; font.weight: Font.Bold
                color: Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.55)
            }
            Text {
                anchors { right: parent.right; top: parent.top }
                text: Math.round(root._brightVal * 100) + "%"
                font.pixelSize: 9; font.family: "JetBrains Mono"; font.weight: Font.Bold
                color: Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.7)
            }

            Row {
                anchors { left: parent.left; right: parent.right; top: brightLbl.bottom; topMargin: 8 }
                spacing: 8

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰃞"; font.pixelSize: 13
                    color: Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.35)
                }

                Item {
                    id: btw
                    width: parent.width - 13 - 13 - parent.spacing * 2
                    height: 30; anchors.verticalCenter: parent.verticalCenter
                    anchors.bottomMargin: 30
                    readonly property int thumbD: 14

                    Rectangle {
                        id: btrack
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width; height: 5; radius: height / 2
                        color: Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.12)
                        Rectangle {
                            anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                            width: Math.max(parent.radius * 2, parent.width * root._brightVal)
                            radius: parent.radius; color: Appearance.active
                            Behavior on width { NumberAnimation { duration: Appearance.dur(80); easing.type: Easing.OutCubic } }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            function _c(mx) {
                                return Math.max(0.0, Math.min(1.0,
                                    (mx - btw.thumbD/2) / (btrack.width - btw.thumbD)))
                            }
                            onPressed:         root._setBright(_c(mouseX))
                            onPositionChanged: if (pressed) root._setBright(_c(mouseX))
                        }
                        }

                     WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: function(e) {
                            root._setBright(root._brightVal + (e.angleDelta.y > 0 ? 0.05 : -0.05))
                        }
                    }
                    Rectangle {
                        width: btw.thumbD; height: btw.thumbD; radius: btw.thumbD / 2
                        color: "#ffffff"; anchors.verticalCenter: parent.verticalCenter
                        x: Math.max(0, Math.min(btw.width - width, root._brightVal * (btw.width - width)))
                        Behavior on x { NumberAnimation { duration: Appearance.dur(80); easing.type: Easing.OutCubic } }
                    }
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "󰃠"; font.pixelSize: 13
                    color: Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.75)
                }
            }
        }

        // ── Toggle animations (perf) ─────────────────────────────────────────
        Item {
            width: parent.width
            height: 22

            Text {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                text: "ANIMATIONS"; font.pixelSize: 9; font.weight: Font.Bold
                color: Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.55)
            }

            Rectangle {
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: 38; height: 20; radius: 10
                color: Appearance.animationsEnabled
                    ? Appearance.active
                    : Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.18)
                Behavior on color { ColorAnimation { duration: Appearance.dur(150) } }

                Rectangle {
                    width: 16; height: 16; radius: 8
                    anchors.verticalCenter: parent.verticalCenter
                    x: Appearance.animationsEnabled ? parent.width - width - 2 : 2
                    color: "#ffffff"
                    Behavior on x { NumberAnimation { duration: Appearance.dur(150); easing.type: Easing.OutCubic } }
                }

                MouseArea {
                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                    onClicked: Config.set("theme.animated_borders", !Appearance.animationsEnabled)
                }
            }
        }

        Rectangle {
            width: parent.width; height: 1
            color: Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.08)
        }
        Item { width: parent.width; height: 8 }

        Text {
            id: qsLbl; width: parent.width
            text: "QUICK SETTINGS"; font.pixelSize: 9; font.weight: Font.Bold
            color: Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.55)
        }
        Item { width: parent.width; height: 8 }

        // ── Tile grid ─────────────────────────────────────────────────────────
        Item {
            width:  parent.width
            height: root.height - 12 - 52 - 22 - 1 - 8 - qsLbl.height - 8

            Flickable {
                id: flick
                anchors.fill:   parent
                contentWidth:   width
                contentHeight:  tileGrid.implicitHeight + 8
                clip:           true
                boundsBehavior: Flickable.StopAtBounds

                component TglBtn: Rectangle {
                    id: btn
                    required property bool   on
                    required property string icon
                    required property string label
                    property  string sublabel: ""
                    signal toggled()
                    signal rightClicked()
                    signal middleClicked()

                    radius: 10
                    color: on
                        ? Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.14)
                        : bH.hovered
                            ? Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.08)
                            : Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.04)
                    border.color: on
                        ? Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.30)
                        : Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.10)
                    border.width: 1
                    Behavior on color        { ColorAnimation { duration: Appearance.dur(130) } }
                    Behavior on border.color { ColorAnimation { duration: Appearance.dur(130) } }

                    Rectangle {
                        anchors { top: parent.top; right: parent.right; margins: 8 }
                        width: 6; height: 6; radius: 3
                        color: btn.on ? Appearance.active : Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.18)
                        Behavior on color { ColorAnimation { duration: Appearance.dur(130) } }
                    }

                    // [quicksettings] style : full = icône + nom + détail, name = icône + nom, icon = icône seule (centrée)
                    Column {
                        x: QuickTiles.style === "icon" ? (btn.width - width) / 2 : 9
                        y: QuickTiles.style === "icon" ? (btn.height - height) / 2 : btn.height - height - 9
                        spacing: 2
                        Text {
                            text: btn.icon; font.pixelSize: 17
                            color: btn.on ? Appearance.active : Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.40)
                            Behavior on color { ColorAnimation { duration: Appearance.dur(130) } }
                        }
                        Text {
                            visible: QuickTiles.style !== "icon"
                            text: btn.label; font.pixelSize: 9; font.weight: Font.Medium
                            color: btn.on ? Appearance.text : Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.45)
                            Behavior on color { ColorAnimation { duration: Appearance.dur(130) } }
                        }
                        Text {
                            visible: btn.sublabel !== "" && QuickTiles.style === "full"
                            text:    btn.sublabel
                            font.pixelSize: 8; font.family: "JetBrains Mono"
                            color: Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.65)
                            width: btn.width - 18; elide: Text.ElideRight
                        }
                    }
                    HoverHandler { id: bH; cursorShape: Qt.PointingHandCursor }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        onClicked: (m) => m.button === Qt.RightButton ? btn.rightClicked()
                                        : m.button === Qt.MiddleButton ? btn.middleClicked() : btn.toggled()
                    }
                }

                Grid {
                    id: tileGrid
                    width: flick.width
                    // Colonnes responsives : 3 sur une large colonne (TouchHome),
                    // 2 sur le popup Dashboard étroit → tuiles denses, bien réparties.
                    // [quicksettings] columns = maximum (0 = auto) : réduit tant qu'une tuile ferait moins de 90 px de large
                    // (le popup Dashboard est bien plus étroit que l'accueil du panneau tactile)
                    readonly property int fit: Math.max(1, Math.floor((width + spacing) / (90 + spacing)))
                    columns: Math.min(fit, QuickTiles.columns > 0 ? QuickTiles.columns : (width > 340 ? 3 : 2)); spacing: 6

                    readonly property real btnW: (width - spacing * (columns - 1)) / columns
                    readonly property real btnH: btnW * QuickTiles.ratio   // [quicksettings] size

                    // Tuiles affichées et leur ordre : core/QuickTiles.qml (Réglages › Dashboard › Réglages rapides)
                    readonly property var comps: ({ screen: cScreen, touch: cTouch, wifi: cWifi, bluetooth: cBluetooth, caffeine: cCaffeine, focus: cFocus, dnd: cDnd, capture: cCapture, coding: cCoding, filter: cFilter, config: cConfig,
                                                    nightlight: cNightlight, hotspot: cHotspot, blur: cBlur, power: cPower, jarvis: cJarvis, opacity: cOpacity })
                    Repeater {
                        model: QuickTiles.shown
                        delegate: Loader {
                            required property string modelData
                            width: tileGrid.btnW; height: tileGrid.btnH
                            sourceComponent: tileGrid.comps[modelData] || null
                        }
                    }

                    Component { id: cScreen
                        TglBtn {
                            on: ShellState.barMainOnly
                            icon: ShellState.barMainOnly ? "󰍹" : "󰍺"
                            label: "Screen"
                            sublabel: ShellState.barMainOnly ? "Principal" : "Tous"
                            onToggled: { ShellState.barMainOnly = !ShellState.barMainOnly; Popups.closeAll() }
                        }
                    }
                    Component { id: cTouch
                        TglBtn {
                            on:       ShellState.touchPanelOn
                            icon:     "󰦧"
                            label:    "Touch Panel"
                            sublabel: ShellState.touchPanelOn ? "Xeneon Edge" : ""
                            onToggled: { ShellState.touchPanelOn = !ShellState.touchPanelOn; Popups.closeAll() }
                        }
                    }
                    Component { id: cWifi
                        TglBtn {
                            on: root.wifiOn && !root.hotspotOn
                            icon: (root.wifiOn && !root.hotspotOn) ? "󰤨" : "󰤭"; label: "Wi-Fi"
                            sublabel: (root.wifiOn && !root.hotspotOn) && root.wifiSSID !== "" ? root.wifiSSID : (root.hotspotOn ? "Used by Hotspot" : "")
                            onToggled: root._wifiToggle()
                            onRightClicked: root._launch("nm-connection-editor")
                        }
                    }
                    Component { id: cBluetooth
                        TglBtn {
                            on: root.btOn; icon: root.btOn ? "󰂱" : "󰂲"; label: "Bluetooth"
                            sublabel: root.btOn && root.btDevice !== "" ? root.btDevice : ""
                            onToggled: root._btToggle()
                            onRightClicked: root._launch("blueman-manager")
                            // clic molette : le menu Bluetooth Quick-Bar (comme CTRL+B)
                            onMiddleClicked: { Popups.closeAll(); Quickshell.execDetached([Quickshell.shellDir + "/menus/run.sh", "bluetooth"]) }
                        }
                    }
                    Component { id: cCaffeine
                        TglBtn {
                            on: root.caffeineOn; icon: "󰅶"; label: "Caffeine"
                            onToggled: root._caffeineToggle()
                        }
                    }
                    Component { id: cFocus
                        TglBtn {
                            on: ShellState.focusMode
                            icon: ShellState.focusMode ? "󱃕" : "󰍻"; label: "Focus Mode"
                            onToggled: root._focusToggle()
                        }
                    }
                    Component { id: cDnd
                        TglBtn {
                            on: ShellState.dnd; icon: ShellState.dnd ? "󰂛" : "󰂚"
                            label: "Do Not Disturb"
                            onToggled: root._dndToggle()
                        }
                    }
                    Component { id: cCapture
                        TglBtn {
                            on:    ShellState.screenRecord || ScreenRecService.recording
                            icon:  ScreenRecService.recording ? "⏹" : "󰻂"
                            label: ScreenRecService.recording ? "Recording" : "Screen Capture"
                            onToggled: {
                                if (ScreenRecService.recording) {
                                    ScreenRecService.stopRecording()
                                } else if (ShellState.screenRecord) {
                                    ScreenRecService.cancelSetup()
                                } else {
                                    Popups.closeAll()
                                    ShellState.screenRecord = true
                                }
                            }
                        }
                    }
                    Component { id: cCoding
                        // Mode Coding : thème reposant pour tout le système + lumière chaude ; clic droit = sombre ⇄ clair
                        TglBtn {
                            on: CodingMode.active
                            icon: CodingMode.variant === "light" ? "󰖨" : "󰖔"
                            label: "Coding"
                            sublabel: CodingMode.label + (CodingMode.active ? "" : " · clic droit")
                            onToggled: CodingMode.toggle()
                            onRightClicked: CodingMode.switchVariant()
                        }
                    }
                    Component { id: cFilter
                        // Filter tile — opens picker, does not toggle directly
                        TglBtn {
                            on:       root.currentFilter !== ""
                            icon:     "󱡓"
                            label:    "Filter"
                            sublabel: root.currentFilter !== "" ? root.currentFilter : ""
                            onToggled: root._filterOpen()
                        }
                    }
                    Component { id: cConfig
                        TglBtn {
                            on: Popups.settingsOpen
                            icon: "󰒓"; label: "Config"; sublabel: "Réglages"
                            onToggled: { Popups.closeAll(); Popups.settingsOpen = true }
                        }
                    }
                    Component { id: cNightlight
                        TglBtn {
                            on: root.nightLightOn
                            icon: root.nightLightOn ? "󰖔" : "󰖙"; label: "Night Light"
                            sublabel: root.nightLightOn ? "5600 K" : ""
                            onToggled: root._nightLightToggle()
                        }
                    }
                    Component { id: cHotspot
                        TglBtn {
                            on: root.hotspotOn
                            icon: root.hotspotBusy ? "󰑓" : "󰀂"; label: "Hotspot"
                            sublabel: root.hotspotLabel
                            onToggled: root._hotspotToggle()
                        }
                    }
                    Component { id: cBlur
                        TglBtn {
                            on: root.blurOn
                            icon: root.blurOn ? "󰂵" : "󰂶"; label: "Flou"
                            sublabel: root.blurOn ? "fenêtres" : "coupé"
                            onToggled: root._blurToggle()
                        }
                    }
                    Component { id: cPower
                        TglBtn {
                            on: root.powerProfile === "performance"
                            icon: root.powerProfile === "power-saver" ? "󰾆" : root.powerProfile === "balanced" ? "󰾅" : "󰓅"
                            label: "Énergie"
                            sublabel: root._powerNames[root.powerProfile] || "indisponible"
                            onToggled: if (root.powerProfile !== "") root._powerNext()
                        }
                    }
                    Component { id: cOpacity
                        TglBtn {
                            on: root.transparentOn
                            icon: root.transparentOn ? "󰗘" : "󰗙"; label: "Transparence"
                            sublabel: root.transparentOn ? "fenêtres" : "opaques"
                            onToggled: root._opacityToggle()
                        }
                    }
                    Component { id: cJarvis
                        TglBtn {
                            on: root.jarvisOn
                            icon: "󰚩"; label: "JARVIS"
                            sublabel: root.jarvisOn ? "serveur actif" : "arrêté"
                            onToggled: root._jarvisToggle()
                            onRightClicked: { Popups.closeAll(); root._run([Quickshell.env("HOME") + "/.local/bin/jarvis-panel"]) }
                        }
                    }
                }
            }
        }
    }

    // ── Filter picker popup ───────────────────────────────────────────────────
    // Floats above the bottom-right tile. z:20 renders it over the grid.
    // Anchored bottom-right of the StatCard's inner area.
    Rectangle {
        id: filterPicker
        visible:  root.filterPickerOpen
        z:        20

        onVisibleChanged: {
            if (visible) {
                forceActiveFocus()
            } else {
                root.forceActiveFocus()
            }
        }

        Keys.onEscapePressed: function(event) {
            root.filterPickerOpen = false
            event.accepted = true // <--- Prevents the dashboard from closing
        }

        anchors {
            right:        parent.right
            bottom:       parent.bottom
            rightMargin:  12
            bottomMargin: 12
        }

        width:  180
        // Height fits "Off" row + all shader rows, capped at 280
        height: Math.min(280, pickerCol.implicitHeight + 16)
        radius: Appearance.cornerRadius

        color: Qt.rgba(
            Math.min(1, Appearance.background.r + 0.05),
            Math.min(1, Appearance.background.g + 0.05),
            Math.min(1, Appearance.background.b + 0.05),
            0.98)
        border.color: Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.10)
        border.width: 1

        // Subtle entrance scale + fade
        opacity: root.filterPickerOpen ? 1 : 0
        scale:   root.filterPickerOpen ? 1 : 0.95
        Behavior on opacity { NumberAnimation { duration: Appearance.dur(140); easing.type: Easing.OutCubic } }
        Behavior on scale   { NumberAnimation { duration: Appearance.dur(140); easing.type: Easing.OutCubic } }
        transformOrigin: Item.BottomRight

        // Dismiss when clicking outside the picker
        MouseArea {
            anchors.fill: parent
            // Swallow clicks so they don't fall through to tiles below
            onClicked: {} // intentionally empty — keeps picker open on internal clicks
        }

        Flickable {
            anchors { fill: parent; margins: 8 }
            contentWidth:   width
            contentHeight:  pickerCol.implicitHeight
            clip:           true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: pickerCol
                width: parent.width
                spacing: 2

                // Header label
                Text {
                    width: parent.width
                    text: "SHADER"
                    font.pixelSize: 9; font.weight: Font.Bold
                    color: Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.55)
                    leftPadding: 4
                    bottomPadding: 4
                }

                // "Off" row — always first
                Rectangle {
                    width:  parent.width
                    height: 28
                    radius: 6
                    property bool isActive: root.currentFilter === ""
                    color: isActive
                        ? Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.14)
                        : offH.hovered ? Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.07) : "transparent"
                    Behavior on color { ColorAnimation { duration: Appearance.dur(100) } }

                    Row {
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 8
                        Text {
                            text:           parent.parent.isActive ? "●" : "○"
                            font.pixelSize: 9
                            color: parent.parent.isActive ? Appearance.active : Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.30)
                            anchors.verticalCenter: parent.verticalCenter
                            Behavior on color { ColorAnimation { duration: Appearance.dur(100) } }
                        }
                        Text {
                            text:           "Off"
                            font.pixelSize: 12
                            color: parent.parent.isActive ? Appearance.active : Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.65)
                            anchors.verticalCenter: parent.verticalCenter
                            Behavior on color { ColorAnimation { duration: Appearance.dur(100) } }
                        }
                    }
                    HoverHandler { id: offH; cursorShape: Qt.PointingHandCursor }
                    TapHandler   { onTapped: root._filterApply("") }
                }

                // Divider
                Rectangle {
                    width: parent.width; height: 1
                    color: Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.07)
                }

                // Shader rows — populated by hyprshade ls
                Repeater {
                    model: root.filterList
                    delegate: Rectangle {
                        required property string modelData
                        property bool isActive: root.currentFilter === modelData

                        width:  pickerCol.width
                        height: 28
                        radius: 6
                        color: isActive
                            ? Qt.rgba(Appearance.active.r, Appearance.active.g, Appearance.active.b, 0.14)
                            : itemH.hovered ? Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.07) : "transparent"
                        Behavior on color { ColorAnimation { duration: Appearance.dur(100) } }

                        Row {
                            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            spacing: 8
                            Text {
                                text:           parent.parent.isActive ? "●" : "○"
                                font.pixelSize: 9
                                color: parent.parent.isActive ? Appearance.active : Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.30)
                                anchors.verticalCenter: parent.verticalCenter
                                Behavior on color { ColorAnimation { duration: Appearance.dur(100) } }
                            }
                            Text {
                                text:           modelData
                                font.pixelSize: 12
                                color: parent.parent.isActive ? Appearance.active : Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.65)
                                anchors.verticalCenter: parent.verticalCenter
                                elide: Text.ElideRight
                                width: pickerCol.width - 38
                                Behavior on color { ColorAnimation { duration: Appearance.dur(100) } }
                            }
                        }
                        HoverHandler { id: itemH; cursorShape: Qt.PointingHandCursor }
                        TapHandler   { onTapped: root._filterApply(modelData) }
                    }
                }

                // Empty state — shown while hyprshade ls is still running
                Text {
                    width:   parent.width
                    visible: root.filterList.length === 0
                    text:    "Loading…"
                    font.pixelSize: 11
                    color:   Qt.rgba(Appearance.text.r, Appearance.text.g, Appearance.text.b, 0.25)
                    horizontalAlignment: Text.AlignHCenter
                    topPadding: 4
                }
            }
        }
    }

    // Tap outside the picker to close it
    TapHandler {
        enabled: root.filterPickerOpen
        onTapped: root.filterPickerOpen = false
    }
}
