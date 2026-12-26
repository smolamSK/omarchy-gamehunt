import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A gamepad in the bar. Click for a keyboard-driven panel of Game Vibes games found on GitHub
// (Browser.qml); right or middle click, or the expand button in the panel, opens the same browser
// full screen like an app (Window.qml). Everything that runs lives in Service.qml.
//
// Glyph is a \u escape (U+F0297 gamepad).
BarWidget {
  id: root
  moduleName: "io.github.smolamsk.gamehunt"

  readonly property string pluginId: "io.github.smolamsk.gamehunt"
  property var hunter: null
  readonly property int updateCount: hunter ? Object.keys(hunter.updates).length : 0

  property bool popupOpen: false
  readonly property bool opened: popupOpen
  function open() { popupOpen = true; if (hunter) hunter.ensureLoaded(); browser.reset() }
  function close() { popupOpen = false }
  function togglePanel() { if (popupOpen) close(); else open() }

  // `omarchy-shell shell summon io.github.smolamsk.gamehunt` does the same.
  function openFullscreen() {
    close()
    Quickshell.execDetached(["omarchy-shell", "shell", "summon", root.pluginId])
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function bindService() {
    if (hunter) return
    var host = bar && bar.shell ? bar.shell : null
    if (!host || typeof host.serviceFor !== "function") return
    hunter = host.serviceFor(root.pluginId) || null
  }
  onBarChanged: bindService()

  Timer {
    interval: 200
    running: root.hunter === null
    repeat: true
    onTriggered: root.bindService()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\uDB80\uDE97"
    active: root.updateCount > 0
    dimmed: !!root.hunter && root.hunter.busy !== "" && !root.popupOpen
    tooltipText: root.popupOpen ? "" : (root.updateCount > 0 ? "Game Hunter: " + root.updateCount + (root.updateCount === 1 ? " game update" : " game updates")
      : "Game Hunter  ·  right click for full screen")
    onPressed: function(b) {
      if (b === Qt.LeftButton) root.togglePanel()
      else root.openFullscreen()
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    focusTarget: browser.searchField
    contentWidth: panel.fittedContentWidth(Style.space(800))
    contentHeight: panel.fittedContentHeight(Style.space(640))

    Browser {
      id: browser
      anchors.fill: parent
      hunter: root.hunter
      foreground: root.bar ? root.bar.foreground : Commons.Color.foreground
      fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
      onCloseRequested: root.close()
      onExpandRequested: root.openFullscreen()
    }
  }
}
