{ config, lib, pkgs, ... }:
{
  imports = [ ./hardware-configuration.nix ./disk-checks.nix ./virtual-machines.nix ./t3code.nix ./dashboard.nix ./system-mirror.nix ./updates.nix ./router-mode.nix ./opnsense-backup.nix ];

  # Boot. The default long-term kernel stays, because ZFS supports only certain versions.
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;
  # Drivers for both the VM and the real server.
  boot.initrd.availableKernelModules = [
    "nvme" "ahci" "xhci_pci" "ehci_pci" "usbhid" "usb_storage" "sd_mod"
    "virtio_pci" "virtio_scsi" "virtio_blk"
  ];

  # ZFS
  boot.supportedFilesystems = [ "zfs" ];
  boot.zfs.extraPools = [ "storage" ]; # the two 8 TB disks, mounted at /storage
  boot.zfs.forceImportRoot = false;
  networking.hostId = "0001b38f"; # must never change
  boot.kernelParams = [
    "zfs.zfs_arc_max=17179869184" # disk cache: at most 16 GB
    "zfs.zfs_bclone_enabled=0"    # block cloning off
  ];
  services.zfs.trim.enable = true;
  services.lvm.enable = false; # not used; storage is ZFS

  # A single NVMe disk for development, not mirrored. The server still starts without it.
  fileSystems."/mnt/dev" = {
    device = "/dev/disk/by-label/dev";
    fsType = "btrfs";
    options = [ "compress=zstd" "noatime" "nofail" ];
  };

  # Snapshots of the photos and everyone's files. Old ones are removed automatically.
  # Deleted files can be copied back from .zfs/snapshot inside each folder.
  services.sanoid = {
    enable = true;
    datasets."storage/photos" = {
      autosnap = true;
      autoprune = true;
      hourly = 24;
      daily = 30;
      monthly = 6;
      yearly = 0;
    };
    datasets."storage/users" = {
      recursive = true; # one dataset per person, new ones are included
      process_children_only = true;
      autosnap = true;
      autoprune = true;
      hourly = 24;
      daily = 30;
      monthly = 6;
      yearly = 0;
    };
  };
  zramSwap.enable = true;

  # Network. The real port is part of the br0 bridge, see virtual-machines.nix.
  networking.hostName = "meteor-server";
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-lan" = {
    matchConfig.Name = "br0";
    networkConfig.DHCP = "yes";
    # Fixed addresses, taken over from the Ubuntu VM. Never run both at once.
    address = [ "192.168.10.2/24" "fd00:10::1000/128" ];
    # DNS: the router first, 1.1.1.1 if it stops answering. OPNsense needs a rule for
    # this above the one that sends the server network to the internet.
    networkConfig.DNS = [ "192.168.10.1" "1.1.1.1" ];
    dhcpV4Config.UseDNS = false;
    dhcpV6Config.UseDNS = false;
    ipv6AcceptRAConfig.UseDNS = false;
    linkConfig.RequiredForOnline = "routable";
  };
  systemd.network.wait-online.anyInterface = true;

  # Docker. Its data lives on the apps pool, not the system pool.
  virtualisation.docker.enable = true;
  fileSystems."/var/lib/docker" = {
    device = "apps/docker";
    fsType = "zfs";
  };
  # Start apps after the storage pool is mounted. If it is missing, the apps
  # that don't need it still start.
  systemd.services.docker.after = [ "zfs-mount.service" ];

  # Settings shared by all apps; their Compose files read this as an env_file.
  environment.etc."apps/common.env".text = ''
    TZ=${config.time.timeZone}
  '';

  # Link the Compose files from ~/homelab to where Docker expects them.
  # A real file in the way is replaced. App data and .env files stay in /srv/apps.
  systemd.tmpfiles.rules = map
    (f: "L+ /srv/apps/${f} - - - - /home/mi3lix9/homelab/apps/${f}")
    [
      "auth/compose.yaml"
      "bitwarden/compose.yaml"
      "dockflare/compose.yaml"
      "immich/docker-compose.yml"
      "immich/hwaccel.ml.yml"
      "immich/hwaccel.transcoding.yml"
      "media/compose.yaml"
      "openwa/compose.yaml"
      "samba/compose.yaml"
      "samba/config.yml"
      "streaming/compose.yaml"
      "streaming/community-subtitles/bridge.py"
      "streaming/community-subtitles/app-overlay/subtitles.py"
      "traefik/compose.yaml"
      "traefik/dynamic"
      "updates/compose.yaml"
      "updates/send.py"
      "updates/watch"
    ];

  # Traefik uses the host network, so its ports are opened here.
  networking.firewall.allowedTCPPorts = [ 80 443 ];
  networking.firewall.allowedUDPPorts = [ 443 ];

  # Firmware for the Intel Arc graphics card
  hardware.enableRedistributableFirmware = true;
  hardware.cpu.intel.updateMicrocode = true;

  # The hardware watchdog restarts the server if it freezes.
  boot.kernelModules = [ "iTCO_wdt" ];
  systemd.settings.Manager.RuntimeWatchdogSec = "60s";

  # Access: SSH keys only
  services.openssh.enable = true;
  services.openssh.settings.PasswordAuthentication = false;
  services.openssh.settings.KbdInteractiveAuthentication = false;
  services.openssh.settings.PermitRootLogin = "no";
  users.users.mi3lix9 = {
    isNormalUser = true;
    extraGroups = [ "wheel" "docker" ]; # docker: no sudo needed, but equal to root access
    openssh.authorizedKeys.keys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKA2Si5BKDKWy/ZrFcRzl7/Qb+mD0YS2MV9vKQJ5n5En" ];
  };
  security.sudo.wheelNeedsPassword = false;

  services.qemuGuest.enable = true;
  time.timeZone = "Asia/Riyadh";
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  environment.systemPackages = with pkgs; [ git vim htop smartmontools gitleaks ];

  system.stateVersion = "26.11";
}
