// holt in the Omarchy bar: the Linux counterpart of HoltBar (macOS).
//
// The bar shows the holt hexagon, the number of running workers and the number of tasks that need
// you (in the urgent colour). Clicking opens a card with what needs you, what is running, every
// account's 5-hour and weekly usage, and the machines. Everything comes from `holt dash --json`;
// actions open holt in Omarchy's floating terminal, so nothing runs behind your back.
//
// Colours come from the Omarchy theme (accent, warning, urgent, muted), so `omarchy theme set`
// restyles it live. All text from holt is shown as plain text.
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "holt.bar"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string holtBin: Quickshell.env("HOME") + "/.local/bin/holt"
  property var dash: null
  property string lastError: ""
  property bool missing: false
  property bool popupOpen: false
  property bool loadedOnce: false
  property var seenAttention: ({})

  readonly property var summary: dash && dash.summary ? dash.summary : ({})
  readonly property int running: summary.running || 0
  readonly property int attentionCount: summary.attention || 0
  readonly property var attention: dash && dash.attention ? dash.attention.slice(0, 8) : []
  readonly property var jobs: dash && dash.jobs ? dash.jobs.filter(j => j.state === "working").slice(0, 8) : []
  readonly property var accounts: dash && dash.accounts ? dash.accounts.slice(0, 12) : []
  readonly property var machines: dash && dash.machines ? dash.machines.slice(0, 6) : []
  readonly property int warnAmber: dash && dash.config ? (Number(dash.config.warn_amber) || 50) : 50
  readonly property int warnRed: dash && dash.config ? (Number(dash.config.warn_red) || 80) : 80

  // open/close/opened let the shell route `omarchy-shell shell toggle holt.bar ""` (a hotkey) to the
  // copy on the focused monitor.
  readonly property bool opened: popupOpen
  function open() { popupOpen = true; refresh() }
  function close() { popupOpen = false }
  function toggle() { if (popupOpen) close(); else open() }

  // omarchy-shell holt.bar refresh: every monitor's copy re-reads holt now (holt wait --notify runs it).
  ShellIpc {
    target: "holt.bar"
    function refresh(): void { root.broadcast("refresh") }
  }

  // ---------- data ----------
  function refresh() {
    if (!dashProc.running) dashProc.running = true
  }

  function applyDash(text) {
    if (text.length > 2000000) { lastError = "output too large"; return }
    let parsed
    try { parsed = JSON.parse(text) } catch (e) { lastError = "not JSON"; return }
    if (!parsed || typeof parsed !== "object") { lastError = "not JSON"; return }
    lastError = ""
    missing = false
    notifyNew(parsed.attention || [])
    dash = parsed
    loadedOnce = true
  }

  // A task that newly needs you gets one notification; the first load after start only remembers.
  function notifyNew(list) {
    const now = {}
    for (const t of list) {
      const key = String(t.repo) + "/" + String(t.id) + "/" + String(t.status)
      now[key] = true
      if (loadedOnce && !seenAttention[key]) {
        const cmd = resultCommand(t)
        const args = ["omarchy-notification-send", "-g", "\u{F06E1}",
                      strings.t("notify.title").arg(clean(t.id)),
                      clean(String(t.status).toUpperCase() + " · " + (t.title || "") + " · " + (t.repo || ""))]
        if (cmd !== "") args.push("--exec", "omarchy-launch-floating-terminal-with-presentation", cmd)
        notifyProc.command = args
        notifyProc.running = true
      }
    }
    seenAttention = now
  }

  // ---------- helpers ----------
  function clean(s) { return String(s === undefined || s === null ? "" : s).replace(/[<>&\u0000-\u001f]/g, " ").slice(0, 200) }
  function pct(v) { return (v === null || v === undefined || isNaN(Number(v))) ? "?" : Math.round(Number(v)) + "%" }
  function levelColor(v) {
    if (v === null || v === undefined || isNaN(Number(v))) return Commons.Color.muted
    if (Number(v) >= warnRed) return Commons.Color.urgent
    if (Number(v) >= warnAmber) return Commons.Color.warning
    return Commons.Color.popups.text
  }
  // Only plain task ids and plain absolute paths reach the terminal's shell command.
  function safeId(s) { return /^t[0-9]{1,4}$/.test(String(s)) }
  function safePath(s) { return /^\/[A-Za-z0-9._\/+@-]{0,400}$/.test(String(s)) && String(s).indexOf("..") < 0 }
  function resultCommand(t) {
    if (!safeId(t.id) || !safePath(t.root)) return ""
    return "cd '" + t.root + "' && " + root.holtBin + " result " + t.id + " && echo && " + root.holtBin + " task show " + t.id
  }
  function openTerminal(cmd) {
    if (cmd === "") return
    termProc.command = ["omarchy-launch-floating-terminal-with-presentation", cmd]
    termProc.running = true
    root.close()
  }

  // ---------- processes and timers ----------
  Process {
    id: dashProc
    command: [root.holtBin, "dash", "--json"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.applyDash(text) }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") console.warn("holt.bar", text.trim().slice(0, 300)) }
    onExited: function(code) {
      if (code === 127) root.missing = true
      else if (code !== 0) root.lastError = "exit " + code
    }
  }
  Process { id: termProc }
  Process { id: notifyProc }

  Timer {
    interval: root.running > 0 ? 20000 : Math.max(15, Number(root.setting("refreshIntervalSec", 60)) || 60) * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---------- the bar ----------
  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.attentionCount > 0
    dimmed: root.missing
    text: "\u{F06E1}"
          + (root.running > 0 ? "  \u{F040C} " + root.running : "")
          + (root.attentionCount > 0 ? "  \u{F0028} " + root.attentionCount : "")
    tooltipText: root.missing ? strings.t("tooltip.missing")
                 : (root.running + root.attentionCount === 0 ? strings.t("tooltip.idle")
                    : strings.t("tooltip.busy").arg(root.running).arg(root.attentionCount))
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) { root.refresh(); return }
      if (mouseButton === Qt.MiddleButton) { root.openTerminal(root.holtBin + " dash"); return }
      root.toggle()
    }
  }

  // ---------- the card ----------
  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }
  component Section: Label {
    font.pixelSize: Style.font.caption
    font.bold: true
    color: Commons.Color.accent
    topPadding: Style.space(6)
  }
  component Dim: Label {
    font.pixelSize: Style.font.bodySmall
    opacity: 0.7
  }
  // A usage meter: thin track, fill in the level's colour.
  component Meter: Item {
    property var value: null
    implicitWidth: Style.space(44)
    implicitHeight: Style.space(4)
    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: Commons.Color.popups.text
      opacity: 0.15
    }
    Rectangle {
      height: parent.height
      radius: height / 2
      width: (value === null || value === undefined || isNaN(Number(value))) ? 0
             : parent.width * Math.max(0, Math.min(100, Number(value))) / 100
      color: root.levelColor(value)
      Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(380))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(4)

      Label { text: strings.t("title"); font.pixelSize: Style.font.title; font.bold: true }
      Dim {
          width: parent.width
          text: root.missing ? strings.t("tooltip.missing")
                : root.lastError !== "" ? strings.t("error").arg(root.lastError)
                : strings.t("summary").arg(root.summary.accounts || 0).arg(root.running).arg(root.attentionCount)
      }

      // Needs you
      Section { text: strings.t("section.attention"); visible: root.attention.length > 0 }
      Repeater {
        model: root.attention
        delegate: Item {
          required property var modelData
          width: column.width
          height: attCol.implicitHeight + Style.space(4)
          Rectangle {
            anchors.fill: parent
            radius: Style.space(4)
            color: Commons.Color.popups.text
            opacity: attMouse.containsMouse ? 0.08 : 0
          }
          Column {
            id: attCol
            x: Style.space(4); y: Style.space(2)
            width: parent.width - Style.space(8)
            Label {
              width: parent.width
              text: root.clean(modelData.id) + "  " + root.clean(String(modelData.status).toUpperCase()) + "  " + root.clean(modelData.title)
              color: modelData.status === "review" ? Commons.Color.accent : Commons.Color.warning
            }
            Dim { width: parent.width; text: root.clean(modelData.repo) + " · " + root.clean(modelData.account) }
          }
          MouseArea {
            id: attMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openTerminal(root.resultCommand(modelData))
          }
        }
      }

      // Running
      Section { text: strings.t("section.running") }
      Dim { text: strings.t("nothing"); visible: root.jobs.length === 0 }
      Repeater {
        model: root.jobs
        delegate: Column {
          required property var modelData
          width: column.width
          Label { width: parent.width; text: root.clean(modelData.task) + "  " + root.clean(modelData.title) }
          Dim {
            width: parent.width
            text: root.clean(modelData.repo) + " · " + root.clean(modelData.account) + " @ " + root.clean(modelData.machine)
                  + (modelData.model ? " · " + root.clean(modelData.model) : "")
          }
          Dim { width: parent.width; text: modelData.activity ? root.clean(modelData.activity) : strings.t("starting") }
        }
      }

      // Accounts
      Section { text: strings.t("section.accounts") }
      Repeater {
        model: root.accounts
        delegate: Row {
          required property var modelData
          readonly property bool out: modelData.signed_in === false
          width: column.width
          spacing: Style.space(6)
          Label {
            width: Style.space(96)
            text: root.clean(modelData.account)
            font.bold: modelData.default === true
            color: modelData.level === "limit" ? Commons.Color.urgent : Commons.Color.popups.text
          }
          Dim { width: Style.space(44); text: modelData.role === "both" ? "" : root.clean(modelData.role) }
          Dim {
            visible: out || (modelData.five_hour === null && modelData.seven_day === null)
            text: out ? strings.t("signedOut") : strings.t("unknown")
            color: out ? Commons.Color.urgent : Commons.Color.popups.text
          }
          Row {
            visible: !out && !(modelData.five_hour === null && modelData.seven_day === null)
            spacing: Style.space(4)
            Dim { text: "5h"; anchors.verticalCenter: parent.verticalCenter }
            Meter { value: modelData.five_hour; anchors.verticalCenter: parent.verticalCenter }
            Label { width: Style.space(34); text: root.pct(modelData.five_hour); color: root.levelColor(modelData.five_hour); horizontalAlignment: Text.AlignRight }
            Dim { text: "7d"; anchors.verticalCenter: parent.verticalCenter }
            Meter { value: modelData.seven_day; anchors.verticalCenter: parent.verticalCenter }
            Label { width: Style.space(34); text: root.pct(modelData.seven_day); color: root.levelColor(modelData.seven_day); horizontalAlignment: Text.AlignRight }
          }
        }
      }

      // Machines
      Section { text: strings.t("section.machines"); visible: root.machines.length > 1 || (root.machines.length === 1 && !root.machines[0].reachable) }
      Repeater {
        model: (root.machines.length > 1 || (root.machines.length === 1 && !root.machines[0].reachable)) ? root.machines : []
        delegate: Dim {
          required property var modelData
          width: column.width
          color: modelData.reachable ? Commons.Color.popups.text : Commons.Color.urgent
          text: modelData.reachable
                ? strings.t("machine.up").arg(root.clean(modelData.name)).arg(modelData.running || 0).arg(modelData.slots || 0)
                    .arg(Commons.I18n.formatNumber((Number(modelData.mem_free_mb) || 0) / 1024, 1))
                : strings.t("machine.down").arg(root.clean(modelData.name))
        }
      }

      Item { width: 1; height: Style.space(4) }
      Row {
        spacing: Style.space(6)
        Button { text: strings.t("action.dash"); bordered: true; onClicked: root.openTerminal(root.holtBin + " dash") }
        Button { text: strings.t("action.refresh"); bordered: true; onClicked: root.refresh() }
      }
    }
  }
}
