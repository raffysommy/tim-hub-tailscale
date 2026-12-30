#!/bin/sh
# run.sh [delay] - supervised by procd
B=/overlay/tailscale; T=/tmp/tailscale-ppp
mkdir -p $T; chmod 700 $T; rm -f $T/stop
sleep ${1:-0} & wait $!
[ -e $T/stop ] && exit 0
sh $B/cleanup.sh
# only the node key lives in flash; logs, caches and Taildrop files stay in RAM
HOME=$T TS_LOGS_DIR=$T TS_DISABLE_PORTMAPPER=1 nice -n 5 $B/tailscaled --tun=ppp-l2tp:tailscale0 \
  --state=$B/state/tailscaled.state --statedir=$T --socket=$T/s --port=41642 --no-logs-no-support >> $T/log 2>&1 &
P=$!; n=0
trap 'sh $B/cleanup.sh; exit 0' TERM INT
while [ -d /proc/$P ] && [ ! -e $T/stop ]; do
  sh $B/rules.sh add   # also restores them after a firewall reload
  if [ $(awk '/MemAvailable/{print $2}' /proc/meminfo) -lt 40000 ]; then
    logger -t tailscale-ppp "low memory, stopping for 5 minutes"
    sh $B/cleanup.sh; sleep 300 & wait $!; exit 1
  fi
  [ $(wc -c < $T/log) -gt 512000 ] && { tail -c 100000 $T/log > $T/log.old; : > $T/log; }
  n=$((n+1)); [ $n = 40 ] && { echo 0 > $B/boot-attempts; logger -t tailscale-ppp "stable for 10 minutes"; }
  sleep 15 & wait $!
done
sh $B/cleanup.sh
