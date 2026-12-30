// krun-runc gives every container the SSH agent of the Mac. krun-ssh-agent links it as runc before the real one in the
// PATH of Docker, which runs it for each container and each docker exec.
package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"syscall"
)

const (
	real       = "/usr/bin/runc"
	hostDir    = "/run/host-services"
	sock       = hostDir + "/ssh-auth.sock"
	env        = "SSH_AUTH_SOCK=" + sock
	knownHosts = "/usr/local/lib/krun-lab/ssh_known_hosts"
	knownDst   = "/etc/ssh/ssh_known_hosts"
)

type object = map[string]any

func main() {
	args := os.Args[1:]
	// Whatever goes wrong here, the container starts as it would without this program.
	func() {
		defer func() { _ = recover() }()
		switch command(args) {
		case "create", "run":
			create(flag(args, "--bundle", "-b"))
		case "exec":
			exec(flag(args, "--process", "-p"), flag(args, "--pid-file"))
		}
	}()
	err := syscall.Exec(real, append([]string{"runc"}, args...), os.Environ())
	os.Stderr.WriteString("krun-runc: " + err.Error() + "\n")
	os.Exit(127)
}

func command(args []string) string {
	for i := 0; i < len(args); i++ {
		switch a := args[i]; {
		case a == "--root" || a == "--log" || a == "--log-format" || a == "--rootless" || a == "--criu":
			i++
		case !strings.HasPrefix(a, "-"):
			return a
		}
	}
	return ""
}

func flag(args []string, names ...string) string {
	for i, a := range args {
		for _, n := range names {
			if a == n && i+1 < len(args) {
				return args[i+1]
			}
			if v, ok := strings.CutPrefix(a, n+"="); ok {
				return v
			}
		}
	}
	return ""
}

func create(bundle string) {
	// Builds have their own opt-in: RUN --mount=type=ssh.
	if bundle == "" || strings.Contains(bundle, "/buildkit/") {
		return
	}
	if _, err := os.Stat(sock); err != nil {
		return
	}
	file := filepath.Join(bundle, "config.json")
	spec := read(file)
	process, _ := spec["process"].(object)
	mounts, _ := spec["mounts"].([]any)
	if process == nil || mounted(mounts, hostDir) || !addEnv(process) {
		return
	}
	if !mounted(mounts, sock) {
		target, err := filepath.EvalSymlinks(sock)
		if err != nil {
			return
		}
		mounts = append(mounts, bind(target, sock, "rw"))
	}
	root, _ := spec["root"].(object)
	path, _ := root["path"].(string)
	if !filepath.IsAbs(path) {
		path = filepath.Join(bundle, path)
	}
	// An empty file is what our own mount leaves behind in a container that is started again.
	info, err := os.Lstat(filepath.Join(path, knownDst))
	if (os.IsNotExist(err) || err == nil && info.Mode().IsRegular() && info.Size() == 0) && !mounted(mounts, knownDst) && !mounted(mounts, "/etc/ssh") {
		if _, err := os.Stat(knownHosts); err == nil {
			mounts = append(mounts, bind(knownHosts, knownDst, "ro"))
		}
	}
	spec["mounts"] = mounts
	write(file, spec)
}

// Docker builds the environment of `docker exec` from the container's own settings, which know nothing of ours.
func exec(file, pidFile string) {
	if file == "" || pidFile == "" {
		return
	}
	mounts, _ := read(filepath.Join(filepath.Dir(pidFile), "config.json"))["mounts"].([]any)
	if !mounted(mounts, sock) {
		return
	}
	if process := read(file); addEnv(process) {
		write(file, process)
	}
}

func addEnv(process object) bool {
	list, _ := process["env"].([]any)
	for _, e := range list {
		if s, _ := e.(string); strings.HasPrefix(s, "SSH_AUTH_SOCK=") {
			return false
		}
	}
	process["env"] = append(list, env)
	return true
}

func mounted(mounts []any, dst string) bool {
	for _, m := range mounts {
		if o, _ := m.(object); o != nil && o["destination"] == dst {
			return true
		}
	}
	return false
}

func bind(src, dst, mode string) object {
	return object{"type": "bind", "source": src, "destination": dst, "options": []any{"bind", mode, "rprivate"}}
}

func read(file string) object {
	data, err := os.ReadFile(file)
	if err != nil {
		panic(err)
	}
	d := json.NewDecoder(bytes.NewReader(data))
	d.UseNumber()
	var o object
	if err := d.Decode(&o); err != nil {
		panic(err)
	}
	return o
}

func write(file string, o object) {
	info, err := os.Stat(file)
	if err != nil {
		panic(err)
	}
	data, err := json.Marshal(o)
	if err != nil {
		panic(err)
	}
	tmp := file + ".krun"
	if err := os.WriteFile(tmp, data, info.Mode()); err != nil {
		panic(err)
	}
	if err := os.Rename(tmp, file); err != nil {
		panic(err)
	}
}
