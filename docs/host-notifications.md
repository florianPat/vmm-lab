# Host change notifications for libkrun virtio-fs

Goal: the guest caches attributes and directory entries for a long time (60 s or more), and still
sees changes made on the Mac at once. Today we run attr 1 s / entry 60 s. The short attr timeout
costs one GETATTR per file and second of use. The long entry timeout needed the ESTALE fix
(`fix/macos-virtiofs-estale-1.19`), and it still hides host-created files behind cached negative
lookups until the timeout runs out.

Status: prototype A is built (libkrun `feat/macos-virtiofs-host-notify-1.19` and its fix branches, guest
module `guest/virtiofs-poll`, agent `guest/notify-agent`); see the round 3 to 11 sections of the README.

## What we would gain

| Measurement | krun attr 1 s | krun attr 60 s | Docker VMM | Source |
| --- | --- | --- | --- | --- |
| `find` over 215k files, warm | 12.0 s | 4.4 s | 5.5 s | `results/`, bench-fs |
| `stat` 30k | 1.05 s | 1.07 s | 0.93 s | bench-fs |
| `find` cold | 13.4 s | 12.9 s | 5.0 s | not helped by caching |

With notifications, attr 60 s becomes safe, so warm `find`/`grep` should land near 4.4 s,
**below Docker VMM**. Cold numbers do not change.

The bigger effect for the PHP dev loop is not in our warm-loop numbers. Symfony dev does about 7,800
`stat` calls per request. Our benchmarks fire requests back to back, mostly inside the 1 s window.
A developer saves a file and reloads after a few seconds, by which time every attribute has
expired, so each request pays about 7,800 GETATTR round trips. With notifications only the changed
files are revalidated.

Before building anything, measure that ceiling:
1. `lando-bench.sh` with `KRUN_FS_ATTR_TIMEOUT_MS=60000`.
2. A new "warm after 3 s pause" API/FE case, with attr at 1 s and at 60 s.

This is unsafe for real work, but fine for measuring.

## State of the art

### Linux guest: no host-to-guest channel

- Linux master (checked 2026-12-13) has no notification queue. `include/uapi/linux/virtio_fs.h`
  defines only `tag` and `num_request_queues`, with no feature bits. `fs/fuse/virtio_fs.c` sets up
  `hiprio` plus the request queues only.
  https://github.com/torvalds/linux/blob/master/fs/fuse/virtio_fs.c
- FUSE itself has the messages: `FUSE_NOTIFY_INVAL_INODE` (2), `FUSE_NOTIFY_INVAL_ENTRY` (3),
  `FUSE_NOTIFY_DELETE` (6). Since protocol 7.44 / Linux 6.16 there is also `FUSE_NOTIFY_INC_EPOCH`,
  which invalidates every dentry at once; it would make a good overflow fallback. Over virtio-fs
  none of them can be delivered.
  https://github.com/torvalds/linux/blob/master/include/uapi/linux/fuse.h
- History of the missing piece:
  - Spec proposal "virtio-fs: add notification queue" (Stefan Hajnoczi). It adds
    `VIRTIO_FS_F_NOTIFICATION` (bit 0), a notification queue at index 1 and a `notify_buf_size`
    config field. v1 was 2019-11, v2 2021-05.
    https://lore.kernel.org/all/20191122144824.483847-1-stefanha@redhat.com/T/ ,
    https://lore.kernel.org/all/20210517124829.GA546943@horse.lan/T/
  - Kernel "virtiofs: Add a virtqueue for notifications" (Vivek Goyal), RFC 2019 and reposts in
    2021. Its use case was blocking POSIX locks, not cache invalidation.
    https://lkml.iu.edu/hypermail/linux/kernel/1911.1/09742.html ,
    https://lore.kernel.org/20210930143850.1188628-6-vgoyal@redhat.com/
  - QEMU virtiofsd side, "virtiofsd: Create a notification queue" (2019–2021).
    https://listman.redhat.com/archives/virtio-fs/2021-September/004097.html
  - None of it was merged. A related "Inotify support in FUSE and virtiofs" RFC (2021) stalled too.
    https://lkml.iu.edu/hypermail/linux/kernel/2110.3/03882.html
- Rust virtiofsd (gitlab.com/virtio-fs/virtiofsd, HEAD 0a5ae58, 2026-12-11) says it directly:
  "Since VIRTIO_FS_F_NOTIFICATION is not advertised we do not have a notification queue"
  (`src/vhost_user.rs:45`).
- Another macOS VMM (crate `supermachine`) built the host side, then found that the guest driver
  posts no notification buffers. It falls back to a 1 s `attr_valid`.
  https://docs.rs/crate/supermachine/0.5.5/source/src/fuse/notify.rs

### Other products

- **Docker:** the gRPC-FUSE file sharing blog post says Docker watches host file events, injects
  inotify events and uses the same events to invalidate its caches.
  https://www.docker.com/blog/deep-dive-into-new-docker-desktop-filesharing-implementation/
  Docker Desktop ships its own LinuxKit kernel, so it can patch the guest. That Docker VMM works the
  same way is a guess; it is not documented.
- **OrbStack:** closed source, ships its own kernel, nothing documented on invalidation.
  https://orbstack.dev/blog/fast-filesystem
- **Apple VZ:** a developer forum thread lists host in-place edits as not reliably seen by the
  guest. https://developer.apple.com/forums/thread/828366

### libkrun

- libkrun 1.19.x and main (a6f41486, 2026-12-11) have the notify structs in `fuse.rs`
  (`NotifyInvalInodeOut`, `NotifyInvalEntryOut`, `NotifyDeleteOut`). They have no code that sends
  them, and only 2 queues (`NUM_QUEUES = 2`: hiprio + 1 request queue). No notification virtqueue.
- Inodes are keyed by `InodeAltKey { ino, dev }`. Host paths are opened as `/.vol/<dev>/<ino>`.
  No parent/name is stored per inode.
- There are no CoreFoundation or FSEvents crates in `Cargo.lock`. A watcher needs a small FFI to
  CoreServices.

## Guest side in Colima

- Colima 0.10.x images come from `abiosoft/colima-core` v0.10.4:
  `ubuntu-24.04-minimal-cloudimg-arm64-docker.raw.gz`. They are built from the Ubuntu cloud image
  by `scripts/*.sh`.
- In the cached image of our `krun` profile:
  - the kernel is `6.8.0-117-generic`;
  - `CONFIG_FUSE_FS=y` (built in), `CONFIG_VIRTIO_FS=m` (module), `CONFIG_FUSE_DAX=y`;
  - `CONFIG_LOCK_DOWN_KERNEL_FORCE_NONE=y` and no forced module signing, so unsigned out-of-tree
    modules load (they taint the kernel);
  - checked by grepping the decompressed image, without booting it.
- Consequence:
  - **Not possible without a new kernel:** a notification virtqueue. The code that applies a
    notify message (`fuse_notify()`, `fuse_reverse_inval_inode/entry()`) sits in the built-in FUSE
    core and is not exported in 6.8, so a replaced `virtiofs.ko` cannot call it.
  - **Possible with a small module:** the FUSE core does export `fuse_dev_operations`, the
    `/dev/fuse` file operations. Its `write_iter` takes a raw FUSE notify message and applies it.
    It only accepts a user-backed iterator, so the call has to come from a `write()` by a guest
    process.

## Options

| # | Approach | Guest change | Host change | Upstream path | Effort (prototype) |
| --- | --- | --- | --- | --- | --- |
| A | **vsock + guest agent + tiny module** | out-of-tree module (~150 lines C) + agent (~40 lines) | FSEvents watcher + unix socket in libkrun; one extra krunkit `virtio-vsock` device | libkrun watcher could go upstream; the module hack would not | **~1.5–2 weeks** |
| B | Notification virtqueue (2021 spec proposal) | patched FUSE core + virtiofs, i.e. **own kernel** in a forked colima-core image | watcher + notification queue in libkrun | needs the spec, kernel and libkrun maintainers; revives 2021 work | 4–6 weeks plus upstream time |
| C | Guest agent runs `drop_caches=2` on events | none | watcher + vsock | none | 3 days, but drops every dentry on each save, which works against the gain. Not recommended. |

**Recommendation:** build A as a lab prototype to prove the numbers. If the gain is real, take the
libkrun watcher upstream with transport B, together with Red Hat (Stefan Hajnoczi / German
Maggione for virtio-fs, Sergio López for libkrun). A then stays only as our bridge.

## Prototype A in detail

```
macOS: FSEvents (file events, IgnoreSelf)
  -> libkrun watcher thread: path -> lstat -> (dev, ino) -> nodeid, build FUSE notify bytes
  -> unix socket <inst>/fs-notify.sock
  -> krunkit virtio-vsock (listen mode, port 1030)
guest: krun-notify agent (AF_VSOCK connect to port 1030)
  -> one write() per message into /dev/virtiofs-notify (module)
  -> module: fuse_dev_operations.write_iter on that mount's fuse_dev
  -> fuse_notify(): INVAL_INODE / INVAL_ENTRY / DELETE
  -> code 1000 (round 11): fsnotify() on the parent directory and the child, so inotify watchers see it
```

### libkrun (host)

- A watcher thread per virtio-fs device, started when `KRUN_FS_NOTIFY_SOCKET=<path>` is set (lab
  knob, like `KRUN_FS_*`). It uses an FSEvents stream on `cfg.root_dir` with
  `kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagIgnoreSelf |
  kFSEventStreamCreateFlagNoDefer` and about 20 ms latency.
  - `IgnoreSelf` drops the changes the guest makes through libkrun itself. Those are already
    coherent in the guest, and echoing them would undo its caching (for example
    `composer dump-autoload`).
  - Measured in round 8 (lab profile build, round 7 write benchmarks on the bind mount): a tar
    extract of 48.8k files, an npm-like extract of 33k files and an `rm -rf` of everything gave 163,
    16 and 2 FSEvents callbacks with 228, 104 and 8 events, which turned into 6, 0 and 0 messages
    (the stray events come from other host processes, e.g. Spotlight, touching the new files). So
    `IgnoreSelf` already suppresses the echo; a suppression keyed on (inode, mtime, size) inside
    libkrun would have nothing to remove and was not built.
- For each event path:
  - **Changed file or directory** (`ItemModified`, `ItemInodeMetaMod`, `ItemXattrMod`, `ItemChangeOwner`):
    1. `lstat(path)` gives `(dev, ino)`.
    2. Look up the `InodeAltKey` in the inode map. If the guest does not know the inode, send
       nothing.
    3. Otherwise send `INVAL_INODE(nodeid, off=0, len=0)`. For a directory this also drops its
       readdir cache.
  - **Created, removed or renamed name** (`ItemCreated`, `ItemRemoved`, `ItemRenamed`; renames
    report both paths):
    1. `lstat(dirname)` gives the parent's `(dev, ino)`.
    2. If the guest knows the parent: send `INVAL_ENTRY(parent, basename)`, which also clears
       cached negative lookups, and send `INVAL_INODE` on the parent for its listing and mtime.
    3. If the renamed inode itself is known, also send `INVAL_INODE` on it.
  - `NOTIFY_DELETE` is not needed: `INVAL_ENTRY` plus the ESTALE fix cover deleted inodes.
- **Overflow** (`MustScanSubDirs`, `UserDropped`, `KernelDropped`):
  - send one `NOTIFY_INC_EPOCH` (Linux 6.16+), which makes the guest look up every cached name,
    negative ones included, and so refreshes attributes too. Round 6 replaced the first prototype's
    `INVAL_INODE` per known inode: after a large tree walk that is a few hundred thousand messages, and a
    busy host made fseventsd drop events every two seconds, flooding the guest.
  - The same message goes out whenever an agent (re)connects.
  - INC_EPOCH only drops names. A process that holds a file open never looks its name up again, so
    its attributes and page cache stayed until the attribute timeout (up to 60 s, against 5 s with
    stock libkrun). Since round 8 (`fix/macos-virtiofs-notify-open-files-1.19`) the INC_EPOCH is
    followed by one `INVAL_INODE(off=0, len=0)` per inode with an open handle, both after dropped
    events and on connect. Open handles are a small set (the guest's open files on the share), unlike
    the known inodes; a holder now sees the change at once (results/round8/hold).
- **Files the host replaces while the guest holds them open:** the passthrough answers GETATTR
  through the inode's volfs path, which stops resolving once the host renames another file over it,
  so a holder got ESTALE from `fstat`/`read` after its attribute timeout. Since round 8
  (`fix/macos-virtiofs-getattr-fh-1.19`) a GETATTR carrying `FUSE_GETATTR_FH` (sent by `read` through
  `AUTO_INVAL_DATA`) is answered with `fstat` on that handle's fd, and a GETATTR without a handle
  (`fstat`) whose path fails with ENOENT falls back to any open handle of the inode. The holder keeps
  the old content, as on Docker VMM and on a local file system.
- **No agent connected:** libkrun caps attr/entry timeouts at 1 s until one connects (round 6).
- **Coalescing:** one message per `(nodeid)` / `(parent, name)` per batch.
  - A `git checkout` of 5k files gives at most about 10k small messages. Each is about 40 bytes,
    so the transport is cheap.
  - The cost is in the guest's invalidation work, which is bounded by what the guest has cached.
- **Attribute timeouts:** they stay configurable. With the watcher on, the lab runs attr/entry at
  60 s. Without it, it falls back to today's 1 s / 60 s plus ESTALE.
- **Size:** about 400–600 lines with tests.
  - The message builders are unit-testable. The `fuse.rs` structs already exist.
  - Path mapping can be tested against a temp dir, like the existing `always_cached_share` tests.

### Guest

- Module `virtiofs_notify.ko`, character device `/dev/virtiofs-notify`, mode 0600:
  1. `ioctl(ATTACH, fd)`: the agent passes an fd of the mount root. The module checks that
     `sb->s_type` is `virtiofs`, keeps the `struct file` (this pins the superblock, so the fuse
     connection and its `fuse_dev` stay alive), and finds the first `fuse_dev` in `fc->devices`.
  2. `write()`: the module checks the `fuse_out_header`:
     - `unique == 0`;
     - `error` is one of `-INVAL_INODE`, `-INVAL_ENTRY` or `-DELETE`;
     - `len` equals the count of the write.
  3. It then calls `fuse_dev_operations.write_iter()` with a kiocb whose file has
     `private_data = fud`. It passes the caller's user-backed iterator straight through.
  - It needs `fs/fuse/fuse_i.h` from exactly the running kernel version (`linux-source-6.8.0`),
    because it reads `fuse_mount`, `fuse_conn` and `fuse_dev`. It must refuse to build against any
    other version.
- Agent: about 40 lines of Python. The minimal cloud image ships `python3` for cloud-init. It
  connects `AF_VSOCK` to CID 2 on port 1030, reads the 16-byte header, then the body, then does one
  `write()`. It reconnects on errors.
- Installation for the lab: Colima `provision:` scripts in `colima.yaml` (mode `system`) copy a
  prebuilt `.ko` and the agent plus a systemd unit. No image rebuild is needed.

### Lima / Colima / krunkit plumbing

- **Lab:** a `bin/krunkit` wrapper in front of Homebrew krunkit that appends
  `--device virtio-vsock,port=1030,socketURL=<inst>/fs-notify.sock` and exports
  `KRUN_FS_NOTIFY_SOCKET` with the same path. No Lima change.
- **Later:**
  - Lima: a krunkit driver option for the extra vsock device.
  - krunkit: a `virtio-fs,...,notify=on` argument instead of the environment variable.
  - libkrun: an API call such as `krun_fs_set_notify_socket()` (2.0 API).

## Risks

- **Kernel-internal layout:** the module reads FUSE structs. A guest kernel upgrade with a stale
  header can crash the guest. Mitigations: pin the kernel (`apt-mark hold`), and check the build
  against `uname -r` and the header source.
- **Not upstreamable:** the module calls `/dev/fuse` file operations on a virtio-fs connection.
  Fine for the lab, never for a product. That is why the long-term path is B.
- **FSEvents semantics:**
  - Events can come late (tens of ms) or be dropped; the fallback above handles drops.
  - Atomic-save editors (PhpStorm "safe write", vim) produce rename pairs. Both names must be
    invalidated.
  - Hard links: one inode can have several names, but we only invalidate the name in the event.
    The others recover through ESTALE or the entry timeout.
- **Event storms:** `git checkout`, `composer install` or `npm install` on the host send thousands
  of invalidations. The cost is bounded by what the guest caches, but it should be measured.
- **Correctness:**
  - Writes from the guest are excluded by `IgnoreSelf`. That relies on libkrun running in the
    krunkit process, which is true; round 8 measured it (see the watcher section above).
  - Data already cached under `KEEP_CACHE` is now dropped by `INVAL_INODE` (`off=0`). Today it is
    only dropped through `AUTO_INVAL_DATA` on mtime change.
- **inotify inside the guest for host edits** (webpack/vite watch in containers): invalidation does
  not create events. Since round 11 libkrun sends, after the invalidations of a change in a directory
  the guest knows, a private message (code 1000: parent and child node id, inotify mask, name) that the
  agent passes through and the module raises with `fsnotify()`, on the parent with the name and, for
  MODIFY/ATTRIB, on the child. The mask follows what is at the path now, since FSEvents flags
  accumulate: gone is DELETE; a renamed name that is there, or a new name whose inode the guest does
  not know, is CREATE (plus MODIFY for a file that was written or renamed over a name); otherwise
  MODIFY or ATTRIB. Limits: no MOVED_FROM/MOVED_TO pairs (a host rename is DELETE + CREATE), changes
  within one 20 ms latency window merge, and dropped FSEvents invalidate caches but raise no events,
  so watchers miss those changes until the next event (no storm). Guest writes raise their events
  locally only (`IgnoreSelf`); results/round11/guest-dupes.txt.

## Open questions

1. Is the gain as big as the attr 60 s ceiling suggests for the app workload with think time?
   Measure before building.
2. Does `fuse_dev_do_write()` in 6.8 take any path for `unique == 0` that touches state virtio-fs
   does not set up, such as `fc->devices` or processing queues? A read of `fs/fuse/dev.c` v6.8
   suggests not; the prototype must show it.
3. Do the Red Hat virtio-fs maintainers want to revive the notification queue (spec + kernel) for
   cache invalidation, now that libkrun and macOS hosts need it? Ask before investing in B.
4. Is a guest kernel of 6.16 or newer realistic for Colima (24.04 HWE)? It would bring
   `NOTIFY_INC_EPOCH` and virtio-fs multiqueue (item 4 of the brainstorm).
