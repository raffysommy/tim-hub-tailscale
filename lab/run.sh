#!/bin/bash
# Private tailnet in Docker (headscale + derper), never touches your real one.
# Nodes: b (TUN, target), l2tp, pty, tun. Each one announces its own small LAN.
# Needs: ./build.sh lab, /dev/ppp on this PC. Removes its containers at the end.
set -euo pipefail
cd "$(dirname "$0")"; P=tshublab
[ -x ../build/lab/tailscaled ] || { echo "run ./build.sh lab first"; exit 1; }
clean() { docker rm -f $P-{b,l2tp,pty,tun,hs,derp} >/dev/null 2>&1 || true; docker network rm $P >/dev/null 2>&1 || true; }
trap clean EXIT; clean
docker build -q -t $P -f Dockerfile ../build/lab >/dev/null
docker network create --subnet 10.99.0.0/24 $P >/dev/null
docker run -d --name $P-derp --network $P --ip 10.99.0.250 $P derper -dev -a :3340 >/dev/null
docker run -d --name $P-hs --network $P --ip 10.99.0.2 -v "$PWD/headscale:/etc/headscale:ro" \
  --tmpfs /var/lib/headscale --tmpfs /var/run/headscale headscale/headscale:0.26.1 serve >/dev/null
for _ in $(seq 20); do docker exec $P-hs headscale users create lab >/dev/null 2>&1 && break; sleep .5; done
K=$(docker exec $P-hs headscale preauthkeys create -u 1 --reusable -e 1h 2>/dev/null | tail -1)
node() { # name index tunspec
  local d=/dev/net/tun; case $3 in ppp-*) d=/dev/ppp;; esac
  docker run -d --name $P-$1 --hostname $1 --network $P --ip 10.99.0.1$2 --device $d \
    --cap-add NET_ADMIN --cap-add SYS_ADMIN --security-opt apparmor=unconfined --sysctl net.ipv4.ip_forward=1 \
    -e TS_DEBUG_USE_DERP_HTTP=1 $P tailscaled --tun=$3 --state=mem: --no-logs-no-support >/dev/null
  docker exec $P-$1 sh -c "ip netns add lan; ip link add lan0 type veth peer name eth0 netns lan
    ip addr add 10.88.$2.1/24 dev lan0; ip link set lan0 up
    ip -n lan addr add 10.88.$2.2/24 dev eth0; ip -n lan link set eth0 up; ip -n lan link set lo up
    ip -n lan route add default via 10.88.$2.1; sleep 1
    timeout 25 tailscale up --login-server http://10.99.0.2:8080 --auth-key $K --advertise-routes 10.88.$2.0/24 --accept-routes --hostname $1" 2>&1 | tail -3
}
node b 0 tailscale0 & node l2tp 1 ppp-l2tp:tailscale0 & node pty 2 ppp-pty:tailscale0 & node tun 3 tailscale0 & wait
docker exec $P-hs headscale nodes list -o json | python3 -c "
import json,sys,subprocess
for n in json.load(sys.stdin):
  r=','.join(n.get('available_routes') or [])
  if r: subprocess.run(['docker','exec','$P-hs','headscale','nodes','approve-routes','-i',str(n['id']),'-r',r],stdout=subprocess.DEVNULL,check=True)"
sleep 4
docker exec -d $P-b ip netns exec lan iperf3 -s
bad=0
for n in l2tp pty tun; do
  x() { docker exec $P-$n ip netns exec lan "$@"; }
  s=ok; x ping -q -c5 -i.2 -W2 10.88.0.2 >/dev/null || s=FAIL
  x ping -q -c5 -i.2 -W2 -s 3000 10.88.0.2 >/dev/null || s=FAIL
  rate() { x iperf3 -c 10.88.0.2 -t 4 -J "$@" | python3 -c "import json,sys; print('%.0f'%(json.load(sys.stdin)['end']['sum_received']['bits_per_second']/1e6))"; }
  o=$(rate) || s=FAIL; i=$(rate -R) || s=FAIL
  docker logs $P-$n 2>&1 | grep -qE '^(panic|fatal error)' && s=FAIL
  echo "$n: $s, out ${o:-?} Mbit/s, in ${i:-?} Mbit/s"; [ $s = ok ] || bad=1
done
exit $bad
