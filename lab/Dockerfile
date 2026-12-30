FROM alpine:3
RUN apk add --no-cache iproute2 iptables iperf3 iputils procps
COPY tailscaled tailscale derper /usr/local/bin/
