#!/bin/bash
# Usage: round15-guest.sh apply|revert <idea>: reversible guest changes of round 15 (lab VM must be running).
# idea 3: no containerd/docker at boot, krun-files pulled in by docker.service. idea 7: wait-online for IPv4
# only, no cfg80211 autoload (networkd probes nl80211). idea 4b: trimmed cloud-init module lists.
. "$(dirname "$0")/round15-lib.sh"
case $1-$2 in
apply-3) kssh sudo bash -c 'set -e; cp -n /etc/systemd/system/krun-files.service /root/krun-files.service.r15
  systemctl disable -q krun-files docker.service docker.socket containerd.service
  sed -i "/^Wants=docker.service/d; s/^WantedBy=multi-user.target/WantedBy=docker.service/" /etc/systemd/system/krun-files.service
  systemctl daemon-reload; systemctl enable -q krun-files' ;;
revert-3) kssh sudo bash -c 'set -e; systemctl disable -q krun-files; cp /root/krun-files.service.r15 /etc/systemd/system/krun-files.service
  rm /root/krun-files.service.r15; systemctl daemon-reload; systemctl enable -q krun-files docker.service docker.socket containerd.service' ;;
apply-7) kssh sudo bash -c 'set -e; d=/etc/systemd/system/systemd-networkd-wait-online.service.d; mkdir -p $d
  printf "[Service]\nExecStart=\nExecStart=/usr/lib/systemd/systemd-networkd-wait-online --ipv4\n" >$d/r15.conf
  echo "blacklist cfg80211" >/etc/modprobe.d/r15-no-cfg80211.conf; systemctl daemon-reload' ;;
revert-7) kssh sudo bash -c 'set -e; rm -r /etc/systemd/system/systemd-networkd-wait-online.service.d /etc/modprobe.d/r15-no-cfg80211.conf
  systemctl daemon-reload' ;;
state-*) kssh sudo bash -c 'systemctl is-enabled krun-files docker.service docker.socket containerd.service | tr "\n" " "
  md5sum /etc/systemd/system/krun-files.service; ls /etc/systemd/system/systemd-networkd-wait-online.service.d /etc/modprobe.d/r15* /etc/cloud/cloud.cfg.d/ 2>&1 | tr "\n" " "; echo' ;;
*) echo "usage: $0 apply|revert|state <idea>" >&2; exit 2 ;;
esac
