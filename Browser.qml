import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The Game Hunter browser: search, categories, sort, screenshot cards, Check / Add / Play / Remove.
// One component shown in two places: the bar panel (Widget.qml) and the full-screen window
// (Window.qml). The host passes the service and its colours and handles closeRequested and
// expandRequested. Everything that runs lives in Service.qml.
//
// Keys: type to search, arrows move, Enter checks / adds / plays, Tab next category, Esc clears
// the search and then asks the host to close.
//
// Glyphs are \u escapes (U+F0450 refresh, U+F0293 fullscreen, U+F0294 fullscreen-exit,
// U+F03CC open-in-new).
Item {
  id: root

  property var hunter: null
  property color foreground: Commons.Color.popups.text
  property string fontFamily: Style.font.family
  property bool fullscreen: false
  property alias searchField: filterInput

  signal closeRequested()
  signal expandRequested()

  readonly property var games: hunter ? hunter.games : []
  readonly property var installed: hunter ? hunter.installed : []
  readonly property var updates: hunter ? hunter.updates : ({})
  readonly property var checks: hunter ? hunter.checks : ({})
  readonly property var held: hunter ? hunter.held : ({})
  readonly property string busy: hunter ? hunter.busy : ""
  readonly property string busyTarget: hunter ? hunter.busyTarget : ""
  readonly property string error: hunter ? hunter.error : ""
  readonly property string notice: hunter ? hunter.notice : ""

  property string tab: "browse"        // "browse" | "mine"
  property string query: ""
  property string category: "All"
  property string sortBy: "stars"      // "stars" | "updated" | "name"
  property string confirmRemove: ""    // game name awaiting a second click
  readonly property int columns: Math.max(2, Math.floor(width / Style.space(260)))

  function reset() {
    filterInput.text = ""
    confirmRemove = ""
  }

  // ----------------------------------------------------------- what is shown

  function wordsOf(query) {
    return query.toLowerCase().split(/\s+/).filter(function(w) { return w !== "" })
  }

  // "1-2" is for two players too.
  function playableBy(players, count) {
    var range = players.split("-").map(Number)
    return count >= range[0] && count <= range[range.length - 1]
  }

  function playersText(players) {
    return players === "" ? "" : players.replace("-", "–") + (players === "1" ? " player" : " players")
  }

  function matches(game, words) {
    var hay = (game.name + " " + game.owner + " " + game.description + " " + game.category + " "
               + game.topics.join(" ") + (game.adult !== "" ? " adults" : "")
               + " " + game.input.join(" ") + " " + playersText(game.players) + " " + game.players).toLowerCase()
    var players = game.players
    for (var i = 0; i < words.length; i++) {
      // "2 players" is one question to a game that states its players; for the others it is two words.
      if (players !== "" && /^\d+$/.test(words[i]) && /^players?$/.test(words[i + 1] || "")) {
        if (!playableBy(players, Number(words[i]))) return false
        i++
      } else if (hay.indexOf(words[i]) < 0) return false
    }
    return true
  }

  function filtered(games, query, category, sortBy) {
    var words = wordsOf(query)
    var list = games.filter(function(g) {
      if (category === "Installed" ? g.installedAs === "" : (category !== "All" && g.category !== category)) return false
      return matches(g, words)
    })
    list.sort(function(a, b) {
      if (sortBy === "name") return title(a).localeCompare(title(b))
      if (sortBy === "updated") return a.updated < b.updated ? 1 : a.updated > b.updated ? -1 : 0
      return b.stars - a.stars || title(a).localeCompare(title(b))
    })
    return list
  }

  function categoryList(games) {
    var counts = {}, installed = 0
    games.forEach(function(g) {
      counts[g.category] = (counts[g.category] || 0) + 1
      if (g.installedAs !== "") installed++
    })
    var names = Object.keys(counts).sort(function(a, b) { return counts[b] - counts[a] || a.localeCompare(b) })
    var out = [{ name: "All", count: games.length }]
    names.forEach(function(n) { out.push({ name: n, count: counts[n] }) })
    if (installed > 0) out.push({ name: "Installed", count: installed })
    return out
  }

  readonly property var shown: filtered(games, query, category, sortBy)
  readonly property var categories: categoryList(games)
  readonly property var mine: installed.filter(function(g) {
    var hay = (g.name + " " + g.repo).toLowerCase()
    return wordsOf(root.query).every(function(w) { return hay.indexOf(w) >= 0 })
  })

  // The card under the cursor, whose check result the footer spells out.
  property int cursor: 0
  readonly property var current: cursor >= 0 && cursor < shown.length ? shown[cursor] : null

  onShownChanged: cursor = Math.min(cursor, Math.max(0, shown.length - 1))
  // A category can disappear (the last installed game was removed): don't stay in it.
  onCategoriesChanged: if (!categories.some(function(c) { return c.name === category })) category = "All"
  onTabChanged: confirmRemove = ""
  onQueryChanged: cursor = 0
  onCategoryChanged: cursor = 0
  onSortByChanged: cursor = 0

  function title(game) {
    var n = game.name.replace(/^omarchy-/i, "").replace(/-game$/i, "").replace(/[-_]+/g, " ")
    return n.charAt(0).toUpperCase() + n.slice(1)
  }

  function ago(iso) {
    var t = Date.parse(iso)
    if (isNaN(t)) return ""
    var days = Math.floor((Date.now() - t) / 86400000)
    if (days < 1) return "today"
    if (days < 31) return days + "d ago"
    if (days < 365) return Math.floor(days / 30) + "mo ago"
    return Math.floor(days / 365) + "y ago"
  }

  // Every finding of a check, blockers first. All of them: "Add anyway" is a decision about these.
  function findings(result) {
    if (!result) return ""
    return result.blockers.map(function(s) { return "✗ " + s })
      .concat(result.warnings.map(function(s) { return "! " + s })).join("   ")
  }

  // What the author states about a game: in the checked commit, or else in the list. Only for showing:
  // search and sorting keep to the list, so that a check never moves a card.
  function stated(game, field) {
    var result = checks[game.repo]
    return result && result[field].length ? result[field] : game[field]
  }

  // "1–2 players · gamepad". Keyboard and mouse are no news on a computer, so they are left out.
  function playInfo(game) {
    var news = stated(game, "input").filter(function(w) { return w === "gamepad" || w === "touch" })
    return [playersText(stated(game, "players")), news.join(", ")].filter(function(s) { return s !== "" }).join(" · ")
  }

  // The author's own word, not a finding: it never makes "Add" into "Add anyway" and never stops Enter.
  function adultNote(game) {
    var result = checks[game.repo]
    var why = result ? result.adult : ""
    return why !== "" ? "For adults, the author says: " + why : ""
  }

  // Cards sliding under a pointer that lies still must not take the cursor from the keyboard.
  property real pointerX: -1
  property real pointerY: -1
  function pointerMoved(p) {
    var moved = pointerX >= 0 && (Math.abs(p.x - pointerX) > 1 || Math.abs(p.y - pointerY) > 1)
    if (moved || pointerX < 0) { pointerX = p.x; pointerY = p.y }
    return moved
  }

  function verdict(result) {
    if (!result) return ""
    if (!result.ok) return "✗ blocked"
    if (result.warnings.length) return "! " + result.warnings.length + (result.warnings.length === 1 ? " warning" : " warnings")
    return "✓ looks fine"
  }

  function play(name) {
    if (!/^[a-z0-9][a-z0-9-]*$/.test(name)) return
    Quickshell.execDetached(["omarchy-games-vibes-launch", name])
    root.closeRequested()  // or the game opens behind this
  }

  function openOnGithub(repo) {
    Qt.openUrlExternally("https://github.com/" + repo)
    root.closeRequested()
  }

  Connections {
    target: root.hunter
    function onAdded(name) { root.closeRequested() }
  }

  // Enter on a card: check it first, add it once the check passed, play it when it is installed.
  function primary(game) {
    if (tab !== "browse" || !game || !hunter || busy !== "") return
    var result = checks[game.repo]
    if (game.installedAs !== "") play(game.installedAs)
    else if (!result || !result.ok) hunter.check(game.repo)
    // Enter only adds a clean check; a game with warnings needs a deliberate click on "Add anyway".
    else if (result.warnings.length === 0) hunter.add(game.repo, result.commit)
  }

  function move(dx, dy) {
    if (tab !== "browse" || shown.length === 0) return
    cursor = Math.max(0, Math.min(shown.length - 1, cursor + dx + dy * columns))
    grid.positionViewAtIndex(cursor, GridView.Contain)
  }

  function cycleCategory(direction) {
    var names = categories.map(function(c) { return c.name })
    var at = Math.max(0, names.indexOf(category))
    category = names[(at + direction + names.length) % names.length]
  }

  Item {
    id: keys
    anchors.fill: parent

    // The search line has the keyboard and hands every key here first; what is left is typed.
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) {
        if (root.query !== "") filterInput.text = ""
        else root.closeRequested()
        event.accepted = true
      } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
        if (root.tab === "browse") root.cycleCategory((event.modifiers & Qt.ShiftModifier) || event.key === Qt.Key_Backtab ? -1 : 1)
        event.accepted = true
      } else if (event.key === Qt.Key_Down) { root.move(0, 1); event.accepted = true }
      else if (event.key === Qt.Key_Up) { root.move(0, -1); event.accepted = true }
      else if (event.key === Qt.Key_Left && root.query === "") { root.move(-1, 0); event.accepted = true }
      else if (event.key === Qt.Key_Right && root.query === "") { root.move(1, 0); event.accepted = true }
      else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        // A held key must not run on from the check into the install.
        if (!event.isAutoRepeat) root.primary(root.current)
        event.accepted = true
      }
    }

    // ---------------------------------------------------------------- header
    Item {
      id: header
      width: parent.width
      height: Style.space(34)

      Rectangle {
        id: searchBox
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.4
        height: parent.height
        radius: Style.spacing.labelGap
        color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)

        FilterInput {
          id: filterInput
          anchors.fill: parent
          anchors.leftMargin: Style.space(10)
          anchors.rightMargin: Style.space(10)
          verticalAlignment: TextInput.AlignVCenter
          keyHandler: keys
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          onTextChanged: root.query = text.slice(0, 80)
        }

        Text {
          textFormat: Text.PlainText
          anchors.fill: filterInput
          verticalAlignment: Text.AlignVCenter
          visible: filterInput.text === "" && !filterInput.preeditText
          text: "Search " + (root.tab === "browse" ? root.games.length : root.installed.length) + " games…"
          color: root.foreground
          opacity: 0.55
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }
      }

      Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(4)

        Button {
          text: "★ Stars"
          foreground: root.foreground
          selected: root.sortBy === "stars"
          visible: root.tab === "browse"
          onClicked: root.sortBy = "stars"
        }
        Button {
          text: "Newest"
          foreground: root.foreground
          selected: root.sortBy === "updated"
          visible: root.tab === "browse"
          onClicked: root.sortBy = "updated"
        }
        Button {
          text: "A–Z"
          foreground: root.foreground
          selected: root.sortBy === "name"
          visible: root.tab === "browse"
          onClicked: root.sortBy = "name"
        }
        Button {
          iconText: "\uDB81\uDC50"
          foreground: root.foreground
          enabled: root.busy === ""
          opacity: enabled ? 1 : 0.4
          tooltipText: root.tab === "browse" ? "Search GitHub again" : "Check for newer versions"
          onClicked: root.tab === "browse" ? root.hunter.search(true) : root.hunter.checkUpdates()
        }
        Button {
          text: root.tab === "browse" ? "My games (" + root.installed.length + ")" : "Browse"
          foreground: root.foreground
          onClicked: root.tab = root.tab === "browse" ? "mine" : "browse"
        }
        Button {
          iconText: root.fullscreen ? "\uDB80\uDE94" : "\uDB80\uDE93"
          foreground: root.foreground
          tooltipText: root.fullscreen ? "Back to the bar" : "Open full screen"
          onClicked: root.fullscreen ? root.closeRequested() : root.expandRequested()
        }
      }
    }

    // ------------------------------------------------------------ categories
    Flow {
      id: chips
      anchors.top: header.bottom
      anchors.topMargin: Style.space(8)
      width: parent.width
      spacing: Style.space(4)
      visible: root.tab === "browse"
      height: visible ? implicitHeight : 0

      Repeater {
        model: root.categories

        Button {
          required property var modelData
          text: modelData.name + "  " + modelData.count
          foreground: root.foreground
          selected: root.category === modelData.name
          fontSize: Style.font.bodySmall
          onClicked: root.category = modelData.name
        }
      }
    }

    // --------------------------------------------------------------- browse
    GridView {
      id: grid
      visible: root.tab === "browse"
      anchors.top: chips.bottom
      anchors.topMargin: Style.space(8)
      anchors.bottom: footer.top
      anchors.bottomMargin: Style.space(8)
      width: parent.width
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      cellWidth: Math.floor(width / root.columns)
      cellHeight: Math.round(cellWidth * 0.98)
      currentIndex: root.cursor
      model: root.shown
      highlightFollowsCurrentItem: false

      delegate: Item {
        id: card
        required property var modelData
        required property int index
        readonly property var result: root.checks[modelData.repo]
        readonly property bool here: modelData.installedAs !== ""
        readonly property bool selected: index === root.cursor
        width: grid.cellWidth
        height: grid.cellHeight

        Rectangle {
          anchors.fill: parent
          anchors.margins: Style.space(4)
          radius: Style.spacing.labelGap
          color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, card.selected ? 0.12 : 0.05)
          border.width: card.selected ? 2 : 0
          border.color: Commons.Color.accent
          clip: true

          HoverHandler {
            onPointChanged: if (hovered && root.pointerMoved(point.scenePosition)) root.cursor = card.index
          }

          // The screenshot, or a tile with the game's initial when it has none.
          Item {
            id: shot
            width: parent.width
            height: Math.round(parent.width * 9 / 16)

            Rectangle {
              anchors.fill: parent
              color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)
              visible: image.status !== Image.Ready

              Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: root.title(card.modelData).charAt(0)
                color: root.foreground
                opacity: 0.3
                font.family: root.fontFamily
                font.pixelSize: Style.font.displayLarge
                font.bold: true
              }
            }

            Image {
              id: image
              anchors.fill: parent
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              cache: false
              sourceSize.width: 480
              source: card.modelData.preview !== "" ? "file://" + card.modelData.preview : ""
              opacity: status === Image.Ready ? 1 : 0
              Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
            }

            Rectangle {
              x: Style.space(6)
              y: Style.space(6)
              radius: Style.space(4)
              width: tag.implicitWidth + Style.space(10)
              height: tag.implicitHeight + Style.space(4)
              color: Qt.rgba(0, 0, 0, 0.6)

              Text {
                id: tag
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: card.modelData.category
                color: "white"
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            // In a corner of its own: the top two can meet on a narrow card.
            Rectangle {
              visible: root.stated(card.modelData, "adult") !== ""
              anchors.left: parent.left
              anchors.bottom: parent.bottom
              anchors.margins: Style.space(6)
              radius: Style.space(4)
              width: adultTag.implicitWidth + Style.space(10)
              height: adultTag.implicitHeight + Style.space(4)
              color: Qt.rgba(0, 0, 0, 0.6)

              Text {
                id: adultTag
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: "Adults"
                color: "white"
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }

            Rectangle {
              visible: card.here
              anchors.right: parent.right
              anchors.top: parent.top
              anchors.margins: Style.space(6)
              radius: Style.space(4)
              width: installedTag.implicitWidth + Style.space(10)
              height: installedTag.implicitHeight + Style.space(4)
              color: Commons.Color.accent

              Text {
                id: installedTag
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: "✓ installed"
                color: Commons.Color.background
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
              }
            }
          }

          Column {
            anchors.top: shot.bottom
            anchors.topMargin: Style.space(6)
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Style.space(8)
            spacing: Style.space(2)

            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: root.title(card.modelData)
              elide: Text.ElideRight
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              font.bold: true
            }
            Text {
              textFormat: Text.PlainText
              width: parent.width
              // With players and controls the line is set tighter, and the age is the first to be cut.
              readonly property string info: root.playInfo(card.modelData)
              readonly property string dot: info !== "" ? " · " : "  ·  "
              text: "★ " + card.modelData.stars + dot + card.modelData.owner + (info !== "" ? dot + info : "")
                    + (card.modelData.updated ? dot + root.ago(card.modelData.updated) : "")
              elide: Text.ElideRight
              color: root.foreground
              opacity: 0.6
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: card.modelData.description
              wrapMode: Text.Wrap
              maximumLineCount: 2
              elide: Text.ElideRight
              color: root.foreground
              opacity: 0.8
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }

          Row {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: Style.space(6)
            spacing: Style.space(4)

            Button {
              text: "Play"
              foreground: root.foreground
              visible: card.here
              onClicked: root.play(card.modelData.installedAs)
            }
            Button {
              text: root.confirmRemove === card.modelData.installedAs ? "Sure?" : "Remove"
              foreground: root.foreground
              visible: card.here
              selected: root.confirmRemove === card.modelData.installedAs
              enabled: root.busy === ""
              opacity: enabled ? 1 : 0.4
              onClicked: {
                if (root.confirmRemove === card.modelData.installedAs) {
                  root.confirmRemove = ""
                  root.hunter.remove(card.modelData.installedAs)
                } else root.confirmRemove = card.modelData.installedAs
              }
            }
            Button {
              text: card.result ? "Check again" : "Check"
              foreground: root.foreground
              visible: !card.here && (!card.result || !card.result.ok)
              enabled: root.busy === ""
              opacity: enabled ? 1 : 0.4
              tooltipText: "Look at the repository and the game page without installing"
              onClicked: { root.cursor = card.index; root.hunter.check(card.modelData.repo) }
            }
            Button {
              text: card.result && card.result.warnings.length ? "Add anyway" : "Add"
              foreground: root.foreground
              visible: !card.here && !!card.result && card.result.ok
              enabled: root.busy === ""
              opacity: enabled ? 1 : 0.4
              tooltipText: (root.findings(card.result) ? root.findings(card.result).split("   ").join("\n") + "\n" : "")
                           + (root.adultNote(card.modelData) ? root.adultNote(card.modelData) + "\n" : "")
                           + "Install into ~/Games/vibes. It opens when it is done."
              onClicked: root.hunter.add(card.modelData.repo, card.result.commit)
            }
            Text {
              textFormat: Text.PlainText
              visible: !card.here && !!card.result
              anchors.verticalCenter: parent.verticalCenter
              text: root.verdict(card.result)
              color: root.foreground
              opacity: 0.85
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
            }
          }

          Button {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Style.space(6)
            iconText: "\uDB80\uDFCC"
            foreground: root.foreground
            tooltipText: "Open on GitHub"
            onClicked: root.openOnGithub(card.modelData.repo)
          }
        }
      }
    }

    Text {
      textFormat: Text.PlainText
      visible: root.tab === "browse" && root.shown.length === 0
      anchors.centerIn: grid
      width: grid.width * 0.8
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.Wrap
      text: root.busy === "search" ? "Searching GitHub…"
          : root.games.length === 0 ? "No games yet. Press refresh to search GitHub."
          : root.query !== "" ? "Nothing matches “" + root.query + "”." : "Nothing here."
      color: root.foreground
      opacity: 0.6
      font.family: root.fontFamily
      font.pixelSize: Style.font.body
    }

    // ------------------------------------------------------------- my games
    ListView {
      id: mineList
      visible: root.tab === "mine"
      anchors.top: header.bottom
      anchors.topMargin: Style.space(8)
      anchors.bottom: footer.top
      anchors.bottomMargin: Style.space(8)
      width: parent.width
      clip: true
      spacing: Style.space(6)
      boundsBehavior: Flickable.StopAtBounds
      model: root.mine

      delegate: Row {
        id: row
        required property var modelData
        width: mineList.width
        spacing: Style.space(8)

        // Its screenshot, else its icon, else the initial.
        Rectangle {
          width: Style.space(112)
          height: Style.space(63)
          radius: Style.space(4)
          clip: true
          color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            textFormat: Text.PlainText
            anchors.centerIn: parent
            visible: thumb.status !== Image.Ready
            text: row.modelData.name.charAt(0).toUpperCase()
            color: root.foreground
            opacity: 0.3
            font.family: root.fontFamily
            font.pixelSize: Style.font.displayLarge
            font.bold: true
          }
          Image {
            id: thumb
            anchors.fill: parent
            fillMode: row.modelData.preview !== "" ? Image.PreserveAspectCrop : Image.PreserveAspectFit
            asynchronous: true
            cache: false
            sourceSize.width: 240
            source: row.modelData.preview !== "" ? "file://" + row.modelData.preview
                  : row.modelData.icon !== "" ? "file://" + row.modelData.icon : ""
          }
        }

        Column {
          width: parent.width - rowActions.width - parent.spacing * 2 - Style.space(112)
          anchors.verticalCenter: parent.verticalCenter

          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: row.modelData.name + (root.updates[row.modelData.name] ? "  ·  update available" : "")
            elide: Text.ElideRight
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.bold: true
          }
          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: root.held[row.modelData.name] ? "Update waiting: " + root.held[row.modelData.name].why
                  : row.modelData.fromGithub ? row.modelData.repo : "made here, not on GitHub"
            wrapMode: Text.Wrap
            color: root.foreground
            opacity: 0.6
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Row {
          id: rowActions
          spacing: Style.space(4)
          anchors.verticalCenter: parent.verticalCenter

          Button {
            text: "Play"
            foreground: root.foreground
            onClicked: root.play(row.modelData.name)
          }
          Button {
            text: "Update"
            foreground: root.foreground
            visible: row.modelData.fromGithub && !!root.updates[row.modelData.name] && !root.held[row.modelData.name]
            enabled: root.busy === ""
            tooltipText: "Checks the new version first, then updates"
            onClicked: root.hunter.updateGames(row.modelData.name, "")
          }
          Button {
            text: "Update anyway"
            foreground: root.foreground
            visible: row.modelData.fromGithub && !!root.held[row.modelData.name]
            enabled: root.busy === ""
            tooltipText: root.held[row.modelData.name] ? "Approve exactly this version: " + root.held[row.modelData.name].commit.slice(0, 7) : ""
            onClicked: root.hunter.updateGames(row.modelData.name, root.held[row.modelData.name].commit)
          }
          Button {
            text: root.confirmRemove === row.modelData.name ? "Really remove?" : "Remove"
            foreground: root.foreground
            visible: row.modelData.fromGithub
            enabled: root.busy === ""
            opacity: enabled ? 1 : 0.4
            selected: root.confirmRemove === row.modelData.name
            tooltipText: "Delete it from ~/Games/vibes (refused if it holds unpushed work)"
            onClicked: {
              if (root.confirmRemove === row.modelData.name) {
                root.confirmRemove = ""
                root.hunter.remove(row.modelData.name)
              } else root.confirmRemove = row.modelData.name
            }
          }
        }
      }
    }

    // --------------------------------------------------------------- footer
    // What is going on, or what the check found for the card under the cursor.
    Column {
      id: footer
      anchors.bottom: parent.bottom
      width: parent.width
      // Taller only for a card with many findings: none may be cut off.
      height: Math.max(Style.space(56), implicitHeight)
      spacing: Style.space(2)
      clip: true

      PanelSeparator { width: parent.width; foreground: root.foreground }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        visible: text !== ""
        text: root.busy === "search" ? "Searching GitHub…"
            : root.busy === "check" ? "Checking " + root.busyTarget + "…"
            : root.busy === "add" ? "Installing " + root.busyTarget + "…"
            : root.busy === "remove" ? "Removing " + root.busyTarget + "…"
            : root.busy === "updates" ? "Looking for newer versions…"
            : root.busy === "update" ? "Updating games…"
            : root.error !== "" ? root.error
            : root.notice !== "" ? root.notice
            : root.hunter && root.hunter.fetchingPreviews ? "Fetching screenshots…" : ""
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.Wrap
        maximumLineCount: 4
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        visible: text !== ""
        text: root.tab === "browse" && root.current && root.current.installedAs === ""
              ? [root.findings(root.checks[root.current.repo]), root.adultNote(root.current)]
                .filter(function(s) { return s !== "" }).join("   ") : ""
        wrapMode: Text.Wrap
        color: root.foreground
        opacity: 0.9
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        visible: root.tab === "browse" && !!root.current && !root.checks[root.current.repo] && root.busy === ""
                 && root.error === "" && root.notice === ""
        text: "Type to search  ·  ↑↓←→ to move  ·  Enter to check, then add  ·  Tab for the next category"
        color: root.foreground
        opacity: 0.5
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }
  }
}
