# full.sh <fast>: full volume, then eject; the volume is a disk image inside a shared directory
R=$HOME/projects/vmm-lab/results/r33; M=$R/full; D="docker --context colima-ktest"
rm -f /tmp/full.dmg; mkdir -p $M; hdiutil create -size 40m -fs APFS -volname r33full /tmp/full.dmg -quiet; hdiutil attach /tmp/full.dmg -mountpoint $M -nobrowse -quiet
$D rm -f full >/dev/null 2>&1; $D run -d --name full --privileged -v $M:/w -v /sys/module/virtiofs/parameters:/par alpine:3 sleep 999 >/dev/null; $D exec full sh -c "echo $1 > /par/fast"
$D exec full sh -c 'mkdir /w/d; i=0; while dd if=/dev/zero of=/w/d/f$i bs=64k count=16 2>/tmp/e; do i=$((i+1)); [ $i -gt 99 ] && break; done; echo "files ok $i:" $(tail -1 /tmp/e | cut -c1-90); grep -i "no space" /tmp/e; echo x > /w/d/small && echo "small ok" ; mkdir /w/d/sub && echo "mkdir ok"; ls /w/d | wc -l; rm /w/d/f0 /w/d/f1; echo hello > /w/d/after; cat /w/d/after; rm -r /w/d; ls /w; mkdir /w/e; echo 1 > /w/e/1'
$D exec full sh -c 'echo 0 > /par/fast'; $D rm -f full >/dev/null
hdiutil detach $M -quiet && echo "eject ok" || { echo "EJECT FAILED"; lsof +D $M 2>/dev/null | head -5; hdiutil detach $M -force -quiet; }
rmdir $M; rm -f /tmp/full.dmg
