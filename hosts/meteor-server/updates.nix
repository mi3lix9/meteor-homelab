# Container updates. Diun queues new releases; this sends the ones that are at
# least 7 days old to T3 Code, where an agent follows apps/updates/AGENT.md.
{ pkgs, ... }:
{
  environment.systemPackages = [ pkgs.python3 ]; # the agent runs send.py too

  systemd.services.container-updates = {
    description = "Send container updates that are old enough to T3 Code";
    startAt = "10:00";
    after = [ "docker.service" "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [ pkgs.docker pkgs.python3 ];
    serviceConfig = {
      Type = "oneshot";
      User = "mi3lix9";
      EnvironmentFile = "/srv/apps/updates/.env";
    };
    script = ''
      if ! output=$(python3 /srv/apps/updates/send.py 2>&1); then
        echo "$output" | /run/current-system/sw/bin/notify-telegram --log "⚠️ Container updates need a look"
        echo "$output"
        exit 1
      fi
      echo "$output"
    '';
  };
  systemd.timers.container-updates.timerConfig.Persistent = true;
}
