#!/bin/bash

# Offline tests for bin/omarchy-gamehunt: a temporary HOME, a curl that answers from local git
# repositories, and git redirected from github.com to the same ones.
# Run: tests/test.sh [SECTION]. Without one, every section runs at the same time, each in its own folder.

set -u
SECTIONS=(add work_a work_b replace owner updates links check tags search)
if (( ! $# )); then
  logs=$(mktemp -d)
  for s in "${SECTIONS[@]}"; do "$0" "$s" >"$logs/$s" 2>&1 & pids+=($!); done
  rc=0
  for i in "${!SECTIONS[@]}"; do wait "${pids[i]}" || rc=1; cat "$logs/${SECTIONS[i]}"; done
  rm -rf "$logs"
  exit "$rc"
fi
SCRIPT=$(cd "$(dirname "$0")/.." && pwd)/bin/omarchy-gamehunt
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_CACHE_HOME="$T/cache" GH="$T/gh" LOG="$T/curl.log" GITHUB_TOKEN=sekret-token
mkdir -p "$HOME/Games/vibes" "$T/bin" "$GH"
export GIT_CONFIG_COUNT=4 GIT_CONFIG_KEY_0="url.file://$GH/.insteadOf" GIT_CONFIG_VALUE_0="https://github.com/" \
  GIT_CONFIG_KEY_1=user.name GIT_CONFIG_VALUE_1=t GIT_CONFIG_KEY_2=user.email GIT_CONFIG_VALUE_2=t@example.invalid \
  GIT_CONFIG_KEY_3=init.defaultBranch GIT_CONFIG_VALUE_3=main
REALMV=$(command -v mv)
export REALMV T

cat >"$T/bin/curl" <<'STUB'
#!/bin/bash
echo "$*" >>"$LOG"
out="" w="" url="" args=("$@")
for ((i = 0; i < $#; i++)); do
  case ${args[i]} in -o) out=${args[i+1]} ;; -w) w=1 ;; https://*) url=${args[i]} ;; esac
done
[[ -z ${OFFLINE:-} ]] || exit 6
answer() { if [[ -n $out ]]; then cat >"$out"; else cat; fi; [[ -z $w ]] || printf '\n%s' "${1:-200}"; }
missing() { [[ -n $w ]] && { printf '\n404'; exit 0; }; exit 22; }
case $url in
https://api.github.com/search/*)
  [[ -n ${SEARCH_FAIL:-} && $url == *topic%3Aomarchy-game* ]] && exit 22
  answer <"$T/search.json" ;;
https://api.github.com/repos/*)
  p=${url#https://api.github.com/repos/}; IFS=/ read -r o r rest <<<"$p"; g="$GH/$o/$r.git"
  [[ -d $g ]] || exit 22
  case $rest in
  "") echo '{"size":10,"private":false,"archived":false,"default_branch":"main","license":{"spdx_id":"MIT"}}' | answer ;;
  commits/*) jq -n --arg s "$(git -C "$g" rev-parse main)" '{sha: $s}' | answer ;;
  git/trees/*) [[ -z ${TREE_FAIL:-} ]] || exit 22
    sha=${rest#git/trees/}; sha=${sha%%\?*}
    git -C "$g" ls-tree -r -l "$sha" | jq -Rn '{tree: [inputs | capture("^(?<mode>\\d+) (?<type>\\w+) \\w+ +(?<size>\\d+)\t(?<path>.*)$") | .size |= tonumber]}' | answer ;;
  esac ;;
https://raw.githubusercontent.com/*)
  [[ -z ${RAW_FAIL:-} ]] || exit 22
  [[ -z ${RAW_CODE:-} ]] || { answer "$RAW_CODE" <<<"no page"; exit 0; }
  p=${url#https://raw.githubusercontent.com/}; IFS=/ read -r o r sha path <<<"$p"
  [[ $sha == HEAD ]] && sha=main
  git -C "$GH/$o/$r.git" cat-file -e "$sha:$path" 2>/dev/null || missing
  git -C "$GH/$o/$r.git" show "$sha:$path" | answer ;;
*) exit 6 ;;
esac
STUB
cat >"$T/bin/mv" <<'STUB'
#!/bin/bash
# FAIL_MV="2 3": those calls fail.
n=$(( $(cat "$T/mv.n" 2>/dev/null || echo 0) + 1 )); echo $n >"$T/mv.n"
[[ " ${FAIL_MV:-} " == *" $n "* ]] && exit 1
exec "$REALMV" "$@"
STUB
printf '#!/bin/bash\nrm -rf "$HOME/Games/vibes/$1"\n' >"$T/bin/omarchy-games-vibes-remove"
printf '#!/bin/bash\n' >"$T/bin/omarchy-games-vibes-launch"
# DURING="command": happens while a download runs.
printf '#!/bin/bash\n[[ "$*" != *fetch* ]] || eval "${DURING:-}"\nshift\nexec "$@"\n' >"$T/bin/timeout"
chmod +x "$T/bin"/*
export PATH="$T/bin:$PATH"

pass=0 fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; [[ -z ${2:-} ]] || sed 's/^/       /' <<<"$2"; }
is() { if [[ $2 == "$3" ]]; then ok "$1"; else bad "$1" "expected: $3"$'\n'"     got: $2"; fi; }
has() { if [[ $2 == *"$3"* ]]; then ok "$1"; else bad "$1" "expected to contain: $3"$'\n'"got: $2"; fi; }
run() { OUT=$("$SCRIPT" "$@" 2>&1); RC=$?; }
json() { OUT=$("$SCRIPT" "$@" 2>/dev/null); RC=$?; }

PAGE='<script src="../three.min.js"></script>'
# new_repo OWNER/NAME; publish OWNER/NAME [FILE CONTENT]...
new_repo() { git init -q "$T/src/$1"; mkdir -p "$GH/${1%/*}"; git init -q --bare "$GH/$1.git"; publish "$1" index.html "$PAGE" icon.svg "<svg/>"; }
publish() {
  local d="$T/src/$1" r=$1; shift
  while (( $# )); do printf '%s\n' "$2" >"$d/$1"; shift 2; done
  git -C "$d" add -A && git -C "$d" commit -q --allow-empty -m x && git -C "$d" push -q --force "$GH/$r.git" HEAD:main
}
tip() { git -C "$GH/$1.git" rev-parse main; }
fresh() { rm -rf "$HOME/Games/vibes" "$T/mv.n"; mkdir -p "$HOME/Games/vibes"; "$SCRIPT" add "$1" >/dev/null 2>&1; rm -f "$T/mv.n"; }
G="$HOME/Games/vibes/foo" R=me/omarchy-foo-game
new_repo $R

test_add() {
first=$(tip $R)
publish $R index.html "$PAGE v2"
run add $R "$first"
is "installs the reviewed commit, not the branch tip" "$(git -C "$G" rev-parse HEAD)" "$first"
is "is on the branch, tracking origin" "$(git -C "$G" rev-parse --abbrev-ref 'main@{u}')" origin/main
has "the token is used" "$(<"$LOG")" "-H @-"
[[ $(<"$LOG") != *sekret* ]] && ok "the token is not in any argument" || bad "the token is not in any argument"
run add $R; is "a clean copy is replaced" "$RC $(git -C "$G" rev-parse HEAD)" "0 $(tip $R)"
is "nothing is left behind" "$(ls -A "$HOME/Games/vibes")" $'foo\n.install.lock'

}

guard() { # NAME EXPECTED: both paths refuse, and the folder is unchanged
  local before after
  before=$(cd "$G" && find . -path ./.git -prune -o -type f -print0 | sort -z | xargs -0 sha256sum; cat "$G/.git/HEAD" 2>/dev/null)
  run add $R; has "add: $1" "$RC $OUT" "$2"
  run remove foo; has "remove: $1" "$RC $OUT" "$2"
  after=$(cd "$G" 2>/dev/null && find . -path ./.git -prune -o -type f -print0 | sort -z | xargs -0 sha256sum; cat "$G/.git/HEAD" 2>/dev/null)
  is "kept: $1" "$after" "$before"
}
test_work_a() {
fresh $R; echo mine >>"$G/index.html"; guard "modified file" "haven't committed"
fresh $R; echo mine >"$G/new"; guard "untracked file" "haven't committed"
fresh $R; echo mine >"$G/new"; git -C "$G" config status.showUntrackedFiles no; guard "untracked file hidden by config" "haven't committed"
fresh $R; echo '*.sav' >"$G/.git/info/exclude"; echo mine >"$G/a.sav"; guard "ignored file" "git ignores"
fresh $R; git -C "$G" update-index --assume-unchanged index.html; echo mine >>"$G/index.html"; guard "assume-unchanged file" "hidden from git"
fresh $R; git -C "$G" commit -q --allow-empty -m mine; guard "unpushed commit" "aren't pushed"
fresh $R; git -C "$G" checkout -q --detach; git -C "$G" commit -q --allow-empty -m mine; guard "commit on a detached HEAD" "aren't pushed"
}

test_work_b() {
fresh $R; git -C "$G" checkout -q -b side; git -C "$G" commit -q --allow-empty -m mine; git -C "$G" checkout -q main; guard "commit on another branch" "aren't pushed"
fresh $R; echo mine >>"$G/index.html"; git -C "$G" stash -q; guard "stash" "aren't pushed"
fresh $R; echo garbage >"$G/.git/index"; guard "corrupt index" "can't be read"
fresh $R; echo "ref: refs/heads/none" >"$G/.git/HEAD"; guard "HEAD without a commit" "left alone"
fresh $R; mkdir -p "$G/.git/refs/heads"; echo garbage >"$G/.git/refs/heads/broken"; guard "broken branch" "can't be read"
fresh $R; rm "$G/.git/HEAD"; before=$(ls -A "$G"); run add $R; is "add: broken repository" "$RC $(ls -A "$G")" "1 $before"
run remove foo; is "remove: broken repository" "$RC $(ls -A "$G")" "1 $before"

}

test_replace() {
fresh $R; touch "$G/.git/old-copy"
export FAIL_MV=1; run add $R; is "can't set aside: old copy stays" "$RC $(ls "$G/.git/old-copy")" "1 $G/.git/old-copy"
rm -f "$T/mv.n"; export FAIL_MV=2; run add $R; is "can't publish: old copy is put back" "$RC $(ls "$G/.git/old-copy")" "1 $G/.git/old-copy"
is "and no folder is left behind" "$(ls -A "$HOME/Games/vibes")" $'foo\n.install.lock'
rm -f "$T/mv.n"; export FAIL_MV="2 3"; run add $R
kept=$(ls -d "$HOME"/Games/vibes/.install.*/previous)
is "can't publish nor restore: the backup survives" "$RC $(ls "$kept/.git/old-copy")" "1 $kept/.git/old-copy"
has "and the last message says where" "$(tail -n 1 <<<"$OUT")" "$kept"
unset FAIL_MV
fresh $R; export DURING='echo mine >>"$HOME/Games/vibes/foo/index.html"'; run add $R; unset DURING
has "work done during the download is kept" "$RC $OUT $(tail -n 1 "$G/index.html")" "haven't committed"
is "and is still there" "$(tail -n 1 "$G/index.html")" mine
fresh $R; run add me/omarchy-gone-game; is "a repository that is gone changes nothing" "$RC $(ls "$HOME/Games/vibes")" "1 foo"

}

test_owner() {
rm -rf "$HOME/Games/vibes/foo"; mkdir -p "$G"; echo mine >"$G/index.html"
run add $R; has "a hand-made game is not replaced" "$RC $OUT" "different game of yours"
git init -q "$HOME"; git -C "$HOME" remote add origin https://github.com/$R.git
json installed; is "a repository around ~/Games is not the game's" "$(jq -r '.[0].fromGithub' <<<"$OUT")" false
run remove foo; has "so remove leaves the game alone" "$RC $OUT" "wasn't installed from GitHub"
fresh $R; "$REALMV" "$G" "$T/working-copy"; ln -s "$T/working-copy" "$G"
run add $R; is "a symlinked working copy is not replaced" "$RC $(readlink "$G")" "1 $T/working-copy"
run remove foo; is "nor removed" "$RC $(readlink "$G")" "1 $T/working-copy"
rm -rf "$HOME/.git"

}

test_updates() {
fresh $R; json updates; is "up to date" "$(jq -c '.[0].updateAvailable' <<<"$OUT")" false
publish $R index.html "$PAGE v3"
json updates; is "newer upstream" "$(jq -c '.[0].updateAvailable' <<<"$OUT")" true
json update foo; is "updates to the checked commit" "$(jq -r '.[0].status' <<<"$OUT") $(git -C "$G" rev-parse HEAD)" "updated $(tip $R)"
run remove foo; is "an updated game can still be removed" "$RC $(ls "$HOME/Games/vibes")" "0 "
fresh $R; publish $R tool.sh "echo hi"; seen=$(tip $R)
json update foo; is "warnings hold an update" "$(jq -r '.[0] | "\(.status) \(.commit)"' <<<"$OUT")" "held $seen"
publish $R other.sh "echo ho"
json update foo --accept "$seen"; is "approval does not cover a newer commit" "$(jq -r '.[0] | "\(.status) \(.commit)"' <<<"$OUT")" "held $(tip $R)"
json update foo --accept "$(tip $R)"; is "approval covers the commit shown" "$(jq -r '.[0].status' <<<"$OUT") $(git -C "$G" rev-parse HEAD)" "updated $(tip $R)"
git -C "$G" commit -q --allow-empty -m mine
json updates; is "being ahead is not an update" "$(jq -c '.[0].updateAvailable' <<<"$OUT")" false
json update foo; is "nor updated" "$(jq -r '.[0].status' <<<"$OUT")" current
publish $R index.html "$PAGE v4"
json update foo --accept "$(tip $R)"; is "diverged history is refused" "$(jq -r '.[0].status' <<<"$OUT")" failed
fresh $R; echo mine >>"$G/index.html"; publish $R index.html "$PAGE v5"
json update foo; is "changed files fail, and don't wait for approval" "$(jq -r '.[0].status' <<<"$OUT")" failed
fresh $R; echo '*.sav' >"$G/.git/info/exclude"; echo mine >"$G/a.sav"; publish $R a.sav theirs
json update foo --accept "$(tip $R)"; is "an ignored file is not overwritten" "$(jq -r '.[0].status' <<<"$OUT") $(<"$G/a.sav")" "failed mine"
mkdir -p "$T/gone"; "$REALMV" "$GH/me" "$T/gone/"
json updates; is "no answer is not up to date" "$(jq -c '.[0].updateAvailable' <<<"$OUT")" null
"$REALMV" "$T/gone/me" "$GH/"

}

test_links() {
L=me/omarchy-link-game; new_repo $L; ln -s index.html "$T/src/$L/page"; publish $L
run add $L; is "a game with links installs clean" "$RC $(git -C "$HOME/Games/vibes/link" status --porcelain) $(test -L "$HOME/Games/vibes/link/page" || echo plain)" "0  plain"
run remove link; is "and can be removed" "$RC" 0
git clone -q "https://github.com/$L.git" "$HOME/Games/vibes/link"; rm "$HOME/Games/vibes/link/page"
publish $L index.html "$PAGE v2"
json update link --accept "$(tip $L)"; is "one Omarchy installed (links deleted) updates" "$(jq -r '.[0].status' <<<"$OUT")" updated
E=me/omarchy-evil-game; new_repo $E; rm "$T/src/$E/index.html"; ln -s /etc/passwd "$T/src/$E/index.html"; publish $E
run add $E; has "a page that is a link is blocked" "$RC $OUT" "No index.html"

}

test_check() {
warns() { publish $R index.html "$PAGE $1"; json check $R; jq -r '.warnings | join("|")' <<<"$OUT"; }
is "a plain page has no warnings" "$(warns "let a = 1")" ""
has "a script tag over two lines" "$(warns $'<script\nsrc="https://x.example/a.js">')" "from elsewhere"
has "a protocol-relative script" "$(warns '<script src="//x.example/a.js">')" "from elsewhere"
has "a static import" "$(warns 'import a from "https://x.example/a.js"')" "from elsewhere"
has "location.assign" "$(warns 'location.assign("https://x.example")')" "navigates away"
has "eval" "$(warns 'eval("1")')" "eval"
export RAW_FAIL=1; run check $R; has "an unreadable page is no verdict" "$RC $OUT" "to inspect it"; unset RAW_FAIL
export TREE_FAIL=1; run check $R; has "an unreadable file list is no verdict" "$OUT" "couldn't read the files"; unset TREE_FAIL
for a in 'a/b;id' '../x' 'a/..' '-x/y' ''; do run check "$a"; is "refuses the name '$a'" "$RC" 1; done
run check $R deadbeef; is "refuses a short commit" "$RC" 1
run remove ../foo; is "refuses a path" "$RC" 1

}

test_tags() {
local cache="$XDG_CACHE_HOME/omarchy-gamehunt" file pad
file="$cache/previews/${R/\//__}.tags"
mkdir -p "$cache"
tag() { printf '<meta name="game-%s" content="%s">' "$1" "$2"; }
says() { publish $R index.html "$1"$'\n'"$PAGE"; json check $R; jq -r '"\(.category)|\(.adult)"' <<<"$OUT"; }
is "a page without tags" "$(says "")" "|"
is "a category and a reason" "$(says "$(tag category board)"$'\n'"$(tag adult "Blood &amp;lt; gore")")" "Board & Card|Blood &lt; gore"
is "an unknown category" "$(says "$(tag category Racing)")" "|"
is "the first of two counts" "$(says "$(tag category racing)"$'\n'"$(tag category puzzle)")" "Racing|"
is "a tag over two lines doesn't count" "$(says $'<meta name="game-category"\ncontent="racing">')" "|"
pad=$(head -c 16384 /dev/zero | tr '\0' x)
is "nor one beyond 16 KB" "$(says "$pad$(tag category racing)")" "|"
for a in "" " " no FALSE 0; do is "not for adults: '$a'" "$(says "$(tag adult "$a")")" "|"; done
is "a long reason is cut" "$(says "$(tag adult "${pad:0:500}")")" "|${pad:0:120}"
is "a hostile reason is only text" "$(says "$(tag adult '$(touch $T/owned) `touch $T/owned`; &lt;img src=x&gt;')")" '|$(touch $T/owned) `touch $T/owned`; <img src=x>'
[[ ! -e $T/owned ]] && ok "and nothing of it runs" || bad "and nothing of it runs"
is "control and format characters go" "$(says "$(tag adult $'a\tb\e[31m\xe2\x80\xaec')")" "|a b [31mc"
plays() { publish $R index.html "$(tag players "$1")"$'\n'"$(tag input "$2")"$'\n'"$PAGE"; json check $R; jq -r '"\(.players)|\(.input | join(" "))"' <<<"$OUT"; }
is "players and input" "$(plays 1-2 "gamepad  keyboard joystick gamepad")" "1-2|keyboard gamepad"
is "one number of players" "$(plays 12 "")" "12|"
for a in 0 100 2-1 2-2 1- 1-2-3 two; do is "not a number of players: '$a'" "$(plays "$a" Mouse)" "|"; done
fresh $R; says "$(tag adult Blood)" >/dev/null; json check $R
is "a reason is no warning" "$(jq -c '[.adult, .ok, .warnings]' <<<"$OUT")" '["Blood",true,[]]'
json update foo; is "and holds no update" "$(jq -r '.[0].status' <<<"$OUT")" updated

listed() { jq -n --arg r $R --arg u "$1" '[{repo: $r, category: "Puzzle", updated: $u}]' >"$cache/results.json"; }
status() { json status; jq -r '.games[0] | "\(.category)|\(.adult)"' <<<"$OUT"; }
lists() { json previews; status; }
listed 2026-01-01T00:00:00Z
is "before a page is read, the guess is shown" "$(status)" "Puzzle|"
is "then what the page says; the guess stays without a category" "$(lists)" "Puzzle|Blood"
has "only the top of the page is asked for" "$(<"$LOG")" "-r 0-16383"
publish $R index.html "$(tag category racing)"$'\n'"$(tag players 2)"$'\n'"$(tag input touch)"
is "a game that didn't change isn't read again" "$(lists)" "Puzzle|Blood"
listed 2099-01-01T00:00:00Z
export OFFLINE=1; is "being offline leaves the old answer" "$(lists)" "Puzzle|Blood"; unset OFFLINE
export RAW_CODE=503; is "and so does a server error" "$(lists)" "Puzzle|Blood"; unset RAW_CODE
is "a changed game is read again" "$(lists)" "Racing|"
is "with its players and input" "$(jq -c '.games[0] | [.players, .input]' <<<"$(json status; echo "$OUT")")" '["2",["touch"]]'
publish $R index.html "$(tag category shooter)"
listed "$(date -u -d '1 minute ago' +%FT%TZ)"
is "a page read within 5 minutes of a change is read again" "$(lists)" "Shooter|"
is "no unfinished files are left" "$(find "$cache/previews" -name '.part.*')" ""
for a in '[1]' '"x"' '{"category' ''; do printf '%s' "$a" >"$file"; is "a broken answer is skipped: '$a'" "$(status)" "Puzzle|"; done
echo '{"category":"Racing"}' >"$file"; echo '{"category":"Arcade"}' >"$cache/previews/a__a.tags"
chmod 000 "$file"; is "an unreadable answer isn't taken from another game" "$(status)" "Puzzle|"; chmod 600 "$file"
chmod 000 "$cache/previews/a__a.tags"; is "nor does it hide the next one" "$(status)" "Racing|"
rm "$T/src/$R/index.html"; publish $R; is "a page that is gone says nothing" "$(lists) $(jq -c .category "$file")" 'Puzzle| ""'
}

test_search() {
jq -n --arg pad "$(head -c 3000 /dev/zero | tr '\0' x)" '{items: ([range(100) | {full_name: "me/omarchy-g\(.)-game", name: "omarchy-g\(.)-game", owner: {login: "me"}, stargazers_count: ., pad: $pad, topics: (if . == 1 then ["board-game"] else null end)}]
  + [{full_name: "me/omarchy-foo-game", name: "omarchy-foo-game", owner: {login: "me"}, description: "<img src=x>", topics: ["omarchy-game"]},
     {full_name: "me/omarchy-hunt", name: "omarchy-hunt", owner: {login: "me"}, topics: ["game-vibes", "omarchy-plugin"]},
     {full_name: "me/omarchy-secret-game", name: "omarchy-secret-game", owner: {login: "me"}, private: true}])}' >"$T/search.json"
(( $(stat -c %s "$T/search.json") > 131072 )) && ok "(the answer is larger than one argument may be)"
json search; is "all games, no plugins, nothing private" "$(jq -r 'length' <<<"$OUT")" 101
is "the topic board-game is recognised" "$(jq -r '.[] | select(.name == "omarchy-g1-game") | .category' <<<"$OUT")" "Board & Card"
rm -f "$XDG_CACHE_HOME/omarchy-gamehunt/results.json"; export SEARCH_FAIL=1; json search
is "a partial answer is shown" "$(jq -r 'length' <<<"$OUT")" 101
unset SEARCH_FAIL; : >"$LOG"; json search; is "and asked again next time" "$(grep -c search/ "$LOG")" 4
: >"$LOG"; json search; is "a full one is kept" "$(grep -c search/ "$LOG")" 0
printf '\x89PNG\r\n\x1a\n\0\0\0\rIHDR\0\0\0\1\0\0\0\1\x08\2\0\0\0' >"$T/src/$R/shot.png"; publish $R README.md '![badge](https://img.shields.io/x.png) ![shot](shot.png)'
jq -c '[.[] | select(.repo == "me/omarchy-foo-game")]' "$XDG_CACHE_HOME/omarchy-gamehunt/results.json" >"$T/one" && cp "$T/one" "$XDG_CACHE_HOME/omarchy-gamehunt/results.json"
export OFFLINE=1; json previews; is "being offline marks nothing" "$(ls "$XDG_CACHE_HOME/omarchy-gamehunt/previews")" ""; unset OFFLINE
json previews; is "the README's screenshot is found" "$(jq -r 'keys[0]' <<<"$OUT")" $R
fresh $R; json status; is "status joins it all" "$(jq -r '.games[0] | "\(.installedAs) \(.preview != "")"' <<<"$OUT")" "foo true"
}

"test_$1"
echo "$1: $pass passed, $fail failed"
(( fail == 0 ))
