#!/bin/bash
# Capture N dBm samples + AP count. Arg1 = label (e.g. antenna-ON / antenna-OFF).
H=192.168.5.1
LABEL="${1:-run}"
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
echo "==== CAPTURE: $LABEL ===="
$SSH user@$H 'echo 1 | sudo -S -p "" bash -c "
IW=/usr/sbin/iw
echo -n \"connected AP: \"; \$IW dev wlan0 link | grep -E \"SSID|freq\" | tr -d \"\n\"; echo
echo signal_samples_dBm:
vals=\"\"
for i in \$(seq 1 20); do
  s=\$(\$IW dev wlan0 station dump | grep -m1 signal: | grep -oE -- \"-?[0-9]+\" | head -1)
  echo -n \"\$s \"; vals=\"\$vals \$s\"
  sleep 0.4
done
echo
echo \"\$vals\" | tr \" \" \"\n\" | awk \"NF{n++;sum+=\\\$1; if(min==\\\"\\\"||\\\$1<min)min=\\\$1; if(\\\$1>max)max=\\\$1} END{printf \\\"MIN=%s dBm  MAX=%s dBm  AVG=%.1f dBm  (n=%d)\\n\\\", min, max, sum/n, n}\"
echo -n \"AP_COUNT=\"; nmcli -t -f SSID device wifi list --rescan yes ifname wlan0 2>/dev/null | grep -c .
"'
echo "EXIT=$?"
