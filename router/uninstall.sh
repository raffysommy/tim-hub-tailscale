#!/bin/sh
# removes Tailscale completely from this router
/etc/init.d/tailscale-ppp disable
/etc/init.d/tailscale-ppp stop
sleep 2
rm -f /etc/init.d/tailscale-ppp
rm -rf /overlay/tailscale /tmp/tailscale-ppp
sync; echo "Tailscale removed. Delete the node in the admin console too."
