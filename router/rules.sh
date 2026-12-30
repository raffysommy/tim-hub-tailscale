#!/bin/sh
# rules.sh add|del - all rules carry the comment "tailscale-ppp"
op=$1
r() {
  t=$1; c=$2; shift 2
  set -- "$@" -m comment --comment tailscale-ppp -j ${J:-ACCEPT}
  if [ "$op" = add ]; then
    iptables -t $t -C $c "$@" 2>/dev/null || iptables -t $t -I $c "$@"
  else
    while iptables -t $t -D $c "$@" 2>/dev/null; do :; done
  fi
}
# keep tunnel traffic out of the firmware's rate limiting (no ports are opened)
r raw PREROUTING -i lo -p udp -s 127.0.0.1 -d 127.0.0.1
r raw PREROUTING -i tailscale0
r raw PREROUTING -p udp --dport 41642
# tailnet -> LAN
r filter FORWARD -i tailscale0 -o br-lan
r filter FORWARD -i br-lan -o tailscale0 -m conntrack --ctstate RELATED,ESTABLISHED
J=MASQUERADE; r nat POSTROUTING -s 100.64.0.0/10 -o br-lan
