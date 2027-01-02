// SPDX-License-Identifier: GPL-2.0
/*
 * A vCPU that waits for the disk stays awake for poll_us before it sleeps. Waking a sleeping vCPU takes macOS longer
 * than a small write or fsync itself.
 */
#include <linux/module.h>
#include <linux/cpuidle.h>
#include <linux/kprobes.h>
#include <linux/sched/idle.h>
#include <linux/sched/clock.h>
#include <asm/barrier.h>

static unsigned int poll_us = 50;
module_param(poll_us, uint, 0644);
MODULE_PARM_DESC(poll_us, "time to stay awake before sleeping, in microseconds (0: off)");

static unsigned int hold_us = 1000;
module_param(hold_us, uint, 0644);
MODULE_PARM_DESC(hold_us, "how long after the last wait for the disk vCPUs still stay awake, in microseconds");

static unsigned int (*iowait_tasks)(void);
static u64 last_io;

static bool disk_active(void)
{
	u64 now = local_clock();

	if (iowait_tasks()) {
		WRITE_ONCE(last_io, now);
		return true;
	}
	/* Signed: the clocks of two vCPUs can differ a little. */
	return (s64)(now - READ_ONCE(last_io)) < (s64)READ_ONCE(hold_us) * NSEC_PER_USEC;
}

static void poll(void)
{
	u64 end = local_clock() + (u64)READ_ONCE(poll_us) * NSEC_PER_USEC;

	raw_local_irq_enable();
	if (!current_set_polling_and_test()) {
		while (!need_resched() && local_clock() < end)
			cpu_relax();
	}
	raw_local_irq_disable();
	current_clr_polling();
}

static int krun_idle_enter(struct cpuidle_device *dev, struct cpuidle_driver *drv, int index)
{
	if (READ_ONCE(poll_us) && disk_active()) {
		poll();
		if (need_resched())
			return index;
	}
	dsb(sy);
	wfi();
	return index;
}

static struct cpuidle_driver krun_idle = {
	.name = "krun_idle",
	.owner = THIS_MODULE,
	.states = {
		{ .enter = krun_idle_enter, .name = "WFI", .desc = "poll for the disk, then WFI" },
	},
	.state_count = 1,
};

static int __init krun_idle_init(void)
{
	/* nr_iowait() is not exported to modules. */
	struct kprobe kp = { .symbol_name = "nr_iowait" };
	int ret = register_kprobe(&kp);

	if (ret)
		return ret;
	iowait_tasks = (void *)kp.addr;
	unregister_kprobe(&kp);
	return cpuidle_register(&krun_idle, NULL);
}

static void __exit krun_idle_exit(void)
{
	cpuidle_unregister(&krun_idle);
}

module_init(krun_idle_init);
module_exit(krun_idle_exit);
MODULE_DESCRIPTION("Keeps vCPUs of a krun VM awake while the disk is busy");
MODULE_LICENSE("GPL");
