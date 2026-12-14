#!/bin/sh
# Prints kernel, cmdline, CPU vulnerability state, LSMs and security-relevant config of the running kernel.
uname -a
echo "cmdline: $(cat /proc/cmdline)"
for f in /sys/devices/system/cpu/vulnerabilities/*; do echo "vuln $(basename "$f"): $(cat "$f")"; done
echo "lsm: $(cat /sys/kernel/security/lsm 2>/dev/null)"
echo "audit_enabled: $(cat /proc/sys/kernel/audit_enabled 2>/dev/null) apparmor enabled: $(cat /sys/module/apparmor/parameters/enabled 2>/dev/null)"
echo "nproc: $(nproc)"
cfg=/proc/config.gz; [ -e $cfg ] && cat_cfg="zcat $cfg" || cat_cfg="cat /boot/config-$(uname -r)"
$cat_cfg 2>/dev/null | grep -E '^CONFIG_(AUDIT|AUDITSYSCALL|SECURITY_APPARMOR|SECURITY_SELINUX|MITIGATE_SPECTRE_BRANCH_HISTORY|CPU_MITIGATIONS|UNMAP_KERNEL_AT_EL0|HARDEN_BRANCH_PREDICTOR|ARM64_PTR_AUTH_KERNEL|ARM64_BTI_KERNEL|RANDOMIZE_BASE|HZ|PREEMPT|PREEMPT_DYNAMIC|NO_HZ_IDLE|NO_HZ_FULL|LSM|INIT_ON_ALLOC_DEFAULT_ON|INIT_ON_FREE_DEFAULT_ON|INIT_STACK_ALL_ZERO|FORTIFY_SOURCE|STACKPROTECTOR_STRONG|VMAP_STACK|SHADOW_CALL_STACK|RANDOMIZE_KSTACK_OFFSET_DEFAULT|SECURITY_YAMA|SECCOMP|BPF_LSM|KFENCE|SLAB_FREELIST_HARDENED|HARDENED_USERCOPY|DEBUG_LIST|LIST_HARDENED|BUG_ON_DATA_CORRUPTION|SCHED_CORE|ZERO_CALL_USED_REGS)=' | sort
