# Virtual machines and system containers, managed by Incus.
# They join the home network directly through the br0 bridge.
{ config, ... }:
{
  virtualisation.incus = {
    enable = true;
    preseed = {
      storage_pools = [
        { name = "default"; driver = "zfs"; config.source = "apps/incus"; }
        { name = "dev"; driver = "btrfs"; config.source = "/mnt/dev/incus"; } # the development NVMe
      ];
      profiles = [ {
        name = "default";
        devices = {
          root = { type = "disk"; path = "/"; pool = "default"; };
          eth0 = { type = "nic"; nictype = "bridged"; parent = "br0"; };
        };
      } {
        # Development containers: incus launch images:ubuntu/26.04/cloud NAME -p dev
        # Ubuntu keeps /tmp in memory, where leftover test files count towards the limit
        # below. To keep it on disk, run once inside: sudo systemctl mask tmp.mount
        # and restart the container.
        name = "dev";
        config = {
          "limits.memory" = "48GiB"; # a maximum, not reserved
          "limits.cpu.priority" = "5"; # the other apps go first when the CPU is busy
          "security.nesting" = "true"; # Docker inside
          "security.syscalls.intercept.mknod" = "true";
          "security.syscalls.intercept.setxattr" = "true";
          # Same DNS as the server.
          "cloud-init.network-config" = builtins.toJSON {
            version = 2;
            ethernets.eth0 = {
              dhcp4 = true;
              dhcp4-overrides.use-dns = false;
              dhcp6-overrides.use-dns = false;
              ra-overrides.use-dns = false;
              nameservers.addresses = [ "192.168.10.1" "1.1.1.1" ];
            };
          };
          "cloud-init.user-data" = "#cloud-config\n" + builtins.toJSON {
            timezone = config.time.timeZone;
            # Not ssh_pwauth: it writes sshd_config before SSH is installed, and Ubuntu's own is then skipped.
            write_files = [ { path = "/etc/ssh/sshd_config.d/10-keys-only.conf"; content = "PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin no\n"; } ];
            users = [ {
              name = "mi3lix9";
              uid = 1000;
              shell = "/bin/bash";
              sudo = "ALL=(ALL) NOPASSWD:ALL";
              ssh_authorized_keys = config.users.users.mi3lix9.openssh.authorizedKeys.keys;
            } ];
            package_update = true;
            packages = [ "openssh-server" "curl" "git" "jq" "unzip" "build-essential" ];
          };
        };
        devices = {
          root = { type = "disk"; path = "/"; pool = "dev"; };
          eth0 = { type = "nic"; nictype = "bridged"; parent = "br0"; };
          gpu = { type = "unix-char"; path = "/dev/dri/renderD128"; mode = "0666"; };
        };
      } ];
    };
  };
  # Home Assistant OS ignores the power button of an Incus VM, so it would lose
  # power when the server shuts down. Shut it down from the inside first.
  systemd.services.haos-shutdown = {
    description = "Clean shutdown of Home Assistant OS";
    wantedBy = [ "multi-user.target" ];
    after = [ "incus-startup.service" ];
    path = [ config.virtualisation.incus.clientPackage ];
    serviceConfig = { Type = "oneshot"; RemainAfterExit = true; TimeoutStopSec = 120; };
    script = "true";
    preStop = ''
      incus exec haos -- ha host shutdown < /dev/null
      until [ "$(incus list -c s -f csv haos)" = STOPPED ]; do sleep 1; done
    '';
  };
  networking.nftables.enable = true; # required by Incus
  users.users.mi3lix9.extraGroups = [ "incus-admin" ]; # no sudo needed, but equal to root access

  # The real port joins the bridge, and the server's own addresses are on br0.
  systemd.network = {
    netdevs."10-br0".netdevConfig = { Name = "br0"; Kind = "bridge"; };
    # Only one port: two cables in one bridge could loop the network. (ens18: as a Proxmox VM)
    # Port 1, by hardware address: names like enp5s0 change when a PCIe card is added.
    networks."05-uplink" = { matchConfig.PermanentMACAddress = "00:e0:1b:67:a5:78"; networkConfig.Bridge = "br0"; };
    networks."05-uplink-vm" = { matchConfig.Name = "ens18"; networkConfig.Bridge = "br0"; };
  };
}
