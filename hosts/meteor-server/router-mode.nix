# Router mode: when the 5G router is plugged into the second port, this server
# becomes the home router. OPNsense runs in a VM straight from the real router's
# SSD, so the SSD can go back into the real router at any time.
#
#             normal                  router mode
#   port 1    server network (br0)    home network (br-home)
#   port 2    empty                   internet (br-wan)
#   br0       server, VMs, port 1     server and VMs only
#
# The ports are matched by hardware address: their names change with PCIe cards.
#
# The VM itself is not created by this file. To make it again (ID: see "ssd" below):
#   incus create opnsense --empty --vm --no-profiles -s default -d root,size=1GiB \
#     -c limits.cpu=4 -c limits.memory=4GiB -c security.secureboot=false \
#     -c boot.autostart=false -c boot.host_shutdown_timeout=75
#   incus config device add opnsense ssd disk source=/dev/disk/by-id/ID io.bus=nvme boot.priority=10
#   incus config device add opnsense wan nic nictype=bridged parent=br-wan hwaddr=00:16:3e:20:00:00
#   incus config device add opnsense home nic nictype=bridged parent=br-home hwaddr=00:16:3e:20:00:01
#   incus config device add opnsense srv nic nictype=bridged parent=br0 hwaddr=00:16:3e:20:00:02
# Autostart stays off: router-mode starts it, after port 1 has moved.
{ config, pkgs, ... }:
let
  port1 = "00:e0:1b:67:a5:78"; # also in virtual-machines.nix
  port2 = "00:e0:1b:67:a5:79";
  ssd = "/dev/disk/by-id/nvme-SPCC_M.2_PCIe_SSD_00000900032000000312";

  router-mode = pkgs.writeShellApplication {
    name = "router-mode";
    runtimeInputs = [ config.virtualisation.incus.clientPackage config.systemd.package ]
      ++ (with pkgs; [ coreutils curl gnugrep iproute2 iputils util-linux ]);
    text = ''
      vm=opnsense
      override=/run/systemd/network/05-uplink.network.d/router-mode.conf # gone after a restart
      hold=/run/router-mode.hold # do not start again until the cable is unplugged

      say() { echo "router-mode: $*"; }
      port() { # hardware address -> current name
        for n in /sys/class/net/*; do
          if [ -e "$n/device" ] && [ "$(cat "$n/address")" = "$1" ]; then basename "$n"; return; fi
        done
        return 1
      }
      linked() { [ "$(cat "/sys/class/net/$(port ${port2})/carrier" 2>/dev/null)" = 1 ]; }
      state() { incus list -c s -f csv "^$vm\$" </dev/null; }
      is_on() { [ -e "$override" ]; }
      move_port1() { # bridge
        p=$(port ${port1})
        networkctl reload
        networkctl reconfigure "$p"
        for _ in $(seq 1 20); do
          if [ "$(basename "$(readlink "/sys/class/net/$p/master")")" = "$1" ]; then return; fi
          sleep 1
        done
        say "port 1 did not move to $1"
        return 1
      }
      renew() { # ask the new network for addresses
        networkctl reconfigure br0 || true
        for c in $(incus list -c n -f csv type=container status=running </dev/null); do
          timeout 15 incus exec "$c" -- networkctl reconfigure eth0 </dev/null || true
        done
        # While there was no router, the server switched to 1.1.1.1, which doesn't
        # know the home addresses, and it stays there. Start with the router again.
        systemctl restart systemd-resolved || true
      }
      answers() {
        ping -c 1 -W 1 192.168.10.1 >/dev/null 2>&1 &&
          curl -sk -m 3 -o /dev/null https://192.168.10.1:8443/
      }

      turn_off() {
        if [ "$(state)" = RUNNING ]; then
          timeout 90 incus stop "$vm" --timeout 75 </dev/null || incus stop "$vm" --force </dev/null || true
        fi
        rm -f "$override"
        move_port1 br0 || true
        sleep 2
        renew
        say "off: port 1 is the server network"
      }

      turn_on() {
        if is_on && [ "$(state)" = RUNNING ]; then say "already on"; return; fi
        if [ ! -b ${ssd} ]; then say "the OPNsense SSD is not in this server"; return 1; fi
        if ! linked; then say "port 2 has no cable"; return 1; fi
        if ! is_on && ping -c 3 -W 1 192.168.10.1 >/dev/null 2>&1; then
          say "another router already uses 192.168.10.1"
          return 1
        fi
        mkdir -p "$(dirname "$override")"
        printf '[Network]\nBridge=br-home\n' > "$override"
        # Port 1 first, so that OPNsense never answers on the wrong network.
        if move_port1 br-home && { [ "$(state)" = RUNNING ] || incus start "$vm" </dev/null; }; then
          for _ in $(seq 1 60); do
            if answers; then
              renew
              say "on: OPNsense is the router"
              return
            fi
            sleep 2
          done
        fi
        say "OPNsense did not come up, going back"
        turn_off
        return 1
      }

      watch() { # a cable starts router mode; unplugging alone never stops it
        up=0
        while true; do
          if linked; then up=$((up + 1)); else up=0; rm -f "$hold"; fi
          if [ "$up" -ge 10 ] && [ ! -e "$hold" ] && ! is_on; then
            say "port 2 is connected"
            "$0" on || touch "$hold"
          fi
          sleep 1
        done
      }

      if [ "$(id -u)" != 0 ]; then exec /run/wrappers/bin/sudo "$0" "$@"; fi
      case "''${1:-status}" in
        on) exec 9>/run/router-mode.lock; flock 9; rm -f "$hold"; turn_on ;;
        off) exec 9>/run/router-mode.lock; flock 9; touch "$hold"; turn_off ;;
        watch) watch ;;
        status)
          if is_on; then echo "mode: router"; else echo "mode: normal"; fi
          if linked; then echo "port 2: connected"; else echo "port 2: empty"; fi
          if [ -b ${ssd} ]; then echo "OPNsense SSD: present"; else echo "OPNsense SSD: not here"; fi
          echo "OPNsense: $(state)"
          ;;
        *) echo "Usage: router-mode [on|off|status]"; exit 1 ;;
      esac
    '';
  };
in
{
  environment.systemPackages = [ router-mode ];

  systemd.services.router-mode = {
    description = "Become the home router when port 2 is connected";
    wantedBy = [ "multi-user.target" ];
    after = [ "incus-startup.service" "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig = {
      ExecStart = "${router-mode}/bin/router-mode watch";
      Restart = "always";
      RestartSec = 10;
    };
  };

  systemd.network = {
    netdevs."10-br-wan".netdevConfig = { Name = "br-wan"; Kind = "bridge"; };
    netdevs."10-br-home".netdevConfig = { Name = "br-home"; Kind = "bridge"; };
    networks."05-wan-port" = {
      matchConfig.PermanentMACAddress = port2;
      networkConfig.Bridge = "br-wan";
      linkConfig.RequiredForOnline = "no";
    };
    # The internet side belongs to OPNsense only: the server has no address on it.
    networks."10-br-wan" = {
      matchConfig.Name = "br-wan";
      networkConfig = { LinkLocalAddressing = "no"; IPv6AcceptRA = false; };
      linkConfig.RequiredForOnline = "no";
    };
    # Only a link-local IPv6 address, to reach the server if OPNsense breaks.
    networks."10-br-home" = {
      matchConfig.Name = "br-home";
      networkConfig = { LinkLocalAddressing = "ipv6"; IPv6AcceptRA = false; };
      linkConfig.RequiredForOnline = "no";
    };
  };

  # Docker makes the firewall also check traffic that only passes through a bridge.
  # The server has no route on these, so the reverse path check would drop it.
  networking.firewall.extraReversePathFilterRules = ''
    iifname { "br-wan", "br-home", "br0" } accept
  '';
}
