#!/usr/bin/env bash
# Sets up a development container (profile "dev" in virtual-machines.nix).
# Run inside it, as the normal user: ssh NAME 'bash -s' < containers/setup.sh
# Safe to run again. Afterwards, restart the container once, and then run
# ~/t3os-adopt/t3os-adopt apply in it for the agent screens and Chrome.
set -euo pipefail
ANDROID_API=36
ANDROID_TOOLS=17093898 # version of Google's command line tools
ADOPT_COMMIT=ad8ca82   # t3os-adopt, the version that was read and tested
export ANDROID_HOME=$HOME/Android/Sdk
export PATH=$HOME/.local/bin:$HOME/.local/share/mise/shims:$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
apt() { sudo DEBIAN_FRONTEND=noninteractive apt-get -qq -y -o DPkg::Lock::Timeout=600 "$@"; }

echo "== system packages and Docker"
sudo loginctl enable-linger "$USER"
if [ ! -e /etc/apt/sources.list.d/docker.list ]; then
  sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release; echo "$VERSION_CODENAME") stable" |
    sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
fi
apt update
apt install gh ripgrep rsync zstd strace python3 openjdk-21-jdk-headless iproute2 \
  libpulse0 libnss3 libxcb-cursor0 libxkbfile1 libgl1 libegl1 libvulkan1 \
  docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin >/dev/null
sudo usermod -aG docker,kvm,render "$USER"

# Logins, SSH commands and services all get the same PATH.
printf 'PATH="%s"\nANDROID_HOME="%s"\n' "$PATH" "$ANDROID_HOME" | sudo tee /etc/environment >/dev/null
mkdir -p ~/.config/environment.d ~/Code
cp /etc/environment ~/.config/environment.d/10-tools.conf

node() { # Node through mise, then Codex
  [ -x ~/.local/bin/mise ] || curl -fsSL https://mise.run | sh
  mise use -g -y node@24 uv pnpm
  command npm install -g --silent @openai/codex
  mise reshim
}
claude_code() { [ -x ~/.local/bin/claude ] || curl -fsSL https://claude.ai/install.sh | bash; }
t3code() {
  [ -x ~/.local/bin/t3 ] || curl -fsSL https://t3.codes/install.sh | sh
  [ -e ~/.config/systemd/user/t3code.service ] || t3 service install
}
android() {
  if [ ! -x "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" ]; then
    mkdir -p "$ANDROID_HOME/cmdline-tools"
    curl -fsSL -o /tmp/android-tools.zip "https://dl.google.com/android/repository/commandlinetools-linux-${ANDROID_TOOLS}_latest.zip"
    unzip -q /tmp/android-tools.zip -d "$ANDROID_HOME/cmdline-tools"
    mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"
    rm /tmp/android-tools.zip
  fi
  (yes || true) | sdkmanager --licenses >/dev/null
  sdkmanager platform-tools emulator "platforms;android-$ANDROID_API" "build-tools;$ANDROID_API.0.0" \
    "system-images;android-$ANDROID_API;google_apis;x86_64" >/dev/null
  avdmanager list avd -c | grep -qx phone ||
    echo no | avdmanager create avd -n phone -k "system-images;android-$ANDROID_API;google_apis;x86_64" -d pixel_7 >/dev/null
}

echo "== Node, Codex, Claude Code, T3 Code, Android"
failed=
for job in node claude_code t3code android; do $job >"/tmp/setup-$job.log" 2>&1 & pids+=("$job:$!"); done
for p in "${pids[@]}"; do
  if wait "${p#*:}"; then echo "   ${p%:*} ok"; else echo "   ${p%:*} FAILED"; tail -15 "/tmp/setup-${p%:*}.log"; failed=1; fi
done
[ -z "$failed" ] || exit 1

echo "== t3os-adopt (downloaded and fixed, not run)"
[ -d ~/t3os-adopt ] || git clone -q https://github.com/Aryan-Poonacha/t3os-adopt ~/t3os-adopt
cd ~/t3os-adopt && git checkout -q "$ADOPT_COMMIT"
# A container may not change kernel settings. The server already has the ones that matter.
sed -i 's|^    sudo("sysctl", "-q", "-p", SYSCTL)$|    sudo("sysctl", "-q", "-p", SYSCTL, check=False)|' t3os-adopt
grep -q 'SYSCTL, check=False' t3os-adopt
echo "== done"
