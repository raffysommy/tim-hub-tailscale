# Tailscale on the TIM Hub

🇮🇹 [Istruzioni in italiano](README.it.md)

Run Tailscale as a subnet router on a rooted TIM Hub with the Ansuel GUI, **without rebuilding the kernel**.

The router's kernel has neither TUN nor WireGuard. This patch gives `tailscaled` a network interface built on `/dev/ppp`, which the kernel does have:

| `--tun=` | How it works | Use |
|---|---|---|
| `ppp-l2tp:NAME` | PPPoL2TP over local UDP | the fastest, used here |
| `ppp-pty:NAME` | asynchronous PPP over a pseudo-terminal | fallback if `l2tp_ppp` is missing |

> Unofficial project, not affiliated with Tailscale, TIM, the router's manufacturer or the Ansuel GUI. Tested on a single router. Use it at your own risk, and make sure you know how to recover your router first.

## Contents

- `bin/`: `tailscaled` 1.106.7 prebuilt for the router (ARMv5, software floating point, CLI included)
- `patches/`: the patch for Tailscale v1.106.7
- `router/`: service, firewall rules and uninstall script
- `build.sh`: rebuilds the binary
- `lab/`: a full test in Docker on a private tailnet, with no router involved

## Performance

About 45-50 Mbit/s between a remote node and the LAN, in either direction. The router's CPU is the limit. Memory use is 25-40 MB.

## Installation

You need root access over SSH. Run these from your PC, in the repo folder, with your own values:

```sh
ROUTER=root@192.168.1.1
```

**1. Check the requirements.** You need `/dev/ppp`, at least 60 MB free in `/overlay` and about 100 MB of `MemAvailable`:

```sh
ssh $ROUTER 'ls /dev/ppp; df -h /overlay; grep MemAvailable /proc/meminfo; lsmod | grep l2tp_ppp'
```

**2. Copy the files** (with `tar`, since the router may not have SFTP):

```sh
(cd bin && sha256sum -c SHA256SUMS)
ssh $ROUTER 'mkdir -p /overlay/tailscale/state && chmod 700 /overlay/tailscale /overlay/tailscale/state'
tar -C router -cf - . | ssh $ROUTER 'tar -C /overlay/tailscale -xf -'
ssh $ROUTER 'cat > /overlay/tailscale/tailscaled' < bin/tailscaled-1.106.7-timhub-armv5
```

**3. Enable the service**, on the router:

```sh
cd /overlay/tailscale
chown -R root:root . && chmod 700 . && chmod 755 tailscaled ts *.sh
ln -sf tailscaled tailscale
mv tailscale-ppp.init /etc/init.d/tailscale-ppp && chmod 755 /etc/init.d/tailscale-ppp
/etc/init.d/tailscale-ppp enable
/etc/init.d/tailscale-ppp start
```

**4. Join your tailnet**, on the router. Use your own LAN subnet, then open the link it prints:

```sh
/overlay/tailscale/ts up --hostname timhub --netfilter-mode=off --accept-dns=false \
  --accept-routes=false --advertise-routes=192.168.1.0/24
/overlay/tailscale/ts set --auto-update=false
```

**5. In the Tailscale admin console**, approve the route on the new node. Choose **Disable key expiry** if you don't want to log in again periodically.

> Keep auto-update off: the official build does not work without TUN.

## Usage

```sh
/overlay/tailscale/ts status              # the usual tailscale CLI
/etc/init.d/tailscale-ppp stop            # stops it and removes its firewall rules
/etc/init.d/tailscale-ppp start
tail -f /tmp/tailscale-ppp/log
sh /overlay/tailscale/uninstall.sh        # removes everything from the router
```

After uninstalling, delete the node from the admin console too.

## How it behaves

- **Boot:** it starts 60 seconds after the init scripts reach it, so allow a few minutes after a reboot.
- **Boot guard:** after two boots in a row without 10 stable minutes it stays off, so it can't trap the router in a reboot loop. `start` turns it back on.
- **Memory:** it pauses for 5 minutes if less than 40 MB is available.
- **Flash:** only the essentials live in `/overlay`; logs and caches stay in RAM. Don't let `/overlay` fill up.
- **Firewall:** its rules carry the comment `tailscale-ppp` and are checked every 15 seconds. They let the tailnet reach the LAN; use Tailscale ACLs to limit who can.
- **UDP port 41642 instead of 41641:** if a PC on your LAN runs Tailscale on the default port, the two can clash in the router's NAT and inbound traffic becomes much slower. To change it, edit both `run.sh` and `rules.sh`.

## Limitations

- The tailnet can reach your LAN, but LAN devices **cannot** reach other subnets in the tailnet. Turning on `--accept-routes` needs extra rules and care with overlapping subnets.
- Traffic to the LAN is masqueraded: devices see the router's IP as the source.
- Under load the kernel may log `blog_link` warnings. The cause is unknown and no effect has been seen.
- Long-term stability and phone calls under load have not been tested.

## Building and testing

You need Git and Go (the right version is downloaded automatically). The lab also needs Docker, Python 3 and `/dev/ppp` on your PC.

```sh
./build.sh          # build/tailscaled, for the router
./build.sh lab      # amd64 binaries for the lab
./lab/run.sh        # about 40 seconds, cleans up after itself
```

The build is reproducible: with the same Go version, `build/tailscaled` should match the hash in `bin/SHA256SUMS`.

## Updating Tailscale

1. Port the patch to the new version and save it as `patches/tailscale-vX.Y.Z-ppp.patch`. It adds `net/tstun/ppp_linux.go` and a small hook in `net/tstun/tun.go`. The `tun.Device` interface may change between versions.
2. Run `VERSION=X.Y.Z ./build.sh`, then `VERSION=X.Y.Z ./build.sh lab` and `./lab/run.sh`.
3. Copy the binary and swap it, keeping the old one and its state so you can go back:

```sh
ssh $ROUTER 'cat > /overlay/tailscale/tailscaled.new' < build/tailscaled
```

```sh
# on the router
cd /overlay/tailscale && chmod 755 tailscaled.new && ./tailscaled.new --version
/etc/init.d/tailscale-ppp stop
cp state/tailscaled.state state/tailscaled.state.old
mv tailscaled tailscaled.old && mv tailscaled.new tailscaled
/etc/init.d/tailscale-ppp start
```

Don't do this while connected through Tailscale itself: the swap drops the connection.

## License

The patch and scripts are released under the BSD 3-Clause license, see `LICENSE`. Tailscale uses the same license, see `LICENSE.tailscale`. The licenses of the libraries included in the binary are listed in [Tailscale's repository](https://github.com/tailscale/tailscale/tree/v1.106.7/licenses).
