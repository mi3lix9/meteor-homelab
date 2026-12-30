# Disk checks, with alerts sent to Telegram.
#   Daily 03:00               short self-test on every disk
#   Sunday 04:00              scrub of every ZFS pool
#   First Monday 22:00        long self-test, one disk every two days
#   Sunday 12:00              summary, which also proves the alerts still work
{ config, lib, pkgs, ... }:
let
  # Usage: notify-telegram SUBJECT < markdown      tables, lists, links: see apps/alerts/MESSAGES.md
  #        notify-telegram --html SUBJECT < html
  #        notify-telegram --log SUBJECT < text    raw output, shown as code
  notify = pkgs.writeShellScript "notify-telegram" ''
    PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.curl pkgs.jq ]}
    . /srv/apps/alerts/.env
    format=markdown limit=30000 # Telegram allows 32768 characters
    case "$1" in
      --html) format=html; shift ;;
      --log) format=log limit=3500; shift ;;
    esac
    subject=$1
    body=$(head -c "$limit")
    # The address holds the token, so it is not passed as an argument others can see.
    send() {
      curl -sS --fail --retry 5 --retry-all-errors --max-time 20 -o /dev/null \
        -K <(echo "url = https://api.telegram.org/bot$TELEGRAM_BOT_TOKEN/$1") --json @-
    }
    jq -n --arg chat "$TELEGRAM_CHAT_ID" --arg subject "$subject" --arg body "$body" --arg format "$format" '
      "<h3>\($subject | @html)</h3>" as $title |
      {chat_id: $chat, rich_message: ({skip_entity_detection: true} +
        if $format == "markdown" then {markdown: "\($title)\n\n\($body)"}
        elif $format == "html" then {html: ($title + $body)}
        else {html: "\($title)<pre>\($body | @html)</pre>"} end)}' | send sendRichMessage ||
      # An alert must arrive, even if Telegram rejects the formatting.
      jq -n --arg chat "$TELEGRAM_CHAT_ID" --arg text "$subject"$'\n'"$body" '{chat_id: $chat, text: $text[:4000]}' | send sendMessage
  '';
  smartdNotify = pkgs.writeShellScript "smartd-notify" ''
    ${pkgs.jq}/bin/jq -nr '
      def row($name; $value): "<tr><th align=\"left\">\($name)</th><td>\($value // "–" | @html)</td></tr>";
      "<table bordered striped>" + row("Disk"; env.SMARTD_DEVICE) + row("Model"; env.SMARTD_DEVICEINFO) +
      row("Problem"; env.SMARTD_MESSAGE) + row("Since"; env.SMARTD_TFIRST) + "</table>" +
      "<details><summary>Full message</summary><pre>\(env.SMARTD_FULLMESSAGE // "" | @html)</pre></details>"
    ' | ${notify} --html "⚠️ $SMARTD_SUBJECT"
  '';
  # Alert on failed health or self-tests, bad sectors, and any newly replaced sector (5).
  smartdOptions = maxTemp:
    "-a -R 5! -W 0,0,${toString maxTemp} -s (S/../.././03|L/../0[1-7]/1/22:048) -m <nomailer> -M exec ${smartdNotify}";
in
{
  # For agents and other services too.
  environment.systemPackages = [ (pkgs.writeShellScriptBin "notify-telegram" ''exec ${notify} "$@"'') ];

  services.smartd = {
    enable = true;
    notifications.wall.enable = false;
    # NVMe runs hotter. "removable": don't fail if one is missing at startup.
    devices = map (device: { inherit device; options = "-d removable " + smartdOptions 75; }) [ "/dev/nvme0" "/dev/nvme1" ];
    defaults.autodetected = smartdOptions 60; # every other disk
  };

  services.zfs.autoScrub = {
    enable = true;
    interval = "Sun 04:00";
    randomizedDelaySec = "0";
  };
  services.zfs.zed.settings = {
    ZED_EMAIL_ADDR = [ "root" ]; # unused, but ZED sends nothing without it
    ZED_EMAIL_PROG = "${notify}";
    ZED_EMAIL_OPTS = "--log '@SUBJECT@'";
  };

  systemd.services.disk-report = {
    description = "Weekly disk summary";
    startAt = "Sun 12:00";
    path = [ pkgs.smartmontools config.boot.zfs.package pkgs.jq ];
    script = ''
      icon="✅ All disks OK"
      [ "$(zpool status -x)" = "all pools are healthy" ] || icon="⚠️ Disk problem"
      disks=
      for disk in $(smartctl --scan -j | jq -r '.devices[].name'); do
        rc=0
        info=$(smartctl -j -i -A -H -l selftest "$disk") || rc=$?
        # Exit bits: 1-2 cannot read, 3 failing, 4 attribute below limit, 7 failed self-test
        state=✅
        if [ $((rc & 0x9e)) -ne 0 ]; then state=⚠️; icon="⚠️ Disk problem"; fi
        disks+=$(jq -r --arg state "$state" '
          def raw($id): (.ata_smart_attributes.table // [] | map(select(.id == $id)) | first | .raw.value);
          (.ata_smart_self_test_log.standard.table[0] // .nvme_self_test_log.table[0]) as $test |
          [ "\($state) \((.user_capacity.bytes // 0) / 1e9 | if . >= 1000 then "\(. / 1000 | round) TB" else "\(round) GB" end)<br><code>\(.serial_number)</code>",
            "\(.temperature.current // "–") °C",
            (raw(5) // .nvme_smart_health_information_log.media_errors // "–"),
            (if $test == null then "none"
             elif $test.status.passed == true or $test.self_test_result.value == 0 then "passed"
             elif $test.status.passed == false or ($test.self_test_result.value // 0) >= 5 then "FAILED"
             else "not finished" end)
          ] | "<tr>" + (map("<td>\(.)</td>") | join("")) + "</tr>"' <<< "$info")
      done
      pools=$(zpool status -j --json-int | jq -r '.pools[] |
        [ .name, .state, .error_count,
          (if .scan_stats.function == "SCRUB" and .scan_stats.state == "FINISHED"
           then (.scan_stats.end_time | strflocaltime("%d %b")) else "not yet" end)
        ] | "<tr>" + (map("<td>\(.)</td>") | join("")) + "</tr>"')
      ${notify} --html "$icon" << EOF
      <table bordered striped><tr><th>Disk</th><th>Temp</th><th>Bad sectors</th><th>Last test</th></tr>$disks</table>
      <table bordered striped><tr><th>Pool</th><th>State</th><th>Errors</th><th>Last scrub</th></tr>$pools</table>
      EOF
    '';
  };
  systemd.timers.disk-report.timerConfig.Persistent = true;
}
