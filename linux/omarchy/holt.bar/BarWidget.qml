// holt in the Omarchy bar: the Linux counterpart of HoltBar (macOS).
//
// The bar shows the holt hexagon with the number of running workers and of tasks that need you
// (the icon turns urgent when something needs you). Clicking opens holt's panel, built from the
// same parts as Omarchy's Wi-Fi, Bluetooth and audio panels (Panel, KeyboardPanel, PanelHero,
// CursorSurface rows), so it opens, closes, morphs into its neighbours (Tab) and takes the
// keyboard the way they do. Everything comes from `holt dash --json`; actions open holt in
// Omarchy's floating terminal, so nothing runs behind your back.
//
// Keys in the panel: ↑/↓ (j/k) move, Enter opens, r refreshes, d opens the dashboard, Esc closes,
// Tab moves to the next panel on the bar. Colours, fonts, spacing and motion come from the Omarchy
// theme, the language from Setup > Region. All text from holt is shown as plain text.
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  moduleName: "holt.bar"
  ipcTarget: "holt.bar"
  manageIpc: false
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property string holtBin: Quickshell.env("HOME") + "/.local/bin/holt"
  property var dash: null
  property string lastError: ""
  property bool missing: false
  property bool loadedOnce: false
  property var seenAttention: ({})

  readonly property var summary: dash && dash.summary ? dash.summary : ({})
  readonly property int running: summary.running || 0
  readonly property int attentionCount: summary.attention || 0
  readonly property var attention: dash && dash.attention ? dash.attention.slice(0, 8) : []
  readonly property var jobs: dash && dash.jobs ? dash.jobs.filter(j => j.state === "working").slice(0, 8) : []
  // Interactive agent sessions holt sees (Claude Code today), busy ones first.
  readonly property var sessions: dash && dash.sessions ? dash.sessions.slice(0, 8) : []
  readonly property var accounts: dash && dash.accounts ? dash.accounts.slice(0, 12) : []
  readonly property var machines: dash && dash.machines ? dash.machines.slice(0, 6) : []
  readonly property bool showMachines: machines.length > 1 || (machines.length === 1 && !machines[0].reachable)
  readonly property int warnAmber: dash && dash.config ? (Number(dash.config.warn_amber) || 50) : 50
  readonly property int warnRed: dash && dash.config ? (Number(dash.config.warn_red) || 80) : 80

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property string hexagon: "\u{F06E1}"

  // ---------- keyboard cursor ----------
  // One flat list of what the cursor can land on: tasks that need you, running workers, then the
  // two actions at the bottom. The mouse moves the same cursor, so only one row is ever lit.
  property bool cursorActive: false
  property int cursorIndex: 0
  readonly property var targets: {
    const t = []
    for (let i = 0; i < attention.length; i++) t.push("att:" + i)
    for (let i = 0; i < jobs.length; i++) t.push("job:" + i)
    t.push("act:dash", "act:refresh")
    return t
  }
  readonly property string cursorKey: cursorActive ? (targets[Math.max(0, Math.min(cursorIndex, targets.length - 1))] || "") : ""

  function setCursor(key) {
    const i = targets.indexOf(key)
    if (i < 0) return
    cursorActive = true
    cursorIndex = i
  }
  function moveCursor(dy) {
    cursorIndex = Math.max(0, Math.min(targets.length - 1, cursorIndex + dy))
    scrollCursorIntoView()
  }
  function activate(key) {
    if (key.indexOf("att:") === 0) openTerminal(resultCommand(attention[Number(key.slice(4))] || {}))
    else if (key.indexOf("job:") === 0) openTerminal(root.holtBin + " dash")
    else if (key === "act:dash") openTerminal(root.holtBin + " dash")
    else if (key === "act:refresh") refresh()
  }
  function scrollCursorIntoView() {
    const c = panel.loadedContent
    if (!c || !c.panelFlick) return
    Qt.callLater(function() {
      const item = c.rowFor(root.cursorKey)
      const flick = c.panelFlick
      if (!item) return
      const margin = Style.space(6)
      const top = item.mapToItem(flick.contentItem, 0, 0).y
      const bottom = top + item.height
      const maxY = Math.max(0, flick.contentHeight - flick.height)
      if (top < flick.contentY + margin) flick.contentY = Math.max(0, top - margin)
      else if (bottom > flick.contentY + flick.height - margin) flick.contentY = Math.min(maxY, bottom + margin - flick.height)
    })
  }

  onOpenedChanged: if (opened) {
    cursorActive = false
    cursorIndex = 0
    refresh()
    if (panel.loadedContent && panel.loadedContent.panelFlick) panel.loadedContent.panelFlick.contentY = 0
    Qt.callLater(function() { if (panel.loadedContent) panel.loadedContent.forceActiveFocus() })
  }
  onTargetsChanged: if (cursorIndex >= targets.length) cursorIndex = Math.max(0, targets.length - 1)

  // `omarchy-shell shell toggle holt.bar` (a hotkey) opens the copy on the focused monitor through
  // open/close/opened; `omarchy-shell holt.bar refresh` re-reads holt on every monitor (holt wait
  // --notify runs it).
  ShellIpc {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): void { root.broadcast("refresh") }
  }

  // Run `method` on this widget's copy on every monitor.
  function broadcast(method) {
    const items = bar && typeof bar.moduleWidgets === "function" ? bar.moduleWidgets(moduleName) : [root]
    for (let i = 0; i < items.length; i++) {
      if (items[i] && typeof items[i][method] === "function") items[i][method]()
    }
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
        const args = ["omarchy-notification-send", "-g", root.hexagon,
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
  function pct(v) { return (v === null || v === undefined || isNaN(Number(v))) ? "?" : Commons.I18n.formatNumber(Math.round(Number(v))) + "%" }
  function levelColor(v) {
    if (v === null || v === undefined || isNaN(Number(v))) return root.dim
    if (Number(v) >= warnRed) return Commons.Color.urgent
    if (Number(v) >= warnAmber) return Commons.Color.warning
    return root.foreground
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
    interval: root.running > 0 || root.opened ? 20000 : Math.max(15, Number(root.setting("refreshIntervalSec", 60)) || 60) * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---------- the bar ----------
  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.hexagon
    labelText: (root.running > 0 ? "\u{F040C}" + Commons.I18n.formatNumber(root.running) : "")
               + (root.running > 0 && root.attentionCount > 0 ? " " : "")
               + (root.attentionCount > 0 ? "\u{F0028}" + Commons.I18n.formatNumber(root.attentionCount) : "")
    active: root.attentionCount > 0
    dimmed: root.missing
    tooltipText: root.opened ? "" : root.missing ? strings.t("tooltip.missing")
                 : (root.running + root.attentionCount === 0 ? strings.t("tooltip.idle")
                    : strings.t("tooltip.busy").arg(root.running).arg(root.attentionCount))
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) { root.refresh(); return }
      if (mouseButton === Qt.MiddleButton) { root.openTerminal(root.holtBin + " dash"); return }
      root.toggle()
    }
  }

  // ---------- the panel ----------
  component Label: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }
  component Meta: Label {
    color: root.dim
    font.pixelSize: Style.font.caption
  }
  // A usage meter: thin track, fill in the level's colour, as the dropbox panel draws its bar.
  component Meter: Item {
    property var value: null
    implicitWidth: Style.space(52)
    implicitHeight: Math.max(Style.space(4), Math.round(Style.spacing.controlHeight * 0.14))
    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: Qt.alpha(root.foreground, 0.15)
    }
    Rectangle {
      height: parent.height
      radius: height / 2
      width: (value === null || value === undefined || isNaN(Number(value))) ? 0
             : Math.max(value > 0 ? parent.height : 0, parent.width * Math.max(0, Math.min(100, Number(value))) / 100)
      color: root.levelColor(value)
      Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
    }
  }
  // A row the cursor can land on: glyph, title, one line of detail.
  component TaskRow: CursorSurface {
    id: taskRow
    property string key: ""
    property string glyph: ""
    property color glyphColor: root.foreground
    property string title: ""
    property string detail: ""
    property string detail2: ""
    hasCursor: root.cursorKey === key
    foreground: root.foreground
    implicitHeight: rowCol.implicitHeight + Style.spacing.rowPaddingX

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: root.setCursor(taskRow.key)
      onClicked: root.activate(taskRow.key)
    }
    Label {
      id: rowGlyph
      anchors.left: parent.left
      anchors.leftMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      text: taskRow.glyph
      color: taskRow.glyphColor
      font.pixelSize: Style.font.icon
      elide: Text.ElideNone
    }
    Column {
      id: rowCol
      anchors.left: rowGlyph.right
      anchors.leftMargin: Style.space(10)
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(1)
      Label { width: parent.width; text: taskRow.title }
      Meta { width: parent.width; text: taskRow.detail; visible: text !== "" }
      Meta { width: parent.width; text: taskRow.detail2; visible: text !== "" }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(400))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(600))

    content: PanelKeyCatcher {
      id: keyCatcher
      property alias panelFlick: panelFlick
      function rowFor(key) {
        if (key.indexOf("att:") === 0) return attRepeater.itemAt(Number(key.slice(4)))
        if (key.indexOf("job:") === 0) return jobRepeater.itemAt(Number(key.slice(4)))
        if (key === "act:dash" || key === "act:refresh") return actions
        return null
      }
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; root.scrollCursorIntoView(); return }
        if (dy !== 0) root.moveCursor(dy)
        else if (dx !== 0 && root.cursorKey.indexOf("act:") === 0) root.setCursor(dx > 0 ? "act:refresh" : "act:dash")
      }
      onActivateRequested: if (root.cursorActive) root.activate(root.cursorKey)
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(t) {
        if (t === "r" || t === "R") root.refresh()
        else if (t === "d" || t === "D") root.openTerminal(root.holtBin + " dash")
      }

      Flickable {
        id: panelFlick
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height
        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: column
          width: panelFlick.width
          spacing: Style.space(14)

          // ---------- hero: hexagon · holt · summary ----------
          PanelHero {
            width: parent.width
            title: strings.t("title")
            meta: root.missing ? strings.t("tooltip.missing")
                  : root.lastError !== "" ? strings.t("error").arg(root.lastError)
                  : strings.t("summary").arg(root.summary.accounts || 0).arg(root.running).arg(root.attentionCount)
            detail: root.dash && root.dash.version ? "v" + root.clean(root.dash.version) : ""
            foreground: root.foreground
            fontFamily: root.fontFamily
            iconOpacity: root.missing ? 0.5 : 1.0
            iconComponent: Component {
              Label {
                text: root.hexagon
                color: root.attentionCount > 0 ? Commons.Color.urgent : root.foreground
                font.pixelSize: Style.font.display
                elide: Text.ElideNone
              }
            }
          }

          // ---------- needs you ----------
          PanelSeparator { foreground: root.foreground; visible: root.attention.length > 0 }
          Column {
            visible: root.attention.length > 0
            width: parent.width
            spacing: Style.space(4)
            PanelSectionHeader {
              text: strings.t("section.attention")
              foreground: root.foreground
              fontFamily: root.fontFamily
              bottomPadding: Style.space(6)
            }
            Repeater {
              id: attRepeater
              model: root.attention
              TaskRow {
                required property var modelData
                required property int index
                width: parent.width
                key: "att:" + index
                glyph: modelData.status === "review" ? "\u{F012C}" : "\u{F0028}"
                glyphColor: modelData.status === "review" ? Commons.Color.accent : Commons.Color.warning
                title: root.clean(modelData.id) + "  " + root.clean(modelData.title)
                detail: root.clean(String(modelData.status).toUpperCase()) + " · " + root.clean(modelData.repo) + " · " + root.clean(modelData.account)
              }
            }
          }

          // ---------- running ----------
          PanelSeparator { foreground: root.foreground }
          Column {
            width: parent.width
            spacing: Style.space(4)
            PanelSectionHeader {
              text: strings.t("section.running")
              foreground: root.foreground
              fontFamily: root.fontFamily
              bottomPadding: Style.space(6)
            }
            Meta {
              visible: root.jobs.length === 0
              width: parent.width
              text: strings.t("nothing")
              font.pixelSize: Style.font.body
              horizontalAlignment: Text.AlignHCenter
            }
            Repeater {
              id: jobRepeater
              model: root.jobs
              TaskRow {
                required property var modelData
                required property int index
                width: parent.width
                key: "job:" + index
                glyph: "\u{F040C}"
                title: root.clean(modelData.task) + "  " + root.clean(modelData.title)
                detail: root.clean(modelData.repo) + " · " + root.clean(modelData.account) + " @ " + root.clean(modelData.machine)
                        + (modelData.model ? " · " + root.clean(modelData.model) : "")
                detail2: modelData.activity ? root.clean(modelData.activity) : strings.t("starting")
              }
            }
          }

          // ---------- sessions: agents you run yourself ----------
          PanelSeparator { foreground: root.foreground; visible: root.sessions.length > 0 }
          Column {
            visible: root.sessions.length > 0
            width: parent.width
            spacing: Style.space(8)
            PanelSectionHeader {
              text: strings.t("section.sessions")
              foreground: root.foreground
              fontFamily: root.fontFamily
              bottomPadding: Style.space(2)
            }
            Repeater {
              model: root.sessions
              Item {
                id: sessRow
                required property var modelData
                readonly property bool busy: modelData.status === "busy"
                width: parent.width
                implicitHeight: sessCol.implicitHeight
                Label {
                  id: sessGlyph
                  anchors.left: parent.left
                  anchors.leftMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  text: sessRow.busy ? "\u{F040C}" : "\u{F03E5}"
                  color: sessRow.busy ? Commons.Color.accent : root.dim
                  font.pixelSize: Style.font.icon
                  elide: Text.ElideNone
                }
                Column {
                  id: sessCol
                  anchors.left: sessGlyph.right
                  anchors.leftMargin: Style.space(10)
                  anchors.right: sessState.left
                  anchors.rightMargin: Style.space(10)
                  spacing: Style.space(1)
                  Label { width: parent.width; text: root.clean(sessRow.modelData.name) || strings.t("session.unnamed") }
                  Meta {
                    width: parent.width
                    text: root.clean(sessRow.modelData.dir) + (root.showMachines ? " @ " + root.clean(sessRow.modelData.machine) : "")
                  }
                }
                Meta {
                  id: sessState
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  text: sessRow.busy ? strings.t("session.busy") : strings.t("session.idle")
                  color: sessRow.busy ? Commons.Color.accent : root.dim
                  font.pixelSize: Style.font.bodySmall
                }
              }
            }
          }

          // ---------- accounts ----------
          PanelSeparator { foreground: root.foreground }
          Column {
            width: parent.width
            spacing: Style.space(8)
            PanelSectionHeader {
              text: strings.t("section.accounts")
              foreground: root.foreground
              fontFamily: root.fontFamily
              bottomPadding: Style.space(2)
            }
            Repeater {
              model: root.accounts
              Item {
                id: acctRow
                required property var modelData
                readonly property bool out: modelData.signed_in === false
                readonly property bool noUsage: modelData.five_hour === null && modelData.seven_day === null
                width: parent.width
                implicitHeight: Math.max(acctName.implicitHeight, meters.implicitHeight)

                Column {
                  id: acctName
                  anchors.left: parent.left
                  anchors.right: meters.left
                  anchors.rightMargin: Style.space(10)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(1)
                  Label {
                    width: parent.width
                    text: root.clean(acctRow.modelData.account)
                    font.bold: acctRow.modelData.default === true
                    color: acctRow.modelData.level === "limit" ? Commons.Color.urgent : root.foreground
                  }
                  Meta {
                    width: parent.width
                    text: [acctRow.modelData.role === "both" ? "" : root.clean(acctRow.modelData.role),
                           acctRow.modelData.default === true ? strings.t("default") : "",
                           root.clean(acctRow.modelData.email)].filter(s => s !== "").join(" · ")
                    visible: text !== ""
                  }
                }

                Row {
                  id: meters
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(6)
                  Meta {
                    visible: acctRow.out || acctRow.noUsage
                    text: acctRow.out ? strings.t("signedOut") : strings.t("unknown")
                    color: acctRow.out ? Commons.Color.urgent : root.dim
                    font.pixelSize: Style.font.bodySmall
                  }
                  Repeater {
                    model: acctRow.out || acctRow.noUsage ? [] : [["5h", acctRow.modelData.five_hour], ["7d", acctRow.modelData.seven_day]]
                    Row {
                      required property var modelData
                      spacing: Style.space(4)
                      Meta { text: modelData[0]; anchors.verticalCenter: parent.verticalCenter }
                      Meter { value: modelData[1]; anchors.verticalCenter: parent.verticalCenter }
                      Label {
                        width: Style.space(38)
                        text: root.pct(modelData[1])
                        color: root.levelColor(modelData[1])
                        font.pixelSize: Style.font.bodySmall
                        horizontalAlignment: Text.AlignRight
                        anchors.verticalCenter: parent.verticalCenter
                      }
                    }
                  }
                }
              }
            }
          }

          // ---------- machines (only when there is more than this one, or it is down) ----------
          PanelSeparator { foreground: root.foreground; visible: root.showMachines }
          Column {
            visible: root.showMachines
            width: parent.width
            spacing: Style.space(4)
            PanelSectionHeader {
              text: strings.t("section.machines")
              foreground: root.foreground
              fontFamily: root.fontFamily
              bottomPadding: Style.space(6)
            }
            Repeater {
              model: root.showMachines ? root.machines : []
              Label {
                required property var modelData
                width: parent.width
                font.pixelSize: Style.font.bodySmall
                color: modelData.reachable ? root.foreground : Commons.Color.urgent
                text: modelData.reachable
                      ? strings.t("machine.up").arg(root.clean(modelData.name)).arg(modelData.running || 0).arg(modelData.slots || 0)
                          .arg(Commons.I18n.formatNumber((Number(modelData.mem_free_mb) || 0) / 1024, 1))
                      : strings.t("machine.down").arg(root.clean(modelData.name))
              }
            }
          }

          // ---------- actions ----------
          PanelSeparator { foreground: root.foreground }
          Row {
            id: actions
            width: parent.width
            spacing: Style.space(8)
            Button {
              width: (parent.width - parent.spacing) / 2
              text: strings.t("action.dash")
              iconText: "\u{F056E}"
              bordered: true
              hasCursor: root.cursorKey === "act:dash"
              foreground: root.foreground
              fontFamily: root.fontFamily
              tooltipText: strings.t("hint.dash")
              onHovered: function(on) { if (on) root.setCursor("act:dash") }
              onClicked: root.activate("act:dash")
            }
            Button {
              width: (parent.width - parent.spacing) / 2
              text: strings.t("action.refresh")
              iconText: "\u{F0450}"
              iconSpinning: dashProc.running
              bordered: true
              hasCursor: root.cursorKey === "act:refresh"
              foreground: root.foreground
              fontFamily: root.fontFamily
              tooltipText: strings.t("hint.refresh")
              onHovered: function(on) { if (on) root.setCursor("act:refresh") }
              onClicked: root.activate("act:refresh")
            }
          }
        }
      }
    }
  }
}
