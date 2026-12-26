# The system runs on two mirrored SSDs (ZFS pool "os").
# ZFS does not mirror the boot partition, so it is copied to the second SSD
# every time the system is rebuilt. The server can then start from either one.
{ pkgs, ... }:
let
  # "nofail": still start if this SSD is dead.
  options = [ "nofail" "x-systemd.device-timeout=15s" ];
in
{
  fileSystems."/boot" = { inherit options; };
  fileSystems."/boot-b" = {
    device = "/dev/disk/by-label/BOOT-B";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" ] ++ options;
  };

  boot.loader.systemd-boot.extraInstallCommands = ''
    if ${pkgs.util-linux}/bin/mountpoint -q /boot && ${pkgs.util-linux}/bin/mountpoint -q /boot-b; then
      ${pkgs.rsync}/bin/rsync -rt --modify-window=1 --delete --exclude=/loader/random-seed /boot/ /boot-b/
    else
      echo "WARNING: a boot partition is missing, so the two SSDs were not synced" >&2
    fi
  '';
}
