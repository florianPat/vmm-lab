#!/bin/bash
# Self-test of the SSH agent link in libexec/colima, with a fake ssh and a fake Colima. Touches no VM.
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/libexec"
cp "$here/files/krun-colima" "$t/bin/"; cp "$here/files/colima" "$t/libexec/"
printf '#!/bin/bash\necho "host localhost"\n[[ -z $AGENT ]] || echo "identityagent $AGENT"\nexit "${SSH_RC:-0}"\n' >"$t/libexec/ssh"
printf '#!/bin/bash\necho "${SSH_AUTH_SOCK:-none} $(readlink "${SSH_AUTH_SOCK:-/}")"\nexit "${RC:-0}"\n' >"$t/libexec/colima-bin"
chmod +x "$t"/*/*
link=$t/home/ssh-agent.sock
fail=0
check() { # <label> <expected exit> <expected output> <expected link target>
  if [[ $rc == "$2" && $out == "$3" && $(readlink "$link") == "$4" ]]; then echo "ok    $1"
  else echo "FAIL  $1: exit $rc, '$out', link '$(readlink "$link")'"; fail=1; fi
}
run() { out=$(env HOME=/h "$@" 2>&1); rc=$?; }
run AGENT= SSH_AUTH_SOCK=/std "$t/bin/krun-colima" start
check "standard agent" 0 "/std " ""
run AGENT= SSH_RC=255 SSH_AUTH_SOCK=/std "$t/bin/krun-colima" start
check "broken SSH config does not stop the start" 0 "/std " ""
run AGENT="~/Group Containers/a.sock" SSH_AUTH_SOCK=/std "$t/bin/krun-colima" start -p krun
check "starts with the standard agent, then links the configured one" 0 "$link /std" "/h/Group Containers/a.sock"
run AGENT=/other SSH_AUTH_SOCK=/std RC=3 "$t/bin/krun-colima" restart
check "exit code of a failed start" 3 "$link /std" /std
run AGENT=/other SSH_AUTH_SOCK=/std "$t/bin/krun-colima" status
check "other commands do not touch the link" 0 "/std " /std
((fail)) || echo "all ok"
exit $fail
