#!/bin/sh
# Read-only: can the krun guest's kernel change without user action? Run inside the guest.
echo "== packages"; dpkg-query -W -f='${Package} ${Version} ${db:Status-Abbrev}\n' unattended-upgrades 'linux-image-*' 'linux-generic*' 'linux-virtual*' 'linux-headers-*' 'linux-modules-*' dkms 2>/dev/null | grep -v '^\S* \S* un'
echo "== apt-mark showhold: $(apt-mark showhold | tr '\n' ' ')"
echo "== timers"; systemctl list-timers --all --no-pager | grep -E 'apt|unattended' ; systemctl is-enabled apt-daily.timer apt-daily-upgrade.timer unattended-upgrades.service 2>&1 | paste - - -
echo "== /etc/apt/apt.conf.d"; ls /etc/apt/apt.conf.d
for f in /etc/apt/apt.conf.d/20auto-upgrades /etc/apt/apt.conf.d/10periodic; do echo "-- $f"; cat "$f" 2>/dev/null; done
echo "-- 50unattended-upgrades (active lines)"; grep -v -E '^\s*//|^\s*$' /etc/apt/apt.conf.d/50unattended-upgrades 2>/dev/null
echo "-- apt-config dump (Unattended/Periodic)"; apt-config dump | grep -E '^(APT::Periodic|Unattended-Upgrade)' 
echo "== kernel origin"; apt-cache policy linux-image-generic-hwe-24.04 linux-generic-hwe-24.04 linux-image-generic 2>/dev/null | grep -E '^\S|Installed|Candidate'
apt-cache policy linux-image-7.0.0-44-generic | head -8
echo "== kernels in /boot"; ls -1 /boot/vmlinuz-* ; uname -r
echo "== grub"; grep -v -E '^\s*#|^\s*$' /etc/default/grub; ls /etc/default/grub.d/; cat /etc/default/grub.d/*.cfg
grep -E "^\s*(menuentry|submenu)|set default" /boot/grub/grub.cfg | head -8
echo "== cloud-init apt settings"; grep -rn -E 'unattended|package_upgrade|apt' /etc/cloud/cloud.cfg.d/ 2>/dev/null | head; grep -rn -i -E 'unattended|package_upgrade|package_update' /var/lib/cloud/instance/user-data.txt /var/lib/cloud/instance/cloud-config.txt 2>/dev/null | head
echo "== last unattended-upgrades runs"; ls -la /var/log/unattended-upgrades/ 2>/dev/null; tail -5 /var/log/unattended-upgrades/unattended-upgrades.log 2>/dev/null
grep -h -E ' (install|upgrade) linux-' /var/log/dpkg.log* 2>/dev/null | tail -5
echo "== needrestart / reboot policy"; cat /var/run/reboot-required 2>/dev/null; grep -E 'Automatic-Reboot' /etc/apt/apt.conf.d/* 2>/dev/null
