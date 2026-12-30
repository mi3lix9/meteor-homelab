# Daily backup of the OPNsense settings, kept in a Git repository on the mirrored
# disks. Only changes are stored, and nothing is saved on days without any.
#
#   See the history:   sudo git -C /storage/backups/opnsense log --stat
#   Get an old one:    sudo git -C /storage/backups/opnsense show COMMIT:config.xml > config.xml
#   Restore it:        OPNsense > System > Configuration > Backups
#
# The settings contain passwords and private keys: never push that repository anywhere.
#
# Not created by this file:
#   zfs create storage/backups && chmod 700 /storage/backups
#   /srv/apps/opnsense-backup/curl.conf (root only), with one line: user = "KEY:SECRET"
#     The key's user needs "Diagnostics: Configuration History" to download, and the
#     "deny config write" privilege so that it can't delete or restore anything.
{ pkgs, ... }:
{
  systemd.services.opnsense-backup = {
    description = "Back up the OPNsense settings";
    startAt = "02:30";
    after = [ "zfs-mount.service" "network-online.target" ];
    wants = [ "network-online.target" ];
    onFailure = [ "opnsense-backup-failed.service" ];
    path = [ pkgs.curl pkgs.git pkgs.libxml2 pkgs.util-linux ];
    serviceConfig = {
      Type = "oneshot";
      TimeoutStartSec = "15min";
      UMask = "0077";
      RuntimeDirectory = "opnsense-backup"; # in memory, removed afterwards
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      ReadWritePaths = [ "/storage/backups" ];
    };
    script = ''
      set -o pipefail
      repo=/storage/backups/opnsense
      new=$RUNTIME_DIRECTORY/config.xml

      # Without the disks, this would quietly write to the system SSDs.
      mountpoint -q /storage/backups || { echo "/storage/backups is not mounted"; exit 1; }

      # The certificate is self-signed, so its public key is checked instead (-k skips
      # only the usual checks). After replacing it, curl fails here until this is updated.
      curl -sS --fail -k --pinnedpubkey "sha256//2tG9SbB2Bh2AESuy6uzUSDZWCmMDYvH6pZci15gSx/k=" \
        --retry 5 --retry-delay 30 --retry-all-errors --max-time 60 \
        -K /srv/apps/opnsense-backup/curl.conf -o "$new" \
        https://192.168.10.1:8443/api/core/backup/download/this

      # A login page or half a file must never replace a good backup.
      if ! xmllint --noout "$new" ||
        [ "$(xmllint --xpath 'boolean(/opnsense/system and /opnsense/interfaces)' "$new")" != true ]; then
        echo "OPNsense did not send a complete configuration"
        exit 1
      fi

      [ -d "$repo/.git" ] || git init -q -b main "$repo"
      cd "$repo"
      cp "$new" config.xml
      git add config.xml
      if git diff --cached --quiet; then echo "No changes"; exit 0; fi

      # OPNsense notes who made the last change, and where.
      {
        xmllint --xpath 'concat("Last change: ", /opnsense/revision/description)' "$new"
        echo
        xmllint --xpath 'concat("By ", /opnsense/revision/username)' "$new"
      } | git -c user.name=opnsense-backup -c user.email=root@localhost commit -q -F -
      git gc --quiet # Git stores whole files until it packs them
      git log -1 --stat --format='Saved %h: %s'
    '';
  };
  systemd.timers.opnsense-backup.timerConfig.Persistent = true;

  systemd.services.opnsense-backup-failed = {
    description = "Report a failed OPNsense backup";
    serviceConfig.Type = "oneshot";
    script = ''
      journalctl -u opnsense-backup.service -n 10 -o cat --no-pager |
        /run/current-system/sw/bin/notify-telegram --log "⚠️ OPNsense backup failed"
    '';
  };

  # In case the repository itself is damaged or deleted.
  services.sanoid.datasets."storage/backups" = {
    autosnap = true;
    autoprune = true;
    hourly = 0;
    daily = 30;
    monthly = 6;
    yearly = 0;
  };
}
