# T3 Code, with Claude Code, Codex and Pi. Nix prepares the server; the programs
# live in the home folder and update themselves.
# Agents here run as mi3lix9, who has sudo: for work on this server only.
{ lib, pkgs, ... }:
let
  onlyMe = { ConditionUser = "mi3lix9"; };
  env = {
    PATH = lib.mkForce "%h/.local/bin:/run/wrappers/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin";
    NPM_CONFIG_PREFIX = "%h/.local"; # npm installs into the home folder
  };
in
{
  programs.nix-ld.enable = true; # lets normal Linux programs run on NixOS
  environment.localBinInPath = true; # ~/.local/bin
  environment.systemPackages = with pkgs; [ gh jq nodejs ripgrep ];
  users.users.mi3lix9.linger = true; # keeps T3 running without a login

  # T3 creates and updates this service itself. These are only extra settings.
  systemd.user.services.t3code = {
    overrideStrategy = "asDropin";
    environment = env // {
      T3CODE_HOST = "127.0.0.1"; # reached only through Traefik
      T3CODE_PORT = "3773";
    };
  };

  # First install, only when something is missing.
  systemd.user.services.t3code-setup = {
    description = "Install T3 Code and Pi if missing";
    wantedBy = [ "default.target" ];
    unitConfig = onlyMe;
    environment = env;
    # Not oneshot: NixOS would wait for it before turning nix-ld on.
    serviceConfig = { Restart = "on-failure"; RestartSec = 60; };
    script = ''
      set -o pipefail
      if [ ! -x ~/.local/bin/t3 ]; then
        curl -fsSL https://t3.codes/install.sh | sh
      fi
      [ -e ~/.config/systemd/user/t3code.service ] || t3 service install
      [ -x ~/.local/bin/pi ] || npm install -g --ignore-scripts @earendil-works/pi-coding-agent
    '';
  };

  # T3 updates every night. Claude, Codex and Pi are updated by T3 itself:
  # Settings > Providers > Advanced > Automatically update provider CLIs.
  systemd.user.services.t3code-update = {
    description = "Update T3 Code";
    unitConfig = onlyMe;
    environment = env;
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "%h/.local/bin/t3 update --yes";
      # GitHub allows only a few anonymous checks per hour from one home address.
      Restart = "on-failure";
      RestartSec = "20min";
    };
  };
  systemd.user.timers.t3code-update = {
    wantedBy = [ "timers.target" ];
    timerConfig.OnCalendar = "05:30";
  };
}
