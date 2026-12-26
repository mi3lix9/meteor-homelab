# Dashboard for the server: Cockpit, with a link to the Incus web page.
# Home network only. Pocket ID is the login, for its "admins" group.
# Addresses and secrets are in /srv/apps/dashboard/.env.
{ config, lib, pkgs, ... }:
let
  envFile = "/srv/apps/dashboard/.env";
  # Adds "Incus" to Cockpit's menu. cockpit.example.com leads to incus.example.com.
  incusLink = pkgs.symlinkJoin {
    name = "cockpit-incus";
    paths = lib.mapAttrsToList (file: pkgs.writeTextDir "share/cockpit/incus/${file}") {
      "manifest.json" = builtins.toJSON { menu.index = { label = "Incus"; order = 25; }; };
      "incus.css" = ''
        :root { color-scheme: light dark; }
        body { margin: 2rem; font: 1rem/1.5 system-ui, sans-serif; }
        a { display: inline-block; padding: .5rem 1rem; border-radius: 6px; background: #06c; color: #fff; text-decoration: none; }
      '';
      "incus.js" = ''
        document.getElementById("open").href = "https://" + location.hostname.replace(/^[^.]+/, "incus") + "/";
      '';
      "index.html" = ''
        <!doctype html>
        <html lang="en">
        <meta charset="utf-8">
        <title>Incus</title>
        <link rel="stylesheet" href="incus.css">
        <script src="incus.js" defer></script>
        <h1>Virtual machines and system containers</h1>
        <p>They have their own page, with the same login.</p>
        <a id="open" target="_blank" rel="noopener">Open Incus</a>
        </html>
      '';
    };
  };
in
{
  services.cockpit = {
    enable = true;
    showBanner = false;
    plugins = [ pkgs.cockpit-dockermanager pkgs.cockpit-files pkgs.cockpit-zfs incusLink ];
  };
  environment.systemPackages = [ config.services.cockpit.package ]; # for its "administrative access"
  # Not the usual Cockpit with a password: one that is already signed in as
  # mi3lix9. Only Traefik may lead to it, after oauth2-proxy has said yes.
  systemd.sockets.cockpit.enable = false;
  environment.etc."cockpit/cockpit.conf".source = lib.mkForce (pkgs.writeText "cockpit.conf" ''
    [WebService]
    LoginTo = false
  '');
  systemd.user.services.cockpit-dashboard = {
    description = "Cockpit behind Pocket ID";
    wantedBy = [ "default.target" ];
    unitConfig.ConditionUser = "mi3lix9";
    environment.PATH = lib.mkForce "/run/wrappers/bin:/etc/profiles/per-user/%u/bin:/run/current-system/sw/bin";
    serviceConfig = {
      ExecStart = "${config.services.cockpit.package}/libexec/cockpit-ws --for-tls-proxy --address 127.0.0.1 --port 9090 --local-session=${config.services.cockpit.package}/bin/cockpit-bridge";
      Restart = "always";
      RestartSec = 5;
    };
  };

  # Asks Pocket ID who is there. Traefik uses it for any page: see dashboard.yml.
  services.oauth2-proxy = {
    enable = true;
    provider = "oidc";
    keyFile = envFile;
    scope = "openid profile email groups";
    email.domains = [ "*" ]; # the group below decides
    upstream = [ "static://202" ];
    reverseProxy = true;
    trustedProxyIP = [ "127.0.0.1/32" ];
    cookie.expire = "24h0m0s";
    extraConfig = {
      allowed-group = "admins";
      code-challenge-method = "S256";
      insecure-oidc-allow-unverified-email = true; # Pocket ID doesn't verify them
      skip-provider-button = true;
    };
  };
  systemd.services.oauth2-proxy = {
    startLimitIntervalSec = 0; # keep trying until Pocket ID is up
    serviceConfig.RestartSec = 10;
  };

  # Incus signs in with Pocket ID itself.
  virtualisation.incus.ui.enable = true;
  systemd.services.incus-web = {
    description = "Settings for the Incus web page";
    wantedBy = [ "multi-user.target" ];
    requires = [ "incus.service" ];
    after = [ "incus.service" "incus-preseed.service" ];
    path = [ config.virtualisation.incus.clientPackage ];
    serviceConfig = { Type = "oneshot"; RemainAfterExit = true; EnvironmentFile = envFile; };
    script = ''
      # The audience makes Incus refuse sign-ins meant for other apps.
      incus config set core.https_address=127.0.0.1:8443 \
        oidc.issuer="$OAUTH2_PROXY_OIDC_ISSUER_URL" \
        oidc.client.id="$INCUS_OIDC_CLIENT_ID" \
        oidc.audience="$INCUS_OIDC_CLIENT_ID" < /dev/null
    '';
  };
}
