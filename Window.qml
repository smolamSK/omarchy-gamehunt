import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Game Hunter as a full-screen window: the same Browser as the bar panel, filling the screen.
// Open with `omarchy-shell shell summon io.github.smolamsk.gamehunt` (or toggle). Esc clears the
// search and then closes; the button at the top right goes back to the bar.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property var service: null

  property bool opened: false
  readonly property string pluginId: (manifest && manifest.id) || "io.github.smolamsk.gamehunt"
  readonly property var hunter: service || (shell && typeof shell.serviceFor === "function" ? shell.serviceFor(pluginId) : null)

  function open(payloadJson) {
    root.opened = true
    browser.reset()
    if (root.hunter) root.hunter.ensureLoaded()
    Qt.callLater(function() { browser.searchField.forceActiveFocus() })
  }

  function close() { root.opened = false }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  PanelWindow {
    id: window
    visible: root.opened
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "omarchy-gamehunt"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    Rectangle { anchors.fill: parent; color: Commons.Color.menu.scrim }
    MouseArea { anchors.fill: parent; onClicked: root.dismiss() }

    BorderSurface {
      id: card
      anchors.fill: parent
      anchors.margins: Style.gapsOut
      radius: Style.cornerRadius
      color: Commons.Color.menu.background
      borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.menu.border, Math.max(1, Style.space(2)))
      padding: Style.spacing.panelPadding

      // Keeps clicks inside the card from reaching the scrim.
      MouseArea { anchors.fill: parent; onClicked: browser.searchField.forceActiveFocus() }

      Browser {
        id: browser
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset
        hunter: root.hunter
        fullscreen: true
        foreground: Commons.Color.menu.text
        fontFamily: Style.font.menuFamily
        onCloseRequested: root.dismiss()
      }
    }
  }
}
