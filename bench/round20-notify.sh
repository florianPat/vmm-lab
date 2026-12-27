#!/usr/bin/env bash
# Usage: [READER=path|tree] round20-notify.sh <label> [agent]  -- how fast a running container on the krun VM sees
# host-side changes in a bind-mounted git work tree (inotify-test/r20v): in-place edit, editor save (temp file +
# rename), create, delete, rename, new dir, git checkout to a branch that changes 220 files and back.
# READER=path (default): the container only opens/stats the affected paths by name (cat, test -e, md5sum -c of the
# branch's files), never lists a directory, and ran the same check once before the change, so it holds cached
# entries, attributes and negative entries; READER=tree: it hashes all names and contents of the tree (find, which
# refreshes attributes through READDIRPLUS on every pass). Checks repeat every 20 ms, at most 90 s.
# agent: then in-place edits while the guest notify agent is stopped: of a file the container cached before the stop,
# of one it first reads after the stop, and how fast a restart of the agent makes the first one visible.
# CSV: label,notify_<reader>_<op>,ms (host change until the container saw it; -1 = not within 90 s)
set -uo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
label=$1 dir=$lab/inotify-test/r20v reader=${READER:-path}
d() { docker --context "${CTX:-colima-krun}" "$@"; }
ms() { python3 -c 'import time; print(int(time.monotonic() * 1000))'; }
git_() { git -C "$dir/repo" -c user.name=lab -c user.email=lab@localhost "$@"; }
tree_hash='cd /t/repo && find . -path ./.git -prune -o -print | LC_ALL=C sort > /tmp/n; { cat /tmp/n; find . -path ./.git -prune -o -type f -print | LC_ALL=C sort | xargs cat; } | md5sum | cut -c1-32'
host_hash() { (cd "$dir/repo" && find . -path ./.git -prune -o -print | LC_ALL=C sort > /tmp/r20n; { cat /tmp/r20n; find . -path ./.git -prune -o -type f -print | LC_ALL=C sort | xargs cat; } | md5 -q); }
manifest() { # branch: md5sum -c list of its files, and the files only the other branch has
  git_ checkout -q "$1"
  (cd "$dir/repo" && git ls-files | xargs md5 -r | sed 's#^\([0-9a-f]*\) #\1  /t/repo/#' > "$dir/$1.md5")
  comm -13 <(git_ ls-files | sort) <(git_ ls-tree -r --name-only "$2" | sort) | sed 's#^#/t/repo/#' > "$dir/$1.gone"
}
rm -rf "$dir"; mkdir -p "$dir/repo"
(cd "$dir/repo" && git init -q -b main && for s in a b c; do mkdir -p src/$s; for i in $(seq -w 1 100); do echo "$s $i main" > src/$s/f$i.txt; done; done)
git_ add -A && git_ commit -qm main && git_ checkout -qb other &&
  (cd "$dir/repo" && for i in $(seq -w 1 100); do echo "a $i other" > src/a/f$i.txt; done && git rm -q src/b/f0[1-4]?.txt src/b/f050.txt &&
    mkdir -p src/d && for i in $(seq -w 1 50); do echo "d $i" > src/d/g$i.txt; done && git mv src/c/f00[1-9].txt src/d/) &&
  git_ add -A && git_ commit -qm other && git_ checkout -q main
d rm -f r20-notify >/dev/null 2>&1
d run -d --name r20-notify -v "$dir:/t" vmm-bench sleep infinity >/dev/null
d exec r20-notify sh -c "$tree_hash" >/dev/null
check() { # op path-check: prime the guest caches, change the host (rest of the line as a command), time until visible
  local op=$1 c=$2 e; shift 2
  [[ $reader == tree ]] && c="[ \"\$($tree_hash)\" = \"\$H\" ]"
  d exec r20-notify sh -c "$c" >/dev/null 2>&1
  t0=$(ms); "$@"
  local h=; [[ $reader == tree ]] && h=$(host_hash)
  if d exec -e H="$h" r20-notify sh -c "end=\$((\$(date +%s) + 90)); until $c; do [ \$(date +%s) -ge \$end ] && exit 1; sleep 0.02; done" 2>/dev/null; then
    e=$(ms); echo "$label,notify_${reader}_$op,$((e - t0))"
  else
    echo "$label,notify_${reader}_$op,-1"
  fi
}
r=$dir/repo R=/t/repo
edit() { echo "$2" >> "$r/$1"; }
save() { printf 'saved\n' > "$r/src/a/.f002.swp" && mv "$r/src/a/.f002.swp" "$r/src/a/f002.txt"; }
newdir() { mkdir "$r/src/e" && for i in 1 2 3 4 5 6 7 8 9 10; do echo $i > "$r/src/e/h$i.txt"; done; }
check edit "[ \"\$(tail -n 1 $R/src/a/f001.txt)\" = edit ]" edit src/a/f001.txt edit
check editor_save "[ \"\$(cat $R/src/a/f002.txt)\" = saved ]" save
check create "[ -e $R/src/b/new.txt ]" edit src/b/new.txt new
check delete "[ ! -e $R/src/c/f003.txt ]" rm "$r/src/c/f003.txt"
check rename "[ ! -e $R/src/a/f004.txt ] && [ -e $R/src/b/f004-renamed.txt ]" mv "$r/src/a/f004.txt" "$r/src/b/f004-renamed.txt"
check new_dir "[ -e $R/src/e/h10.txt ]" newdir
git_ add -A && git_ commit -qm edits && manifest other main && manifest main other
gone() { echo "md5sum -c --status /t/$1.md5 && (while read f; do [ ! -e \$f ] || exit 1; done < /t/$1.gone)"; }
check git_checkout "$(gone other)" git_ checkout -q other
check git_checkout_back "$(gone main)" git_ checkout -q main
if [[ ${2:-} == agent ]]; then
  agent() { colima ssh -p krun -- sudo systemctl "$1" krun-notify-agent; }
  stop_edit() { echo before > "$r/src/b/late.txt"; agent stop; sleep 1; t0=$(ms); edit src/a/f005.txt agent-stopped; }
  f5="[ \"\$(tail -n 1 $R/src/a/f005.txt)\" = agent-stopped ]"
  check edit_agent_stopped_cached "$f5" stop_edit
  check edit_agent_stopped_uncached "[ \"\$(tail -n 1 $R/src/b/late.txt)\" = agent-stopped ]" edit src/b/late.txt agent-stopped
  check agent_restart_clears_cached "$f5" agent start
  agent start 2>/dev/null
fi
d rm -f r20-notify >/dev/null
rm -rf "$dir"
