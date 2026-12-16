# Round 16: stable cloud-init instance-id (plan, no VM work yet)

Question: Lima writes a new cloud-init `instance-id` on every `limactl start`, so cloud-init treats
every start as the first boot of a new instance (about 1 to 1.5 s of a 6.3 s start). Is that needed,
and can the ID stay the same until the cloud-init input changes?

Short answer: the per-start ID is a blunt fix from 2021 for "changed network config is not applied".
It is not needed for that. cloud-init only needs a new ID when its own input (user-data, meta-data,
network-config) changes. Everything else Lima does in the guest runs every boot anyway, through
`boot.sh`. An ID derived from a hash of the three cloud-init files keeps the 2021 fix and removes the
first-boot work from unchanged restarts.

## 1. Why the ID changes today

- `pkg/cidata/cidata.go:209-210` (fork branch `lab/round15`, same in upstream `master`):
  ```go
  // change instance id on every boot so network config will be processed again
  args.IID = fmt.Sprintf("iid-%d", time.Now().Unix())
  ```
  `pkg/cidata/cidata.TEMPLATE.d/meta-data:1` is `instance-id: {{.IID}}`. `GenerateISO9660` runs on
  every host agent start (`pkg/hostagent/hostagent.go:207`), so every start gets a new ID.
- Introduced by commit `ab0dfc7a` "Change instance id on every start" by Jan Dubois,
  PR https://github.com/lima-vm/lima/pull/273 (merged 2021-09-28). The whole PR description: "That way
  cloud-init will do all the first-boot processing again to apply e.g. updated network configuration.
  Fixes #270". No review discussion.
- Issue https://github.com/lima-vm/lima/issues/270 (VPN with DNS): the reporter changed `dns:` in
  `lima.yaml` and found it had no effect after a restart. Only editing
  `/etc/netplan/50-cloud-init.yaml` helped. The cause: cloud-init's NoCloud datasource applies
  network config only on the `BOOT_NEW_INSTANCE` event by default
  (`cloudinit/sources/__init__.py`, `default_update_events = {NETWORK: {BOOT_NEW_INSTANCE}}`).
  A new ID per start was the quickest way to raise that event.

Later code now also relies on the per-start ID, in two places:

- Readiness markers. PR https://github.com/lima-vm/lima/pull/4679 (2026-03, jandubois) writes
  `LIMA_CIDATA_IID` into `/run/lima-ssh-ready`, `/run/lima-boot-done` and `/run/lima-fuse-ready`
  (`boot.sh:255`, `boot.Linux/07-etc-environment.sh:43`, `boot.Linux/35-setup-packages.sh:46`). The host
  agent compares the file content with `a.iid` (`pkg/hostagent/requirements.go:343,371,464`). The comment
  says: "The instance ID changes on every boot, so any value from a previous boot cycle will be different."
  This matters on FreeBSD, where the marker lives in `/var/run`, which survives a reboot. On Linux,
  `/run` is a tmpfs.
- SSH host key side effect. Issue https://github.com/lima-vm/lima/issues/678 (open since 2022): every
  start regenerated the host keys, because a new instance runs cc_ssh with `ssh_deletekeys: true`.
  jandubois: "Yes, this is unintended. Do you have any suggestion how to deal with this?" The fix came
  only with PR https://github.com/lima-vm/lima/pull/5687 (commit `70e0f470`, AkihiroSuda, merged
  2026-11-06, host key pinning). user-data now writes `/etc/cloud/cloud.cfg.d/99_lima_ssh_keep_host_keys.cfg`
  with `ssh_deletekeys: false`, with the comment "Lima changes the instance-id on every boot, and cloud-init
  regenerates the host keys for a new instance-id by default" (`user-data:153-160`).

I found no maintainer statement for or against stopping the per-start ID. A search of issues and PRs for
`instance-id`, `iid-`, `cloud-init every boot` and `/var/lib/cloud/instances` turned up nothing beyond the
links above.

## 2. What runs when, and what would be skipped

cloud-init module frequencies (from `cloudinit/config/cc_*.py`, current upstream):

| Module | Frequency | Lima input |
| --- | --- | --- |
| bootcmd | always | `provision: mode: boot`, NIC heal, ssh-over-vsock (`user-data:200`) |
| scripts_per_boot | always | runs `/var/lib/cloud/scripts/per-boot/00-lima.boot.sh`, which execs `boot.sh` from the cidata ISO |
| growpart, resizefs, update_hostname, update_etc_hosts | always | disk grow |
| users_groups, ssh (authorized_keys, host keys) | per-instance | user, uid, home, shell, sudo, SSH pubkeys |
| mounts | per-instance | 9p/virtiofs mounts, rosetta (`user-data:23-34`) |
| timezone | per-instance | `timezone:` (host TZ by default) |
| write_files | per-instance | boot.sh stub, FreeBSD rc script, `ssh_deletekeys` file |
| ca_certs | per-instance | `caCerts` |
| resolv_conf | per-instance | Alpine DNS |
| package_update_upgrade_install | per-instance | `upgradePackages` |
| set_hostname, seed_random, apt_configure, locale, keys_to_console, … | per-instance | distro defaults |
| network config rendering (init-local) | `BOOT_NEW_INSTANCE` only | `network-config` (MACs, metric, DNS) |

Lima's guest setup does not depend on per-instance runs. `boot.sh` runs every boot (scripts_per_boot on
cloud-init, an rc.d script on FreeBSD, fakecloudinit on macOS). It reads the freshly generated ISO and does
all of this: `/etc/environment` and `param.env`, `/etc/hosts`, host DNS, mounts fix-ups
(`05-lima-mounts.sh`), disks, guest agent install (`25-guestagent-base.sh`), dependency scripts
(`30-install-packages.sh`), containerd/nerdctl, `provision.system`, `provision.user`, `provision.data`,
`provision.yq`, and the readiness markers. A guest-side `sudo reboot` already boots with the same ID
today, because the ISO is generated only once per host agent start. So the boot scripts already cope with
"not a new instance".

With a stable ID, only the per-instance modules and network rendering are skipped. All of them write
persistent state (`/etc/passwd`, `authorized_keys`, `/etc/fstab`, `/etc/localtime`, `/etc/netplan`, CA
store, written files). That state stays correct as long as their input is unchanged. That is exactly the
condition D1 enforces.

Even with an unchanged ID, cloud-init re-reads the ISO on every boot. NoCloud's `check_instance_id` only
looks at `/var/lib/cloud/seed/nocloud*` and the kernel cmdline, not at the cidata disk, so the cache is
invalidated and the datasource is found again (`stages.py _restore_from_checked_cache`). It does not run
on a stale pickle.

Colima on top (`~/projects/vmm-lab/colima`) does not need per-start cloud-init:

- Its provision scripts are `system` or `dependency` (`environment/vm/lima/yaml.go:121-153,372-426`,
  `disk.go:115-139`), so they run every boot from `boot.sh`.
- `env` goes to `lima.env`/`etc_environment`, which is per boot.
- `network.dnsHosts` goes to `hostResolver.hosts`, which the host agent DNS serves.
- `ssh.localPort` is host side only.
- `loadDotSSHPubKeys: false` keeps the key stable.
- Mount, DNS-resolver or network changes on `colima start` change user-data or network-config, so they
  would change a hash-based ID.

Values that vary per start, and where they live:

| Value | Where | In user-data / network-config? |
| --- | --- | --- |
| `IID` (timestamp) | meta-data, `lima.env` | meta-data only |
| UDP/TCP DNS ports (`freeport` per start, `hostagent.go:162-172`) | `lima.env:64-65` | no |
| vsock port, virtio port (driver) | `lima.env:74-75` | no |
| SSH local port | host side, known_hosts | no |
| host DNS servers (only when `hostResolver` is off and not usernet/vz) | `network-config`, `resolv_conf` | yes, and a change should trigger a re-run (#270) |
| host time zone | `timezone:` | yes, and a change should trigger a re-run |
| proxy env (`propagateProxyEnv`) | `lima.env` / `etc_environment` | no |
| guest agent binary, nerdctl archive, boot scripts, provision scripts | ISO files | no (per boot) |

So a hash over the whole ISO would change on every start, because of the ports and the timestamp. A hash
over user-data, network-config and the hostname has no per-start input. Go templates range over maps in
sorted order, so the output is deterministic.

## 3. Options, ranked

### D1 (recommended): instance-id = hash of the cloud-init input; per-start nonce kept for the markers

Change:

- `pkg/cidata/template.go`: add a field `CloudInitInstanceID string` to `TemplateArgs`, and a function of
  about 15 lines. It renders the `user-data` and `network-config` templates with the same args, feeds them
  plus `args.Hostname` into SHA-256, and returns `iid-<16 hex>`.
- `pkg/cidata/cidata.go` `GenerateISO9660` (line 446-450): set `args.CloudInitInstanceID` after
  `ValidateTemplateArgs`, before `ExecuteTemplateCIDataISO`. Keep `args.IID` (timestamp) as it is. It
  remains the per-start nonce for `lima.env` and the readiness markers, so `requirements.go` and the boot
  scripts do not change. That avoids the FreeBSD `/var/run` stale-marker race.
- `meta-data:1`: `instance-id: {{.CloudInitInstanceID}}`.
- Keep the old behaviour when `upgradePackages: true`. The docs say "Upgrade the instance on boot", and
  today that effectively happens on every start. One line: use the timestamp ID when `args.UpgradePackages`.
- Unit test in `template_test.go`: same args give the same ID; a different `IID`, DNS port or env gives
  the same ID; a different mount, DNS, time zone or user gives a different ID.

About 30 to 40 lines in 3 files plus a test.

Expected saving: the per-instance modules and network rendering on unchanged restarts. Estimate 0.3 to
0.8 s of the 1 to 1.5 s. The rest (systemd units, datasource detection, ISO mount, `boot.sh`) stays. The
big items are network render plus `netplan generate`, `cc_mounts` (`systemctl daemon-reload`),
users/ssh/keys_to_console, apt_configure/locale, and `update-ca-certificates` when `caCerts` is set.
Measure before claiming a number (section 4).

Side benefits worth naming in an upstream PR:

- No new `/var/lib/cloud/instances/iid-<ts>` directory per start. cloud-init never prunes them.
- No per-start package upgrade surprise (unless `upgradePackages`).
- The #678 / `ssh_deletekeys` workaround becomes a second safety net instead of the only one.

Risks:

- Stale config: none for cloud-init input, because any change there changes the hash. Config that is not
  cloud-init input is applied by `boot.sh` every boot, as today.
- Per-instance modules do not retry a failure. A module that failed once (`helpers.py` writes the semaphore
  before running) is not retried on the next start, while today every start retries it. This is a minor
  behaviour change and is visible in `cloud-init status --long`.
- SSH host keys: unaffected. They are kept already (`ssh_deletekeys: false`), and fewer cc_ssh runs only
  lowers the risk.
- Users: unaffected while user, uid, home and keys are unchanged. Any change produces a new hash.
- Snapshot restore or disk swap: if the disk was provisioned under another ID, cloud-init runs fully,
  which is correct.
- Alpine diskless (root on tmpfs): cloud-init state is on tmpfs at cloud-init time, so every boot is a
  first boot either way. Neutral.
- WSL2, macOS and FreeBSD (nuageinit runs once via firstboot): they do not use the cloud-init instance
  logic. Neutral.
- Downgrade: older Lima writes a timestamp ID, so the next start is a full run. Harmless.

Upstream chance: moderate to good. It keeps #273's intent (a network change is applied) and closes the
root cause of #678 that jandubois called unintended. The default changes for every Linux guest, though, so
expect a request for a test in `hack/test-templates.sh`. A restart with a DNS or mount change is a natural
test there. Fallback if maintainers want it opt-in: see "Simpler variant" below.

### D2: fixed instance-id, per-start work moved to per-boot

The ID becomes constant per instance, for example a hash of the instance name. Network config would then
be reapplied with cloud-init's own switch `updates: {network: {when: [boot]}}` in user-data (documented in
cloud-init `explanation/events.rst`, "Apply network config every boot"). Mounts, timezone, users and keys,
CA certs and write_files would move to boot scripts, or be forced with `[module, always]` entries in the
module lists.

- Saving: smaller than D1, because the moved modules now run every boot. Network re-rendering every boot
  costs about the same as today's network part.
- Code: user-data rework plus new boot scripts, roughly 100+ lines. Overriding module lists in user-data
  replaces the distro's list and drops distro modules.
- Risks: higher. It re-implements cloud-init modules in shell, so distro differences (Alpine, Arch,
  openSUSE, Fedora/SELinux) become Lima's problem. `cc_users_groups` and `cc_mounts` are not idempotent
  for removals.
- Upstream chance: low. More code, it duplicates cloud-init, and no benefit over D1.

### D3: keep as is

- No saving, no work, no risk. The costs remain: about 1 to 1.5 s of cloud-init per start, one new
  `/var/lib/cloud/instances` directory per start, a package upgrade on every start with `upgradePackages`,
  and dependence on the `ssh_deletekeys` file.

### Simpler, upstream-friendly variant

The same D1 code behind an opt-in. Lima has no knob for this today. The least invasive opt-in is a host
env var read in `GenerateISO9660`, for example `LIMA_CIDATA_STABLE_INSTANCE_ID=1`, which falls back to
the timestamp when unset. No `lima.yaml` schema change or docs for a new field are needed. The default can
be flipped in a later release. Colima could set the variable for its `limactl` calls. For the lab, D1
without opt-in is simplest. For upstream, open the PR as D1 default-on with the rationale above, and offer
the env var if a maintainer asks for opt-in.

## 4. Reversible test on the VM later (when it is free)

Preparation (host only):

1. In the Lima fork, branch `lab/round16-stable-iid` from `lab/round15`, apply D1, run
   `go test ./pkg/cidata/...`, and build `limactl` the same way as in earlier rounds. Keep the current
   binary as a backup copy.

Baseline (current binary):

2. `limactl stop && limactl start` (or `colima stop && colima start`) 5 times. Record the start time
   (same method as in round 15).
3. After each start, in the guest:
   ```sh
   cloud-init query instance-id
   cloud-init analyze show -i /var/log/cloud-init.log | tail -40   # per-stage, per-module time, last boot
   cloud-init analyze blame | head -20
   ls /var/lib/cloud/instances | wc -l
   ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
   ```

D1 binary:

4. Install the patched `limactl`, then start. The first start has a new (hash) ID, so a full run is
   expected. Restart 5 times and record the same data. Expected results:
   - the instance-id is identical across restarts
   - `/var/log/cloud-init.log` has lines like `config-users_groups already ran (freq=once-per-instance)`
     and `No network config applied. Neither a new instance nor datasource network update allowed`
   - the instances count does not grow
   - the host key fingerprint is unchanged
   - `limactl` reaches READY. This checks the markers, which still use the per-start nonce.
5. Change tests. Each one must produce a new ID and a full run, and the change must show in the guest:
   - Add or remove a mount (edit `lima.yaml` or `colima start --mount …`): check `/etc/fstab` and `mount`.
   - Change `dns:` (or `colima start --dns 1.1.1.1`): check `resolvectl dns` and
     `/etc/netplan/50-cloud-init.yaml`.
   - Change the time zone (`timezone:` in `lima.yaml`): check `timedatectl`.
6. Non-cloud-init changes must keep the ID and still be applied:
   - Change a `provision: mode: system` script: its output is in the guest after restart.
   - Change `env:`: check `/etc/environment`.
7. Regression check: `limactl shell <inst> true`, `docker info` via Colima, guest agent port forwarding.

Revert:

8. Put the backup `limactl` back. The next start writes a timestamp ID, so a full run happens and the old
   behaviour is back. No guest cleanup is needed. Optionally remove the old instance dirs:
   `sudo rm -rf /var/lib/cloud/instances/iid-*` (keep the target of `/var/lib/cloud/instance`).

Decision rule: adopt D1 if the restart start time drops measurably (more than 0.2 s median over 5) and
steps 4 to 7 pass. Otherwise keep D3 and record the measured per-instance cost.
