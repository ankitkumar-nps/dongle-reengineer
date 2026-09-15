#!/bin/bash
# Stream wlan0 signal for ~60s (1/sec) as the user walks. Reports each sample + stats.
H=192.168.5.1
N="${1:-60}"
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
$SSH user@$H "echo 1 | sudo -S -p '' bash -c '
IW=/usr/sbin/iw
vals=\"\"
for i in \$(seq 1 $N); do
  s=\$(\$IW dev wlan0 station dump | grep -m1 signal: | grep -oE -- \"-?[0-9]+\" | head -1)
  if [ -z \"\$s\" ]; then echo \"\$i: DISCONNECTED (out of range)\"; continue; fi
  echo \"\$i: \$s dBm\"; vals=\"\$vals \$s\"
  sleep 1
done
echo ---STATS---
echo \"\$vals\" | tr \" \" \"\n\" | awk \"NF{n++;sum+=\\\$1; if(mn==\\\"\\\"||\\\$1<mn)mn=\\\$1; if(mx==\\\"\\\"||\\\$1>mx)mx=\\\$1} END{if(n)printf \\\"strongest=%s  weakest=%s  avg=%.1f dBm  samples=%d\\n\\\", mx, mn, sum/n, n; else print \\\"no samples (disconnected)\\\"}\"
'"
echo "EXIT=$?"
