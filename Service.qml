import QtQuick
import Quickshell
import Quickshell.Io

// Owns every run of bin/omarchy-gamehunt for the whole shell (one bar per monitor,
// so nothing that touches the network or the disk may live on the widget).
// Nothing runs by itself: the script is called only when the popup opens or a button is pressed.
Item {
  id: root
  width: 0
  height: 0
  visible: false

  property var shell: null
  property var manifest: null
  property var pluginRegistry: null
  property var barWidgetRegistry: null
  property string omarchyPath: ""

  readonly property string script:
    Qt.resolvedUrl("bin/omarchy-gamehunt").toString().replace(/^file:\/\//, "")
  readonly property var repoPattern: /^[A-Za-z0-9][A-Za-z0-9._-]{0,99}\/[A-Za-z0-9._-]{1,100}$/
  // Screenshots live in the script's own cache folder; nothing else is ever shown as one.
  readonly property var previewPattern: /^\/[^\0]*\/omarchy-gamehunt\/previews\/[A-Za-z0-9._-]+\.img$/
  readonly property var localPreviewPattern: /^\/[^\0]*\/Games\/vibes\/[a-z0-9-]+\/(screenshot|preview)\.(png|jpe?g|webp)$/
  readonly property var localIconPattern: /^\/[^\0]*\/Games\/vibes\/[a-z0-9-]+\/icon\.svg$/
  readonly property var namePattern: /^[a-z0-9][a-z0-9-]{0,80}$/

  property var games: []        // search results, each with installedAs
  property var installed: []
  property var updates: ({})    // name -> true when upstream has newer commits
  property var checks: ({})     // repo -> check result
  property string busy: ""      // "", "search", "check", "add", "remove", "updates", "update"
  property string busyTarget: ""
  property string error: ""
  property string notice: ""
  property bool fetchingPreviews: false

  function clean(text, max) {
    return String(text || "").replace(/[\u0000-\u001f]/g, " ").slice(0, max)
  }

  function lastMessage(text) {
    var lines = String(text || "").split("\n").filter(function(l) { return l.indexOf("omarchy-gamehunt: ") === 0 })
    return lines.length ? clean(lines[lines.length - 1].slice(18), 300) : ""
  }

  function start(kind, target, args, timeoutSeconds) {
    if (root.busy !== "") return false
    root.busy = kind
    root.busyTarget = target
    root.error = ""
    root.notice = ""
    proc.kind = kind
    proc.target = target
    proc.command = ["timeout", "--kill-after=5s", String(timeoutSeconds), root.script].concat(args)
    proc.running = true
    return true
  }

  function search(force) { return start("search", "", force ? ["search", "--refresh"] : ["search"], 120) }
  function check(repo) { return repoPattern.test(repo) && start("check", repo, ["check", repo], 90) }
  function add(repo) { return repoPattern.test(repo) && start("add", repo, ["add", repo], 300) }
  function remove(name) { return namePattern.test(name) && start("remove", name, ["remove", name], 60) }
  function checkUpdates() { return start("updates", "", ["updates"], 180) }
  function updateAll() { return start("update", "", ["update"], 600) }

  // Screenshots come from each game's README, a few at a time, without blocking Check and Add.
  function fetchPreviews() {
    if (previewProc.running) return
    root.fetchingPreviews = true
    previewProc.running = true
  }

  // Called when a window opens: one search per session unless the user asks again (the script
  // keeps its own 6 hour cache), and fresh screenshots.
  property bool loadedOnce: false
  function ensureLoaded() {
    root.refresh()
    if (!root.loadedOnce) { root.loadedOnce = true; root.search(false) }
    else root.fetchPreviews()
  }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
  }

  function load(parsed) {
    if (!parsed || typeof parsed !== "object") return
    var games = (parsed.games || []).filter(function(g) { return repoPattern.test(g.repo || "") }).map(function(g) {
      return {
        repo: g.repo,
        name: clean(g.name, 100),
        owner: clean(g.owner, 60),
        description: clean(g.description, 200),
        stars: Number(g.stars) || 0,
        updated: clean(g.updated, 25),
        license: clean(g.license, 30),
        category: clean(g.category, 20) || "Other",
        topics: (g.topics || []).slice(0, 8).map(function(t) { return clean(t, 30) }),
        preview: previewPattern.test(g.preview || "") ? g.preview : "",
        installedAs: namePattern.test(g.installedAs || "") ? g.installedAs : ""
      }
    })
    var installed = (parsed.installed || []).filter(function(i) { return namePattern.test(i.name || "") }).map(function(i) {
      return { name: i.name, repo: repoPattern.test(i.repo || "") ? i.repo : "", fromGithub: i.fromGithub === true,
               preview: localPreviewPattern.test(i.preview || "") ? i.preview : "",
               icon: localIconPattern.test(i.icon || "") ? i.icon : "" }
    })
    // A game that is installed shows its own screenshot when GitHub gave none.
    var byName = {}
    installed.forEach(function(i) { byName[i.name] = i })
    games.forEach(function(g) {
      if (g.preview === "" && g.installedAs !== "" && byName[g.installedAs]) g.preview = byName[g.installedAs].preview
    })
    root.games = games
    root.installed = installed
  }

  Process {
    id: proc
    property string kind: ""
    property string target: ""
    stdout: StdioCollector { id: out; waitForEnd: true }
    stderr: StdioCollector { id: err; waitForEnd: true }
    onExited: function(code) {
      var kind = proc.kind, target = proc.target
      var message = root.lastMessage(err.text)
      if (code === 124 || code === 137) message = "that took too long; try again"
      if (code !== 0) {
        root.error = message || "something went wrong"
      } else if (kind === "check") {
        try {
          var result = JSON.parse(String(out.text || "").trim())
          var next = Object.assign({}, root.checks)
          next[target] = {
            ok: result.ok === true,
            name: root.clean(result.name, 80),
            blockers: (result.blockers || []).slice(0, 12).map(function(s) { return root.clean(s, 200) }),
            warnings: (result.warnings || []).slice(0, 12).map(function(s) { return root.clean(s, 200) }),
            info: (result.info || []).slice(0, 12).map(function(s) { return root.clean(s, 200) })
          }
          root.checks = next
        } catch (e) { root.error = "unreadable check result" }
      } else if (kind === "updates") {
        try {
          var map = {}
          JSON.parse(String(out.text || "").trim() || "[]").forEach(function(u) {
            if (root.namePattern.test(u.name || "") && u.updateAvailable === true) map[u.name] = true
          })
          root.updates = map
          root.notice = Object.keys(map).length ? "" : "All your games are up to date"
        } catch (e) { root.error = "unreadable update result" }
      } else if (kind === "add") {
        root.notice = "Added " + (root.checks[target] ? root.checks[target].name : target)
      } else if (kind === "remove") {
        root.notice = "Removed " + target
      } else if (kind === "update") {
        root.updates = ({})
        root.notice = "Games updated"
      }
      root.busy = ""
      root.busyTarget = ""
      root.refresh()
      if (kind === "search" && code === 0) root.fetchPreviews()
    }
  }

  Process {
    id: previewProc
    command: ["timeout", "--kill-after=5s", "300", root.script, "previews"]
    onExited: function(code) {
      root.fetchingPreviews = false
      root.refresh()
    }
  }

  Process {
    id: statusProc
    command: [root.script, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.load(JSON.parse(String(text || "").trim() || "{}")) }
        catch (e) { console.warn("Game Hunter: unreadable status") }
      }
    }
  }

  // Games added or removed outside the plugin show up too.
  FileView {
    path: Quickshell.env("HOME") + "/Games/vibes"
    watchChanges: true
    printErrors: false
    onFileChanged: root.refresh()
  }

  Component.onCompleted: root.refresh()
}
