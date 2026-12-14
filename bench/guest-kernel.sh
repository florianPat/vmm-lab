#!/usr/bin/env bash
# Usage: guest-kernel.sh <uname -r of an installed kernel>  -- default kernel of the krun guest from the next boot on
set -euo pipefail
lab=$(cd "$(dirname "$0")/.." && pwd)
export PATH=$lab/bin:$PATH
colima ssh -p krun -- sudo sh -c "test -e /boot/vmlinuz-$1 && echo 'GRUB_DEFAULT=\"Advanced options for Ubuntu>Ubuntu, with Linux $1\"' > /etc/default/grub.d/99-lab-kernel.cfg && update-grub 2>&1 | tail -1"
