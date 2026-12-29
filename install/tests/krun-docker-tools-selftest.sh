#!/bin/bash
# Self-test of krun-docker-tools with a fake Docker Desktop and a fake Homebrew in a temporary directory.
set -uo pipefail
source=$(cd "$(dirname "$0")/.." && pwd)/files/krun-docker-tools
t=$(mktemp -d) && trap 'rm -rf "$t"' EXIT
mkdir -p "$t/prefix/bin" && cp "$source" "$t/prefix/bin/"
tool=$t/prefix/bin/krun-docker-tools
export HOME=$t/home HOMEBREW_PREFIX=$t/brew DOCKER_CONFIG=$t/config
PATH=$t/brew/bin:$t/links:/usr/bin:/bin
app=$t/Docker.app/bin config=$DOCKER_CONFIG/config.json fail=0
program() { mkdir -p "$(dirname "$1")"; printf '#!/bin/bash\n%s\n' "${2:-exit 0}" >"$1"; chmod +x "$1"; }
is() { if [[ $2 == "$3" ]]; then echo "ok    $1"; else echo "FAIL  $1: '$2', expected '$3'"; fail=1; fi; }
desktop() {
  rm -rf "$t"/{brew,links,config,Docker.app,prefix/added-tools}
  mkdir -p "$t"/{links,brew/bin} "$DOCKER_CONFIG/cli-plugins"
  # Works like docker: a plugin is found in the extra directories first, then in cli-plugins.
  program "$app/docker" 'for d in $(jq -r ".cliPluginsExtraDirs[]?" "$DOCKER_CONFIG/config.json") "$DOCKER_CONFIG/cli-plugins"; do [[ -x $d/docker-$1 ]] && exit 0; done; exit 1'
  for c in docker-credential-desktop docker-credential-osxkeychain docker-compose docker-buildx; do program "$app/$c"; done
  ln -s "$app"/docker{,-credential-desktop,-credential-osxkeychain} "$t/links/"
  ln -s "$app"/docker-{compose,buildx} "$DOCKER_CONFIG/cli-plugins/"
  echo '{"auths":{"registry.example":{}},"credsStore":"desktop","currentContext":"x"}' >"$config"
  cat >"$t/brew/bin/brew" <<F
#!/bin/bash
cellar=$t/brew/cellar; mkdir -p \$cellar
case \$1 in
  list) [[ -e \$cellar/\$3 ]]; exit ;;
  uninstall) rm "\$cellar/\$3"
    case \$3 in
      docker) rm "$t/brew/bin/docker" ;;
      docker-credential-helper) rm "$t/brew/bin/docker-credential-osxkeychain" ;;
      *) rm "$t/brew/lib/docker/cli-plugins/\$3" ;;
    esac; exit ;;
esac
shift; echo "\$*" >>"$t/installed"
for f; do touch "\$cellar/\$f"; done
for f; do case \$f in
  docker) cp "$app/docker" "$t/brew/bin/" ;;
  docker-credential-helper) cp "$app/docker-credential-osxkeychain" "$t/brew/bin/" ;;
  *) mkdir -p "$t/brew/lib/docker/cli-plugins"; cp "$app/\$f" "$t/brew/lib/docker/cli-plugins/" ;;
esac; done
F
  chmod +x "$t/brew/bin/brew"
}

desktop
out=$("$tool"); is "check finds all four dependencies" "$? $(grep -c '^needs' <<<"$out")" "1 4"
is "check changes nothing" "$(jq -r .credsStore "$config")" desktop
"$tool" --repair >/dev/null; is "repair leaves a working Docker Desktop alone" "$(jq -c 'keys' "$config")" '["auths","credsStore","currentContext"]'
"$tool" --fix >/dev/null; is "fix succeeds" $? 0
is "fix installs what is missing" "$(paste -sd' ' "$t/installed")" "docker docker-compose docker-buildx docker-credential-helper"
is "fix keeps the other settings" "$(jq -c '[.auths,.credsStore,.currentContext]' "$config")" '[{"registry.example":{}},"osxkeychain","x"]'
rm "$t/installed"; "$tool" --fix >/dev/null; is "a second fix installs nothing" "$? $(ls "$t/installed" 2>/dev/null)" "0 "
is "and adds the directory once" "$(jq '.cliPluginsExtraDirs|length' "$config")" 1
rm -rf "$t/Docker.app"; docker compose; is "compose works after Docker Desktop is gone" $? 0
"$tool" >/dev/null; is "check agrees" $? 0

desktop
before=$(jq -Sc . "$config")
"$tool" --fix >/dev/null
is "added lists the packages" "$("$tool" --added | paste -sd' ' -)" "docker docker-compose docker-buildx docker-credential-helper"
"$tool" --undo >/dev/null; is "undo succeeds" $? 0
is "undo restores the settings" "$(jq -Sc . "$config")" "$(jq -Sc '.credsStore="osxkeychain"' <<<"$before")"
is "undo removes the packages" "$(ls "$t/brew/cellar")" ""

desktop
brew install docker docker-compose
"$tool" --fix >/dev/null
is "packages from before are not ours" "$("$tool" --added | paste -sd' ' -)" "docker-buildx docker-credential-helper"
"$tool" --undo >/dev/null
is "and undo keeps them" "$(ls "$t/brew/cellar" | paste -sd' ' -) $(jq -c .cliPluginsExtraDirs "$config" | grep -c brew)" "docker docker-compose 1"

desktop
"$tool" --fix >/dev/null; rm -rf "$t/Docker.app" "$t"/links/*
"$tool" --undo >/dev/null
is "undo without Docker Desktop leaves no missing login helper" "$(jq -c .credsStore "$config")" null

desktop
brew install docker docker-compose docker-buildx docker-credential-helper
rm -rf "$t/Docker.app"
"$tool" --repair >/dev/null; docker buildx; is "repair after Docker Desktop was uninstalled first" "$? $(jq -r .credsStore "$config")" "0 osxkeychain"

desktop
mv "$config" "$t/real.json"; ln -s "$t/real.json" "$config"
"$tool" --fix >/dev/null; is "a linked config.json stays a link" "$([[ -L $config ]] && jq -r .credsStore "$t/real.json")" osxkeychain
desktop; echo '{broken' >"$config"
"$tool" --fix >/dev/null 2>&1; is "a broken config.json is not overwritten" "$(($? != 0)) $(cat "$config")" "1 {broken"
desktop; rm "$config"; "$tool" --fix >/dev/null; is "works without a config.json" $? 0
exit $fail
