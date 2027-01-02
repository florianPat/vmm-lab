# krun lab stack for Colima

Status: experimental. Nothing of this is upstream yet; the patches live on local lab branches. Use it to try the
setup on your own Mac and report what you see, not for work you cannot afford to lose.

## What it is

A Colima profile whose VM runs on krunkit with a patched libkrun, a guest kernel module and a small guest agent.
Compared with Docker Desktop (Docker VMM) it makes bind-mounted project files faster to read, stat and write and
shows host edits in containers within milliseconds, file watchers in containers included. The measurements are in
`lab-notes.md` (rounds 5 to 11).

Everything is installed into `~/.krun-lab`: the lab builds of Colima, Lima, krunkit and the patched libkrun, a
krunkit wrapper and the VM itself. Homebrew's colima, lima and krunkit, Docker Desktop and your other Colima
profiles are not changed. The installer needs no sudo on the Mac.

## Requirements

- A Mac with Apple Silicon (Intel Macs are not supported) and macOS 27.3 or newer.
- The docker CLI, for example from Docker Desktop or `brew install docker docker-compose docker-buildx`. The installer
  links the two Homebrew plugins into `~/.docker/cli-plugins` when docker does not find them.
- About 15 GiB of free disk space and internet access from the VM (Ubuntu packages, Docker Hub).

## Install

    tar -xzf krun-lab-<version>.tar.gz
    cd krun-lab-<version>
    ./install.sh

Options:

| Option | Default | Meaning |
| --- | --- | --- |
| `--profile NAME` | `krun` | Colima profile name; the docker context is `colima-NAME` |
| `--cpus N` | all cores | VM CPUs |
| `--memory GiB` | half the Mac's memory, 4–16 | VM memory: 8 GiB Mac 4, 16 GiB 8, 24 GiB 12, 32 GiB or more 16 |
| `--disk GiB` | 100 | Docker data disk, a sparse file: it takes only the space Docker uses on the Mac |
| `--no-activate` | | do not switch the docker context to the new profile |
| `--no-autostart` | | do not start the VM when you log in (the default starts it, see Use it) |

The first run takes a few minutes: it creates the VM, installs Ubuntu's HWE kernel 7.0, the patched virtiofs
module, the notify agent and `apparmor=0 swiotlb=2048` on the kernel command line, restarts the VM and checks the result.
It also sets the Docker daemon like Docker Desktop: build cache limit 20 GB, and networks as /24 from
172.16.0.0/12 (about 4096 instead of Docker's 31, for many Compose projects at once). A `docker:` section you
changed in the profile's `colima.yaml` stays as it is.
Running it again is safe; it only changes what is missing and checks again. For a profile that exists, only the
options you pass change it (`--cpus`, `--memory`, `--disk`, `--no-activate`); the others keep their saved values.

Without `--no-activate` your docker context now points to the new profile.

## Use it

    docker context use colima-krun        # this profile
    docker context use desktop-linux      # Docker Desktop for one moment (to leave krun: Going back)
    docker --context colima-krun ps       # one command against the profile

Start and stop the VM with `~/.krun-lab/bin/krun-colima start -p krun` and `... stop -p krun` (add
`~/.krun-lab/bin` to your PATH if you like). Use this command and not Homebrew's `colima`: only it knows about
the profile. Stopping the VM removes its docker context, starting it creates it again.

The VM starts when you log in, through the LaunchAgent `~/Library/LaunchAgents/local.krun-lab.krun.plist`; it
stays stopped if you stopped it, until the next login. The same agent shuts the VM down when you log out or turn
off the Mac; without it macOS ends the VM like a power cut. Turn both off or on again with
`~/.krun-lab/bin/krun-autostart off -p krun` (or `on`); `install.sh` keeps your choice. `krun-unconfigure` turns it
off, `krun-configure` on.

CPUs and memory: `install.sh --cpus N --memory GiB` sets them at install. To change them later, stop the VM and
start it with new values; they are saved for every later start:

    ~/.krun-lab/bin/krun-colima stop -p krun
    ~/.krun-lab/bin/krun-colima start -p krun --cpu 6 --memory 12

All cores (the default) is fine: idle vCPUs cost nothing. The VM takes memory only as containers use it, but its
page cache grows to the VM size and goes back to macOS only slowly. macOS with an IDE and a browser needs 6–8 GiB,
one Compose project 2–3 GiB, several with builds 6–8 GiB. Below 4 GiB for the VM is not worth it, above 16 GiB
brings nothing.

## SSH keys in containers

No agent container is needed. The VM forwards the SSH agent of the Mac to a fixed path, the one Docker Desktop uses too:

    services:
      app:
        volumes: ["/run/host-services/ssh-auth.sock:/ssh-agent"]
        environment: { SSH_AUTH_SOCK: /ssh-agent }

- Keys: whatever `ssh-add -l` lists on the Mac. Private keys never enter the VM. Any user in the container may use the
  agent, but only in containers that mount it.
- An agent set as `IdentityAgent` for all hosts in `~/.ssh/config` (1Password, Secretive) is used instead of the macOS
  one. After changing it, restart the VM.
- New profiles have this switched on. In an older one, set `forwardAgent: true` in `~/.krun-lab/home/krun/colima.yaml`
  and restart the VM; `false` switches it off.
- Key files work as well: `volumes: ["~/.ssh:/root/.ssh:ro"]`. If the config contains `UseKeychain`, put
  `IgnoreUnknown UseKeychain` above it, otherwise `ssh` on Linux stops with an error.
- `known_hosts` has to come from the image or from the mounted `~/.ssh`.

To give the agent to every container without touching the projects:

    ~/.krun-lab/bin/krun-ssh-agent on       # off, status; in ColimaUI: Settings, Runtime

- It is off by default: any container, also one from an image you do not know, can then sign in with your keys.
- Containers get it at their next start. `SSH_AUTH_SOCK` is set for `docker exec` too. A project that sets its own
  `SSH_AUTH_SOCK` keeps that.
- `/etc/ssh/ssh_known_hosts` comes with the host keys of GitHub, GitLab, Bitbucket, Azure DevOps and Codeberg, unless the
  image has that file. `krun-ssh-agent on --mac-hosts` uses your own `~/.ssh/known_hosts` instead, copied at each start of
  a container; every container can then read which servers you know.
- Builds do not get the agent; use `RUN --mount=type=ssh` and `docker build --ssh default` there.

## When the Mac crashes

A database in a container waits until its data is on the disk (`fsync`). By default the VM does not wait for the SSD there;
it writes the data out about one second later. This makes databases faster.

| What happens | What you can lose |
| --- | --- |
| a container or the VM crashes or is killed | nothing that was written |
| macOS crashes, or the Mac loses power | the last one or two seconds; in the worst case the file system of the VM is damaged, and with it **all volumes and images** |

Your project folders are on the Mac and not affected. **Do not keep data only in a volume if you cannot create it again:** make
a dump, or keep it in a project folder.

If you prefer the safe way, every `fsync` can wait for the disk again. Writes with `fsync` then take about twice as long:

    ~/.krun-lab/bin/krun-disk-sync on       # off, status
    ~/.krun-lab/bin/krun-colima restart -p krun

## Switching from Docker Desktop

- Volumes do not move by themselves. Copy them with `krun-migrate` while both Docker Desktop and the profile run.
  Stop databases there first, so the copy is consistent. It only reads Docker Desktop, keeps names and labels, so Compose projects find their data, skips volumes in use by
  running containers and volumes that already exist on the profile, and compares file counts after each copy:

      ~/.krun-lab/bin/krun-migrate --dry-run      # list what would be copied
      ~/.krun-lab/bin/krun-migrate                # all named volumes; or name some: krun-migrate myapp_database
      ~/.krun-lab/bin/krun-migrate --images       # optional: images too (registry images are pulled again)

  Never let the profile use Docker Desktop's disk directly: one ext4 disk in two VMs corrupts every volume on it.
- Switch with `docker context use colima-krun` (or `DOCKER_HOST=unix://$HOME/.krun-lab/home/krun/docker.sock` for
  one shell), and back with `docker context use desktop-linux`.
- Docker Desktop and the profile can run at the same time, but only one of them can publish a port
  such as 80 or 443. Stop a proxy on one engine before you start it on the other.

### Removing Docker Desktop

The VM does not need Docker Desktop, but the `docker` command on the Mac, compose, buildx and the login helper for
registries usually come from it. While it is still installed:

    ~/.krun-lab/bin/krun-docker-tools         # shows what still comes from Docker Desktop
    ~/.krun-lab/bin/krun-docker-tools --fix   # installs that with Homebrew and adapts ~/.docker/config.json

Registry logins stay valid, both login helpers use the same entries in the macOS keychain. Then work with the profile
for a while: uninstalling Docker Desktop deletes its volumes and images. Do not use `brew uninstall --zap`, it also
deletes `~/.docker` with docker's settings and contexts.

If Docker Desktop is gone already, install the tools with
`brew install docker docker-compose docker-buildx docker-credential-helper` and run `install.sh` again.

## Switching from Homebrew Colima

`krun-migrate --from colima` takes over a Homebrew Colima profile (`--from colima:NAME` for a profile other than
`default`; runtime docker only). Both the Homebrew profile and the krun profile must run when you start it:

    ~/.krun-lab/bin/krun-migrate --from colima --dry-run   # shows clone or copy, engine versions and space
    ~/.krun-lab/bin/krun-migrate --from colima

- **Disk clone** (Colima 0.9 and newer with vmType `vz` or `krunkit`): Colima keeps all Docker data (volumes, images,
  containers, networks, build cache) on a separate raw disk, `~/.colima/_lima/_disks/colima-NAME/datadisk`, mounted
  in its VM under `/var/lib/docker` and `/var/lib/containerd`. krun-migrate stops the Homebrew profile, stops the
  krun profile, puts an APFS clone of that disk in place of the krun profile's data disk and starts krun again. The
  clone takes seconds and no extra space at first; the Homebrew profile and its disk stay untouched, and both can
  run afterwards because each has its own file. The krun profile's previous data disk is kept next to it
  (`datadisk.before-migrate`); the command prints how to delete it or go back to it (`--replace` deletes it right
  away). Containers with a restart policy start on krun as they did on Colima. A clone smaller than the krun profile's
  `--disk` is grown to it; a larger one keeps its size (it takes only what is used on the Mac).
- It clones only when the krun engine can read the data: same storage driver (Colima's default containerd image
  store on both), source engine not newer than krun's, both disks on the same APFS volume, and the krun profile has
  no volumes or containers yet (`--force` clones anyway; they stay on the backup disk).
- Otherwise (Colima 0.8 and older keep the data on the VM disk; vmType `qemu` uses qcow2; one of the checks above
  failed; or you named volumes) it copies volumes and images through containers, as from Docker Desktop, and
  says why.

## Disk space

Before it copies anything krun-migrate estimates what the copy needs (volume sizes from `docker system df -v`,
image sizes) and compares it with the free space on the Mac and inside the krun VM's data disk. It stops before the
copy unless at least max(10 % of the copy, 5 GiB) stays free on both, and prints what it needs and what is free:

    space on the Mac (/System/Volumes/Data): needs 12.3 GiB, 40.0 GiB free

A disk clone counts as 0 bytes, but the 5 GiB minimum still applies: the clone grows as krun writes to it.

## Going back

    ~/.krun-lab/bin/krun-unconfigure -p krun

stops the krun VM (after unmounting `krun-files`) and switches the docker context back to the one that was active
before `install.sh` (for installs made before this command existed: `desktop-linux`, else `default`). It keeps the
profile with all its data and starts nothing: start Docker Desktop or Homebrew Colima yourself, it prints the
command. If your shell still exports `DOCKER_HOST` for krun it tells you to unset it.
To switch to krun again:

    ~/.krun-lab/bin/krun-configure -p krun

starts the VM and makes `colima-krun` the docker context again. To delete the profile instead, see Uninstall.

Data created on krun is not in the other engine. To take it back, run both engines and copy it the other way:

    ~/.krun-lab/bin/krun-migrate --from colima-krun --to desktop --images --dry-run
    ~/.krun-lab/bin/krun-migrate --from colima-krun --to desktop --images

Volumes that Docker Desktop still has from before are skipped, so they keep their old contents. Name the ones to
replace, for example `krun-migrate --from colima-krun --to desktop --force myapp_database`. Stopped containers there keep
using the replaced volume; volumes of running ones are skipped. In ColimaUI: Settings, Updates, "Copy data to another
Docker".

## Debug shell

For containers without a shell or tools (distroless images), open a tool shell next to them:

    ~/.krun-lab/bin/krun-debug <container>           # curl, dig, tcpdump, strace, ... (nicolaka/netshoot)
    ~/.krun-lab/bin/krun-debug <container> tcpdump -i eth0 port 80

It shares the container's processes and network; the container's files are under `/proc/1/root`. Nothing is
installed into the container, and the tool container is removed on exit.

## Volumes and container files in Finder

Docker volumes (read-write) and the files of running containers (read-only) as folders on the Mac, for Finder,
PhpStorm or a shell:

    ~/.krun-lab/bin/krun-files mount      # then: open ~/.krun-lab/files/krun
    ~/.krun-lab/bin/krun-files status
    ~/.krun-lab/bin/krun-files unmount    # before you stop the VM

`~/.krun-lab/files/krun/volumes/<volume>` and `.../containers/<container>`. New volumes and started or stopped
containers show up within a second. After a VM restart or `install.sh` run `mount` again. `/proc`, `/sys` and
`/dev` of containers are hidden.

How: Samba in the VM, listening only on the VM's loopback; Lima forwards that port to 127.0.0.1 on the Mac, and
macOS mounts it like a NAS share (no root, no kernel extension). The share needs the password of the user
`krunfiles`, made at the first `mount` and kept in `~/.krun-lab/files/.krun.secret` (only readable by you).

## ColimaUI

[ColimaUI](https://github.com/vnknowledge2014/colima-ui) is a third-party desktop app for Colima. Opened from the
Dock it looks in `~/.colima` and runs the first `colima` in your PATH, so it does not see the krun profile. Quit it
and open it with:

    ~/.krun-lab/bin/krun-ui              # or: krun-ui /path/to/ColimaUI.app

It then lists only the krun profiles, and start, stop, containers, images and volumes go through the lab Colima.
ColimaUI does not remember this: every start from the Dock or Spotlight is plain again. For a launcher of its own
("ColimaUI krun" in Spotlight and Launchpad, can be kept in the Dock):

    osacompile -o ~/Applications/"ColimaUI krun.app" -e 'do shell script "$HOME/.krun-lab/bin/krun-ui"'

Known limits of ColimaUI 0.3.12: the VM detail view fails with "missing field `profile`" (it expects fields
`colima status --json` does not print), and its own autostart starts the `default` profile with plain Colima; keep
`krun-autostart` instead. The app is ad-hoc signed and not notarized.
Containers and other users on the Mac can reach the port, but not without that password. While `mount_smbfs` runs,
the password is visible in the process list of the Mac for a moment.

File owners: on the Mac every file looks as if it is yours with mode `rwx------`. In the VM, a file you create
gets the owner and group of its folder (so files in a volume of `www-data` stay `www-data`), and the folder's
permissions; files you edit keep their owner. Finder's `.DS_Store` and `._*` files are not written to volumes.
Speed: listing a 2.2 GB PHP project (320,000 files) takes 20 s the first time and 4 s after that; copying 1000
small files 6 s; large files at disk speed. Good for looking around and editing single files, not as a project
folder (keep projects in your home directory, which containers see directly).

## GUI (optional)

The profile is a plain Docker engine, so any Docker GUI that can use a custom socket or docker context works.
Docker Desktop's dashboard only shows Docker Desktop's own engine. None of the following has been tested against
this profile yet.

The socket is `~/.krun-lab/home/krun/docker.sock`; the context `colima-krun` exists only while the VM runs.

1. **PhpStorm** (nothing to install). Settings > Build, Execution, Deployment > Docker > `+`, choose
   **TCP socket** and enter as Engine API URL `unix:///Users/<you>/.krun-lab/home/krun/docker.sock` (full path,
   `~` does not work). Keep the default path mapping `/Users` -> `/Users`. The Services tool window then shows
   containers, images, volumes and networks, with logs and a terminal into running containers. Do not use
   "Docker for Mac": that is Docker Desktop.
2. **Podman Desktop** 1.30 or newer (app, Apache 2.0, free). It lists every docker context whose engine answers
   as its own connection, so `colima-krun` shows up by itself while the VM runs; no Podman is needed for that.
   Install it with `brew install --cask podman-desktop`. Skip the Podman setup at first start, and do not set up its Docker
   compatibility (`/var/run/docker.sock`, needs admin). Its Settings > Docker Compatibility page switches your
   global docker context: leave it alone. It asks every engine for a ping every 5 s.

VS Code's Container Tools extension follows the current docker context; to pin this profile, set
`"containers.environment": {"DOCKER_CONTEXT": "colima-krun"}`. Portainer CE (web UI, zlib licence) runs as a
container on the profile and keeps running, using memory and CPU in the VM, until you remove it:

    docker --context colima-krun run -d --name portainer --restart=always -p 127.0.0.1:9443:9443 \
      -v /var/run/docker.sock:/var/run/docker.sock -v portainer_data:/data portainer/portainer-ce:lts

Rancher Desktop and OrbStack bring their own VM and engine and cannot show this one; OrbStack also needs a paid
licence for business use.

## VPN

The profile's network runs in user space, so containers reach the network through the Mac's own sockets and
follow its VPN routes. The part that can break is name resolution of internal hosts (split DNS). Check it with the VPN
up and a host name only your VPN resolves:

    ~/.krun-lab/bin/krun-netcheck <internal host>[:port]

Mac, VM and container should show the same addresses.

## Uninstall

    ~/.krun-lab/uninstall.sh --profile krun

This deletes the profile's VM with all its containers, images and volumes, and its docker context. `~/.krun-lab`
is removed when no other profile is left in it. Before it asks, it lists the volumes, containers and images that will be
gone; `--dry-run` only lists them. To keep data, copy it back first, see Going back. Add `--yes` to skip the question.

With the last profile, everything the setup installed goes: `~/.krun-lab` with its downloads, the LaunchAgent, the docker
context, and the Homebrew packages that `krun-docker-tools --fix` or ColimaUI installed, with their entries in
`~/.docker/config.json`. Packages you had before are not touched. `--keep-tools` keeps the packages, for example when you
use docker with another engine.

What stays on purpose: ColimaUI itself (move it to the Trash, or `brew uninstall --cask --zap packlama`), Ollama and
its models, and `~/.docker` with your registry logins.

## Troubleshooting

- `install.sh` stops at a failed check: the message names it. Run `install.sh` again after fixing the cause.
- Logs: `~/.krun-lab/provision.log` (guest setup), `~/.krun-lab/home/_lima/colima-krun/ha.stderr.log` (Lima),
  `.../krunkit.log` (krunkit and libkrun). The check `krunkit loads the lab libkrun` of `install.sh` shows which
  libkrun the VM runs.
- `failed to check krunkit version: signal: killed` when the VM starts: a signed library was overwritten in place.
  Run `install.sh` again; it always writes new files.
- `poll_us` is not 50 or the notify agent does not connect after `apt upgrade` in the VM: a new kernel came in and
  the module could not be built for it. The share still works with the stock module, but file metadata access is
  then about twice as slow as with Docker Desktop (ten times slower than with the module), and host edits can take
  up to 1 s to show. Run `install.sh` again, which boots the tested kernel again.
- Host edits take long to show in a container: open a shell in the VM with `~/.krun-lab/bin/krun-colima ssh -p krun`
  and check `systemctl status krun-notify-agent` and `cat /sys/module/virtiofs/parameters/poll_us`.

## Known limits

- The guest module comes compiled for one kernel (7.0.0-56-generic, pinned through GRUB), so nothing is built at install
  time. Only when Ubuntu no longer offers this kernel, the installer takes the current 7.0 one and builds the module in
  the VM with DKMS. If that fails, the stock module is used (works, slower than Docker Desktop).
- File watchers inside containers (inotify: webpack, vite, chokidar, nodemon, `fs.watch`) see changes made on the
  Mac within about 20 ms, but only as complete as macOS reports them: a rename on the Mac arrives as delete and
  create (no move pair), several changes to a file within 20 ms arrive as one, and when macOS drops events (a burst
  of many thousand changes, e.g. a large `git checkout`) the caches are dropped but no events are raised, so a
  watcher misses those changes until the next one. If a watcher must never miss a change, let it poll
  (`CHOKIDAR_USEPOLLING=1`, webpack `watchOptions.poll`).
- Your home directory, `/tmp`, `/var/folders` and APFS volumes on the internal disk (made with Disk Utility) are shared
  with the VM. Binding any other path (`/opt/...`) does not fail: the container gets an empty directory created in the VM.
- `install.sh` finds the volumes in `/Volumes`. After creating one, run it again, or add the volume to `mounts` in
  `~/.krun-lab/home/krun/colima.yaml` (always, if you have changed that list) and restart the VM. A volume that is not
  mounted when the VM starts, such as a locked encrypted one, is left out until the next start. Names with spaces do
  not work.
- Removable disks are not supported yet: a disk could not be ejected after a container has read from it, and after
  swapping disks files of the wrong one could be read or written. Do not unmount a shared volume while the VM runs.
- A crash of macOS or a power cut can damage the VM's disk with all volumes and images, see "When the Mac crashes".
- Deleted data in volumes and images gives disk space back to macOS only after `fstrim` in the VM, which
  runs daily (`~/.krun-lab/bin/krun-colima ssh -p krun -- sudo fstrim -av` does it at once).
- Kernel and module are not updated automatically; nothing in the VM installs upgrades by itself.
- `apparmor=0`: Docker runs containers without AppArmor confinement in this VM (as Docker Desktop does).
- Only Apple Silicon is tested.
- A file request served on a vCPU blocks that vCPU for the host call; a very slow file system below a shared
  directory (network share) can stall the guest for that time.

## What is patched

| Component | Change | Notes |
| --- | --- | --- |
| libkrun (`lab/round42`, on upstream `stable-1.19.x` of 2026-12-18) | fewer FUSE round trips, cache and timeout knobs, multiqueue virtio-fs, host file change notifications and inotify events, GETATTR through open files, cheaper setattr/xattr/unlink, serving requests on the vCPU thread, freed guest memory goes back to macOS in 16 KiB pieces (`KRUN_BALLOON_REPLACE`), virtio-blk polls its queue for 50 µs before it sleeps (`KRUN_BLK_POLL_US`), sequential small writes read their host pages ahead so they do not wait for a synchronous read (`KRUN_BLK_WRITE_RA_KB`), a flush of the guest no longer waits for the disk image, which is synced in the background (`KRUN_BLK_LAZY_SYNC_MS`), network receive no longer stalls under load (backport of upstream 8e560f62; before, docker commands hung until the VM restarted), upstream virtio-fs fixes: appends land at the host's end of file even when the Mac writes to the same file, read-only opens of a file share one host descriptor, POSIX ACL xattrs are refused, directory listings stay cached after a reader that stopped early, symlink targets are cached in the guest | `lab-notes.md`: FUSE round trips, Round 3, Round 6, Round 8 "Changes", Round 9 "Design", Round 11, Round 12, Round 16 "Block flush", Round 17, Round 26, Round 27, Round 28, Round 29, Round 42 |
| krunkit wrapper (`libexec/krunkit`) | lab libkrun settings, virtio-net offloading (`offloading=true`), a lock on each disk image: a second krunkit on the same disk exits with 75 after 10 s instead of corrupting it | Round 14b, Round 16 |
| guest module `virtiofs-poll` | polls for replies instead of waiting for an interrupt (`poll_us=50`), `/dev/virtiofs-notify` for host notifications, inotify events for host changes | Round 3 "Guest polling", Round 6 "Guest module through DKMS", Round 11 |
| guest module `krun_idle` | vCPUs stay awake for 50 µs while the disk is busy (`poll_us`), because waking one takes longer than a small write | Round 42 |
| guest `krun-notify-agent` | forwards host notifications from vsock port 1030 into the virtiofs mount | Round 3 "Host change notifications" |
| Lima (`lab/round38`, on upstream of 2026-12-30) | cidata after the additional disks for krunkit, `/run/host-services` created before SSH is ready (no "degraded" starts), DHCP lease checked at once instead of after a 500 ms tick, guest agent no longer blocks the guest's poweroff (no SIGKILL after 30 s on `colima stop`), the krunkit driver server runs in its own process group (a Ctrl-C or SIGTERM to the shell that started Colima no longer kills it and breaks the next stop), no "Failed to unlock disk" warning when a stopped profile is deleted, `limactl usernet` exits once its PID file is gone or taken over (no leftover network process and ssh mux after krunkit or the host agent is killed), the first `colima stop` after a Mac reboot also stops the krunkit driver server | Round 5 "degraded start", Round 15, Round 16, Round 20b |
| Colima (`lab/round15`) | virtiofs mounts for krunkit VMs, data disk mount check fix, containerd/docker restarted only when their config changed, data disk created as raw image (no qemu-img needed) | Round 15 |
| guest setup (`provision.sh`) | Samba for `krun-files`, free memory reported to libkrun in 16 KiB pieces, page cache trimmed after about 3 idle minutes (`krun-mem-trim.timer`), cloud-image 6.x kernel removed, journal capped at 200 MB, daily `fstrim`, apt cache cleaned; containerd/docker not started at boot (Colima starts them), no IPv6 link-local wait on eth0 | Round 12, Round 15 |
| guest kernel command line | `apparmor=0`, `swiotlb=2048` (4 instead of 64 MiB for a DMA bounce buffer the VM does not use) | Round 7 "Kernel command line", Round 28 |

Exact branches and commits: `MANIFEST`.

## What is pinned

Built into the bundle from pinned commits: libkrun, krunkit (1.3.2), Colima, Lima, the guest module and the guest
agent; a `brew upgrade` does not change them. The VM's Ubuntu image is the one the pinned Colima names, checked by
SHA-512. Docker Engine, containerd, Buildx and Compose in the VM have the versions in `guest/docker-packages`; `install.sh`
installs them from Docker's repository and leaves newer ones alone. `krun-colima update -p krun` gets the newest Engine at once. The guest kernel is pinned by version and GRUB (if that version
disappears from Ubuntu's archive, the installer falls back to the current 7.0 HWE kernel). The guest has no
unattended upgrades: the package is not installed and `APT::Periodic` is unset, so apt's daily timers do nothing.
Not pinned: the docker CLI on the Mac (any recent version works, it talks to the engine through the API), the
Ubuntu packages installed once at install time (the kernel, samba) and macOS itself.

## Licences

Our own part (scripts, documentation, measurements) is under the Apache License 2.0. The bundle contains programs under
their own licences: libkrun, krunkit and Lima (Apache-2.0), Colima (MIT), the EDK2
firmware (BSD-2-Clause-Patent) and the guest modules (GPL-2.0, shipped with their sources in `guest/virtiofs-poll` and `guest/krun-idle`). Their texts,
with those of all libraries compiled in, are in `~/.krun-lab/licenses`.
