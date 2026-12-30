package main

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func TestArguments(t *testing.T) {
	args := []string{"--root", "/run/x", "--log-format", "json", "--systemd-cgroup", "exec", "--process", "/tmp/p", "--pid-file=/b/1.pid", "id"}
	if got := command(args); got != "exec" {
		t.Errorf("command: %q", got)
	}
	if got := flag(args, "--process", "-p"); got != "/tmp/p" {
		t.Errorf("process: %q", got)
	}
	if got := flag(args, "--pid-file"); got != "/b/1.pid" {
		t.Errorf("pid file: %q", got)
	}
}

func TestOwnValueStays(t *testing.T) {
	p := object{"env": []any{"PATH=/bin", "SSH_AUTH_SOCK=/own"}}
	if addEnv(p) || len(p["env"].([]any)) != 2 {
		t.Errorf("changed: %v", p)
	}
	p = object{}
	if !addEnv(p) || !reflect.DeepEqual(p["env"], []any{env}) {
		t.Errorf("not added: %v", p)
	}
}

func TestExecFollowsTheContainer(t *testing.T) {
	dir := t.TempDir()
	config, process := filepath.Join(dir, "config.json"), filepath.Join(dir, "process")
	for _, c := range []struct{ config, want string }{
		{`{"mounts":[]}`, `{"env":["A=1"],"rlimit":18446744073709551615}`},
		{`{"mounts":[{"destination":"` + sock + `"}]}`, `{"env":["A=1","` + env + `"],"rlimit":18446744073709551615}`},
	} {
		os.WriteFile(config, []byte(c.config), 0o600)
		os.WriteFile(process, []byte(`{"env":["A=1"],"rlimit":18446744073709551615}`), 0o600)
		exec(process, filepath.Join(dir, "1.pid"))
		if got, _ := os.ReadFile(process); string(got) != c.want {
			t.Errorf("%s: got %s", c.config, got)
		}
	}
}

func TestKnownHostsAreReadableForAll(t *testing.T) {
	dir := t.TempDir()
	src, dst := filepath.Join(dir, "src"), filepath.Join(dir, "dst")
	if copyKnownHosts(src, dst) == nil {
		t.Error("no error without a source")
	}
	os.WriteFile(src, []byte("host key"), 0o600)
	if err := copyKnownHosts(src, dst); err != nil {
		t.Fatal(err)
	}
	info, _ := os.Stat(dst)
	if data, _ := os.ReadFile(dst); string(data) != "host key" || info.Mode() != 0o644 {
		t.Errorf("%q %v", data, info.Mode())
	}
}
