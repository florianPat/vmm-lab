#!/bin/bash
# Self-test of install.sh with a fake Colima in a temporary HOME: exit codes, and the VM restart after a run that
# stopped half way. Touches no VM.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
export HOME=$t/home CALLS=$t/calls FAIL=
b=$t/bundle
mkdir -p "$HOME" "$t/path" "$b/payload"/{bin,lib,libexec,guest}
cp "$here/install.sh" "$b/"
printf 'bundle test-1\nkernel 7\n' >"$b/MANIFEST"
touch "$b"/{README.md,lab-notes.md,uninstall.sh}
echo one >"$b/payload/lib/libkrun.1.dylib"
echo one >"$b/payload/libexec/krunkit-bin"
printf '#!/bin/bash\n' | tee "$t/path/codesign" >"$b/payload/bin/krun-autostart"
cp "$b/payload/bin/krun-autostart" "$b/payload/bin/krun-volumes"
printf '#!/bin/bash\n[[ $1 == context && $2 == inspect || $1 == compose ]] && exit 1\nexit 0\n' >"$t/path/docker"
export HOMEBREW_PREFIX=$t/brew DOCKER_CONFIG=$t/docker
mkdir -p "$t/brew/lib/docker/cli-plugins"
cp "$t/path/docker" "$t/brew/lib/docker/cli-plugins/docker-compose"
chmod +x "$t/brew/lib/docker/cli-plugins/docker-compose"
cat >"$b/payload/bin/krun-colima" <<'F'
#!/bin/bash
echo "$1" >>"$CALLS"
[[ $1 == "$FAIL" ]] && exit 1
case $1 in
  start) mkdir -p "$HOME/.krun-lab/home/krun"; printf 'docker:\n  x: 1\nmounts:\n  - location: /x\n' >"$HOME/.krun-lab/home/krun/colima.yaml" ;;
  ssh) echo "result kernel=7 reboot=0" ;;
esac
F
chmod +x "$t/path"/* "$b/payload/bin"/*
export PATH=$t/path:$PATH
fail=0
run() { # <label> <expected exit> <expected colima calls besides status and ssh>
  : >"$CALLS"
  bash "$b/install.sh" >"$t/log" 2>&1
  local rc=$? calls
  calls=$(grep -vE '^(status|ssh)$' "$CALLS" | paste -sd' ' -)
  if [[ $rc == "$2" && $calls == "$3" ]]; then echo "ok    $1"; else echo "FAIL  $1: exit $rc, calls '$calls'"; tail -5 "$t/log"; fail=1; fi
}

FAIL=status run "new profile, verification fails (fake guest)" 6 start
[[ -e $HOME/.krun-lab/MANIFEST ]] && { echo "FAIL  MANIFEST written by a failed run"; fail=1; }
run "unfinished run restarts the VM although no file differs" 6 "stop start"
echo two >"$b/payload/lib/libkrun.1.dylib"
FAIL=stop run "VM does not stop" 4 stop
FAIL=ssh run "provisioning fails" 5 "stop start"
rm "$HOME/.krun-lab/.unfinished-krun"
run "finished run leaves the VM alone" 6 ""
((fail)) || echo "all ok"
links=$(cd "$DOCKER_CONFIG/cli-plugins" 2>/dev/null && ls)
[[ $links == docker-compose ]] && echo "ok    only the missing compose plugin is linked" ||
  { echo "FAIL  plugin links: '$links'"; fail=1; }
exit $fail
