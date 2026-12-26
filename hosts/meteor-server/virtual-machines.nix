# Virtual machines and system containers, managed by Incus.
# They join the home network directly through the br0 bridge.
{ config, ... }:
{
  virtualisation.incus = {
    enable = true;
    preseed = {
      storage_pools = [ { name = "default"; driver = "zfs"; config.source = "apps/incus"; } ];
      profiles = [ {
        name = "default";
        devices = {
          root = { type = "disk"; path = "/"; pool = "default"; };
          eth0 = { type = "nic"; nictype = "bridged"; parent = "br0"; };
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
    # Only this port: two cables in one bridge could loop the network. (ens18: as a Proxmox VM)
    networks."05-uplink" = { matchConfig.Name = "enp5s0 ens18"; networkConfig.Bridge = "br0"; };
  };
}
