# Virtual machines and system containers, managed by Incus.
# They join the home network directly through the br0 bridge.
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
  networking.nftables.enable = true; # required by Incus
  users.users.mi3lix9.extraGroups = [ "incus-admin" ]; # no sudo needed, but equal to root access

  # The real port joins the bridge, and the server's own addresses are on br0.
  systemd.network = {
    netdevs."10-br0".netdevConfig = { Name = "br0"; Kind = "bridge"; };
    networks."05-uplink" = { matchConfig.Name = "en*"; networkConfig.Bridge = "br0"; };
  };
}
