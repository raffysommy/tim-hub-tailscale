#!/bin/sh
# stop our tailscaled and remove everything it added to the running system
B=/overlay/tailscale
for p in /proc/[0-9]*; do
  [ "$(readlink $p/exe 2>/dev/null)" = $B/tailscaled ] || continue
  kill ${p#/proc/} 2>/dev/null; n=0
  while [ -d $p ] && [ $n -lt 10 ]; do sleep 1; n=$((n+1)); done
  [ -d $p ] && kill -9 ${p#/proc/}
done
sh $B/rules.sh del
for p in 5210 5230 5250 5270; do ip rule del pref $p; ip -6 rule del pref $p; done 2>/dev/null
exit 0
