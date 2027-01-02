# Game Hunter

An Omarchy shell plugin that finds [Game Vibes](https://learn.omacom.io) games on GitHub, checks them, and adds or removes them.

A gamepad appears in the bar. Click it for a keyboard-driven panel; right-click it (or press the expand button in the panel, or run `omarchy-shell shell summon io.github.smolamsk.gamehunt`) to open the same browser full screen like an app, with as many columns as fit. Esc closes it.

The panel:

- A grid of games with a **screenshot** (taken from the repository's README when it has one), category, stars and last update. An **Adults** badge marks a game whose author says it is for adults.
- **Search** by just typing (name, author, description, topics, or `adults`, `gamepad`, `2 players`). **Categories** (Arcade, Puzzle, Shooter, Board & Card, Racing, Platformer, Strategy, Sim & Idle, Adventure, Other, Installed) are what the game's own page says, or else guessed from the repository's name, description and topics. **Sort** by stars, newest or name.
- Keys: arrows move, Enter checks, then adds (or plays an installed game), Tab cycles categories, Esc clears the search and then closes.
- **Check** inspects a repository without installing it: an `index.html` at the root, size, symlinks, scripts and binaries, a licence and an icon. It also scans the game page for network use, code loaded from the internet, `eval`, and cookie, clipboard or navigation use. The findings for the highlighted card appear at the bottom.
- **Add** appears after a check with no blockers. The check reads one exact commit, and Add installs exactly that commit (never whatever the branch has become since). With warnings it reads "Add anyway". The game is cloned on its default branch, so `git pull` and `omarchy games vibes update` keep working.
- **My games** lists `~/Games/vibes`. **Remove** works only for games cloned from GitHub, and asks twice. The refresh button looks for newer upstream commits, and **Update** checks the new upstream commit the same way before applying it (fast-forward to exactly that commit). An update whose check has warnings is held until you press **Update anyway**; one with blockers is refused. Approving a held update covers only the version whose warnings you saw; if upstream moves on first, it is held again.

**Work that exists only here is left alone.** Before a game is removed or replaced (adding one that is already installed), git is asked for changed, untracked, ignored and hidden files, and for commits no remote has: on the current HEAD, detached or not, on any branch or tag, and in the stash. If there are any, or if git can't answer, nothing is touched. A replacement is asked about again after its download, and the old copy is deleted only once the new one is in place. If it can be neither replaced nor put back, it is kept and the message says where. Games you made yourself, and symlinked working copies, are never removed or replaced.

The check is a heuristic, not a sandbox. A game is JavaScript that runs in your session, so read what you install.

## For game authors

Four optional lines at the top of a game's `index.html` tell Game Hunter more about it:

```html
<meta name="game-category" content="racing">
<meta name="game-adult" content="Comic violence and a lot of blood">
<meta name="game-players" content="1-2">
<meta name="game-input" content="keyboard mouse gamepad">
```

- `game-category` is one of `board`, `puzzle`, `racing`, `shooter`, `platformer`, `strategy`, `simulation`, `adventure`, `arcade` or `other`, and replaces the guess.
- `game-adult` says in a few words (120 characters at most) why the game is for adults. Leave it out if it isn't.
- `game-players` is how many people can play at one computer, such as `1` or `1-4`.
- `game-input` lists what the whole game can be played with: `keyboard`, `mouse`, `gamepad`, `touch`.

Write each tag on one line, exactly in this form, within the first 16 KB of the page. They are the author's word, not a finding of the check: they never block a game or hold an update. A game without `game-adult` hasn't said anything; that doesn't make it suitable for children.

## Install

```bash
omarchy plugin add https://github.com/smolamSK/omarchy-gamehunt.git --enable
```

Or open the Omarchy plugin marketplace and copy the command from the listing. The gamepad icon appears on the right of the bar; `omarchy bar put io.github.smolamsk.gamehunt --section left` moves it. Bind `omarchy-shell shell summon io.github.smolamsk.gamehunt` to a key to open the full-screen window; `omarchy-shell shell toggle io.github.smolamsk.gamehunt` closes it again.

## Remove

```bash
omarchy plugin remove io.github.smolamsk.gamehunt --yes
```

This removes the plugin only. Games you added stay in `~/Games/vibes` (remove them from the plugin's My games tab first, or with `omarchy games vibes remove NAME`). The screenshot and search cache in `~/.cache/omarchy-gamehunt` can be deleted by hand.

## Requirements

Omarchy with Game Vibes (the `omarchy games vibes` commands) and the shell plugin runtime (4.5 / 4.6+). Command-line tools, all in a default Omarchy install: `bash`, `curl`, `jq`, `git`, `file`, `flock`, `xargs`, `timeout`. The GitHub CLI (`gh`) is optional: if it is logged in, its token is used for a higher search rate limit.

The plugin never changes your configuration. It writes only to `~/Games/vibes` and its cache folder. Games are installed and updated with git, at the exact commit that was checked, and removed with Omarchy's own command.

## Network

Only when you open the popup or press a button: `api.github.com` (search, repository metadata), `raw.githubusercontent.com` (the game page to scan it, the top of each found game's page for its tags, and READMEs), the GitHub image hosts a README's screenshots point to (each at most 3 MB and checked to be a real PNG, JPEG, WebP or GIF, cached in `~/.cache/omarchy-gamehunt`), and git from github.com. Search results are cached for 6 hours. Nothing runs in the background. A GitHub token from `$GITHUB_TOKEN` or `gh auth token` is used if present, for a higher rate limit.

## Command line

`bin/omarchy-gamehunt help` — `search`, `check`, `add`, `remove`, `installed`, `updates`, `update`, `previews`, `status`.

## Development

`tests/test.sh` runs the script's tests offline, in a temporary home folder. `omarchy plugin validate .` checks the plugin. QML changes need `omarchy restart shell`.
