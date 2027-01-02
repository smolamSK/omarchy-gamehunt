import QtQuick
import Quickshell
import Quickshell.Io

// Owns every run of bin/omarchy-gamehunt for the whole shell (one bar per monitor,
// so nothing that touches the network or the disk may live on the widget).
// Nothing goes to the network by itself: only when the panel or window opens or a button is pressed.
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

  readonly property var playersPattern: /^\d{1,2}(-\d{1,2})?$/
  readonly property var inputWords: ["keyboard", "mouse", "gamepad", "touch"]

  property var games: []        // search results, each with installedAs
  property var installed: []
  property var updates: ({})    // name -> true when upstream has newer commits
  property var checks: ({})     // repo -> check result
  property var held: ({})       // game name -> { why, commit }: an update waiting for a decision
  property string busy: ""      // "", "search", "check", "add", "remove", "updates", "update"
  property string busyTarget: ""
  property string error: ""
  property string notice: ""
  property bool fetchingPreviews: false

  // A game was installed (and is being opened).
  signal added(string name)

  function clean(text, max) {
    return String(text || "").replace(/[\u0000-\u001f]/g, " ").slice(0, max)
  }

  function players(text) { return playersPattern.test(text || "") ? String(text) : "" }
  function inputs(list) { return inputWords.filter(function(w) { return Array.isArray(list) && list.indexOf(w) >= 0 }) }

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
    proc.exited_ = false
    proc.outDone = false
    proc.errDone = false
    proc.command = ["timeout", "--kill-after=5s", String(timeoutSeconds), root.script].concat(args)
    proc.running = true
    return true
  }

  function search(force) { return start("search", "", force ? ["search", "--refresh"] : ["search"], 120) }
  function check(repo) { return repoPattern.test(repo) && start("check", repo, ["check", repo], 150) }
  // The commit the user was shown the check of; the script installs exactly that one.
  readonly property var commitPattern: /^[0-9a-f]{40}$/
  function add(repo, commit) {
    if (!repoPattern.test(repo) || !commitPattern.test(commit || "")) return false
    return start("add", repo, ["add", repo, commit], 420)
  }
  function remove(name) { return namePattern.test(name) && start("remove", name, ["remove", name], 90) }
  function checkUpdates() { return start("updates", "", ["updates"], 180) }
  // Each upstream commit is checked first; games with warnings are held until accepted.
  // `acceptCommit` approves exactly the commit whose warnings the user saw; a newer one is held again.
  function updateGames(name, acceptCommit) {
    var args = ["update"]
    if (name) { if (!namePattern.test(name)) return false; args.push(name) }
    if (acceptCommit) {
      if (!name || !commitPattern.test(acceptCommit)) return false
      args.push("--accept", acceptCommit)
    }
    return start("update", name || "", args, 900)
  }

  // Screenshots come from each game's README, a few at a time, without blocking Check and Add.
  function fetchPreviews() {
    if (previewProc.running) return
    root.fetchingPreviews = true
    previewProc.running = true
  }

  // Called when a window opens. The script answers from its cache for 6 hours, and only then asks
  // GitHub again; screenshots follow a search.
  function ensureLoaded() {
    root.refresh()
    root.search(false)
  }

  // Asked while a run is under way, its answer may already be old: run once more after it.
  property bool refreshAgain: false
  function refresh() {
    if (statusProc.running) root.refreshAgain = true
    else statusProc.running = true
  }

  function forget(name) {
    var u = Object.assign({}, root.updates), h = Object.assign({}, root.held)
    delete u[name]
    delete h[name]
    root.updates = u
    root.held = h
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
        adult: clean(g.adult, 120),  // why the game is for adults, in its author's words; "" if not stated
        players: players(g.players),
        input: inputs(g.input),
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
    // The exit and the ends of the two streams come in no fixed order, so the result is read when
    // all three are in (or shortly after the exit, if a stream never ends).
    property bool exited_: false
    property bool outDone: false
    property bool errDone: false
    property int exitCode: 0
    stdout: StdioCollector { id: out; waitForEnd: true; onStreamFinished: { proc.outDone = true; proc.settle() } }
    stderr: StdioCollector { id: err; waitForEnd: true; onStreamFinished: { proc.errDone = true; proc.settle() } }
    onExited: function(code) {
      proc.exitCode = code
      proc.exited_ = true
      streamsLate.restart()
      proc.settle()
    }
    function settle() {
      if (!proc.exited_ || !proc.outDone || !proc.errDone) return
      streamsLate.stop()
      proc.exited_ = false
      proc.finish(proc.exitCode, String(out.text || ""), String(err.text || ""))
    }
    function finish(code, outText, errText) {
      var kind = proc.kind, target = proc.target
      var message = root.lastMessage(errText)
      if (code === 124 || code === 137) message = "that took too long; try again"
      if (code !== 0) {
        root.error = message || "something went wrong"
      } else if (kind === "search") {
        if (message.indexOf("GitHub didn't") === 0) root.notice = message
      } else if (kind === "check") {
        try {
          var result = JSON.parse(outText.trim())
          var next = Object.assign({}, root.checks)
          next[target] = {
            ok: result.ok === true,
            commit: commitPattern.test(result.commit || "") ? result.commit : "",
            name: root.clean(result.name, 80),
            adult: root.clean(result.adult, 120),
            players: root.players(result.players),
            input: root.inputs(result.input),
            blockers: (result.blockers || []).slice(0, 12).map(function(s) { return root.clean(s, 200) }),
            warnings: (result.warnings || []).slice(0, 12).map(function(s) { return root.clean(s, 200) }),
            info: (result.info || []).slice(0, 12).map(function(s) { return root.clean(s, 200) })
          }
          root.checks = next
        } catch (e) { root.error = "unreadable check result" }
      } else if (kind === "updates") {
        try {
          var map = {}, unknown = []
          JSON.parse(outText.trim()).forEach(function(u) {
            if (!root.namePattern.test(u.name || "")) return
            if (u.updateAvailable === true) map[u.name] = true
            else if (u.updateAvailable !== false) unknown.push(u.name)
          })
          root.updates = map
          if (unknown.length) root.error = "GitHub didn't answer about " + unknown.join(", ")
          else if (!Object.keys(map).length) root.notice = "All your games are up to date"
        } catch (e) { root.error = "unreadable update result" }
      } else if (kind === "add") {
        var addedName = root.checks[target] ? root.checks[target].name : ""
        root.notice = "Added " + (addedName || target)
        root.forget(addedName)
        root.added(addedName)
      } else if (kind === "remove") {
        root.notice = "Removed " + target
        root.forget(target)
      } else if (kind === "update") {
        try {
          var results = JSON.parse(outText.trim())
          var nextUpdates = Object.assign({}, root.updates), nextHeld = Object.assign({}, root.held)
          var done = 0, waiting = 0, failed = []
          results.forEach(function(r) {
            if (!root.namePattern.test(r.name || "")) return
            var why = (r.reasons || []).slice(0, 12).map(function(x) { return root.clean(x, 200) }).join("; ")
            if (r.status === "updated" || r.status === "current") { delete nextUpdates[r.name]; delete nextHeld[r.name]; if (r.status === "updated") done++ }
            else if (r.status === "held" && root.commitPattern.test(r.commit || "")) { nextHeld[r.name] = { why: why, commit: r.commit }; waiting++ }
            else { delete nextHeld[r.name]; failed.push(r.name + ": " + why) }
          })
          root.updates = nextUpdates
          root.held = nextHeld
          var parts = []
          if (done) parts.push(done + " updated")
          if (waiting) parts.push(waiting + " waiting for your decision")
          if (failed.length) root.error = failed.join("  ·  ")
          root.notice = parts.length ? parts.join(", ") : (failed.length ? "" : "Everything is up to date")
        } catch (e) { root.error = "unreadable update result" }
      }
      root.busy = ""
      root.busyTarget = ""
      root.refresh()
      if (kind === "search" && code === 0) root.fetchPreviews()
    }
  }

  Timer {
    id: streamsLate
    interval: 1000
    onTriggered: { proc.outDone = true; proc.errDone = true; proc.settle() }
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
    onExited: function(code) {
      if (!root.refreshAgain) return
      root.refreshAgain = false
      Qt.callLater(root.refresh)
    }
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
