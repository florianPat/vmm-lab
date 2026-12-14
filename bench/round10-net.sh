#!/usr/bin/env bash
# Usage: round10-net.sh <docker-context>
# host.docker.internal to a host HTTP server on 127.0.0.1 and on all interfaces, public DNS, ssh-agent socket.
set -uo pipefail
ctx=$1
dir=$(mktemp -d)
echo ok >"$dir/index.html"
python3 -m http.server 18765 --bind 127.0.0.1 --directory "$dir" >/dev/null 2>&1 & lo=$!
python3 -m http.server 18766 --bind 0.0.0.0 --directory "$dir" >/dev/null 2>&1 & any=$!
trap 'kill $lo $any 2>/dev/null; wait $lo $any 2>/dev/null; rm -rf "$dir"' EXIT
sleep 1
docker --context "$ctx" run --rm alpine:3 sh -c '
  echo "host.docker.internal: $(getent hosts host.docker.internal | head -1)"
  for p in 18765 18766; do
    printf "port %s: " $p; wget -q -T 3 -O - http://host.docker.internal:$p/ 2>&1 || echo "failed"
  done
  echo "dns www.example.com: $(nslookup www.example.com 2>&1 | grep -A1 "^Name" | tail -1)"
  echo "resolv.conf: $(grep nameserver /etc/resolv.conf | tr "\n" " ")"
'
docker --context "$ctx" run --rm -v /run/host-services/ssh-auth.sock:/agent.sock -e SSH_AUTH_SOCK=/agent.sock alpine:3 sh -c '
  ls -l /agent.sock; apk add -q openssh-client >/dev/null 2>&1; ssh-add -l >/dev/null 2>&1; echo "ssh-add -l exit $? (0 keys listed, 1 agent without keys, 2 no agent)"
'
