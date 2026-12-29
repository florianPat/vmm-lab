// SPDX-License-Identifier: GPL-2.0
/* cpuidle driver for a VM: poll briefly when the governor expects a short idle, because a WFI leaves the VM. */
#include <linux/module.h>
#include <linux/cpuidle.h>
#include <linux/sched/idle.h>
#include <linux/sched/clock.h>
#include <asm/barrier.h>

static unsigned int poll_us = 20;
module_param(poll_us, uint, 0644);

static int krun_poll(struct cpuidle_device *dev, struct cpuidle_driver *drv, int index)
{
	u64 end = local_clock() + (u64)READ_ONCE(poll_us) * NSEC_PER_USEC;

	dev->poll_time_limit = false;
	raw_local_irq_enable();
	if (!current_set_polling_and_test()) {
		while (!need_resched()) {
			cpu_relax();
			if (local_clock() > end) {
				dev->poll_time_limit = true;
				break;
			}
		}
	}
	raw_local_irq_disable();
	current_clr_polling();
	return index;
}

static int krun_wfi(struct cpuidle_device *dev, struct cpuidle_driver *drv, int index)
{
	dsb(sy);
	wfi();
	return index;
}

static struct cpuidle_driver krun_idle = {
	.name = "krun_idle",
	.owner = THIS_MODULE,
	.states = {
		{ .enter = krun_poll, .name = "POLL", .desc = "poll", .flags = CPUIDLE_FLAG_POLLING },
		{ .enter = krun_wfi, .name = "WFI", .desc = "WFI", .exit_latency = 15, .target_residency = 20 },
	},
	.state_count = 2,
};

static int __init krun_idle_init(void)
{
	return cpuidle_register(&krun_idle, NULL);
}

static void __exit krun_idle_exit(void)
{
	cpuidle_unregister(&krun_idle);
}
module_init(krun_idle_init);
module_exit(krun_idle_exit);
MODULE_DESCRIPTION("cpuidle driver with guest-side polling");
MODULE_LICENSE("GPL");
