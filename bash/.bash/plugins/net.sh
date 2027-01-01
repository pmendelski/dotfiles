#!/usr/bin/env bash

# Processes listening on TCP ports
# Usage: net-ps [-q|-k] [port]  (-q: PIDs only, -k: kill whatever listens on the port)
net-ps() {
  local mode="" port="" pids="" arg
  for arg in "$@"; do
    case "$arg" in
      -q|-k)
        [ -n "$mode" ] && [ "$mode" != "$arg" ] && { echo >&2 "net-ps: use either -q or -k"; return 2; }
        mode="$arg"
        ;;
      ""|*[!0-9]*) echo >&2 "Usage: net-ps [-q|-k] [port]"; return 2 ;;
      *)
        [ -n "$port" ] && { echo >&2 "net-ps: expected a single port"; return 2; }
        port="$arg"
        ;;
    esac
  done
  if ! command -v lsof >/dev/null 2>&1; then
    echo >&2 "net-ps needs lsof"
    return 127
  fi
  case "$mode" in
    "") lsof -nP -iTCP"${port:+:$port}" -sTCP:LISTEN; return ;;
    -q) lsof -nP -iTCP"${port:+:$port}" -sTCP:LISTEN -t; return ;;
  esac

  if [ -z "$port" ]; then
    echo >&2 "net-ps: -k needs a port"
    return 2
  fi
  pids="$(net-ps -q "$port")"
  if [ -z "$pids" ]; then
    echo >&2 "Nothing is listening on port $port"
    return 1
  fi
  # TERM first, KILL whatever still listens after ~2s
  echo "$pids" | xargs kill || return
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pids="$(net-ps -q "$port")"
    [ -z "$pids" ] && return 0
    sleep 0.2
  done
  echo >&2 "Still listening after TERM, sending KILL"
  echo "$pids" | xargs kill -9
}

net-ip-public() {
  dig +short myip.opendns.com @resolver1.opendns.com
}

# macOS and the BSDs: ifconfig/route instead of iproute2 and /sys
_net_bsd() {
  case "$OSTYPE" in
    darwin* | *bsd* | dragonfly*) return 0 ;;
    *) return 1 ;;
  esac
}

if _net_bsd; then
  net-mac() {
    local -r iface=$(net-iface)
    ifconfig "$iface" | grep ether | sed 's|\tether ||'
  }

  net-iface() {
    route get 0.0.0.0 2>/dev/null | grep 'interface' | sed 's| *interface: ||'
  }

  net-ip() {
    local -r iface=$(net-iface)
    ifconfig "$iface" | grep 'inet ' | sed -nE 's|^.*inet ([^ ]+) .*$|\1|p'
  }

  net-ip6() {
    local -r iface=$(net-iface)
    ifconfig "$iface" | grep inet6 | sed -nE 's|^.*inet6 ([^ %]+).*$|\1|p'
  }

  net-dns() {
    dig google.com | grep SERVER | sed -nE 's|^.*\(([^(]+)\)$|\1|p'
  }
else
  net-ip() {
    local -r iface="$(net-iface)"
    ip addr show "$iface" | grep "inet " | cut -d '/' -f1 | cut -d ' ' -f6
  }

  net-ip6() {
    local -r iface="$(net-iface)"
    ip addr show "$iface" | grep "inet6 " | cut -d '/' -f1 | cut -d ' ' -f6
  }

  net-mac() {
    local -r iface="$(net-iface)"
    cat "/sys/class/net/$iface/address"
  }

  net-iface() {
    ip route get 1.1.1.1 | grep -Po '(?<=dev\s)\w+' | cut -f1 -d ' '
  }

  net-dns() {
    local -r iface="$(net-iface)"
    if hash nmcli 2>/dev/null; then
      nmcli dev show "$iface" | grep DNS | sed -nE 's|^[^\ ]+\ +(.+)|\1|p'
    else
      systemd-resolve eno1 --status | grep 'DNS Servers: ' | sed -nE 's|^.+\: (.+)$|\1|p'
    fi
  }
fi

_net_row() {
  if [ -n "$2" ]; then printf '%12s: %s\n' "$1" "$2"; fi
}

# Hardware kind of an interface: Wi-Fi, Ethernet, VPN, or the macOS hardware port name
_net_iface_type() {
  case "$1" in
    utun*|tun*|wg*|tailscale*|ppp*|ipsec*) echo "VPN"; return ;;
  esac
  if [[ "$OSTYPE" == darwin* ]]; then
    networksetup -listallhardwareports 2>/dev/null | awk -v dev="$1" '
      /^Hardware Port:/ { sub(/^Hardware Port: /, ""); port = $0 }
      /^Device:/ && $2 == dev { print port; exit }'
  elif _net_bsd; then
    ifconfig "$1" 2>/dev/null | awk '
      /media: IEEE 802\.11/ { t = "Wi-Fi"; exit }
      /media: Ethernet/     { t = "Ethernet"; exit }
      END                   { print t ? t : "Virtual" }'
  elif [ -d "/sys/class/net/$1/wireless" ]; then
    echo "Wi-Fi"
  elif [ -e "/sys/class/net/$1/device" ]; then
    echo "Ethernet"
  else
    echo "Virtual"
  fi
}

# Network address of an interface in CIDR notation (e.g. 192.168.0.0/24)
_net_cidr() {
  if _net_bsd; then
    # netmask is hex (0xffffff00); BSD awk has no bitwise ops, so mask octets arithmetically
    ifconfig "$1" | awk '/inet / {
      split($2, o, "."); h = tolower(substr($4, 3)); x = "0123456789abcdef"; bits = 0; net = ""
      for (i = 1; i <= 4; i++) {
        m = (index(x, substr(h, 2 * i - 1, 1)) - 1) * 16 + index(x, substr(h, 2 * i, 1)) - 1
        blk = 256 - m; net = net (i > 1 ? "." : "") (o[i] - o[i] % blk); bits += 8
        while (blk > 1) { blk /= 2; bits-- }
      }
      print net "/" bits; exit
    }'
  else
    ip -4 route show dev "$1" proto kernel scope link 2>/dev/null | awk '{ print $1; exit }'
  fi
}

_net_gateway() {
  if _net_bsd; then
    route -n get default 2>/dev/null | awk '/gateway:/ { print $2 }'
  else
    ip route show default 2>/dev/null | awk '{ print $3; exit }'
  fi
}

# Link details: "ssid|signal|noise|channel|phy|rate" for Wi-Fi, a speed string for wired
_net_link() {
  local -r iface="$1" type="$2"
  if [ "$type" = "Wi-Fi" ]; then
    if [[ "$OSTYPE" == darwin* ]]; then
      system_profiler SPAirPortDataType -detailLevel basic 2>/dev/null | awk '
        function val(s) { s = $0; sub(/^[^:]*: /, "", s); return s }
        /Current Network Information:/ { if (seen) exit; seen = 1; getline; ssid = $0; gsub(/^ +|:$/, "", ssid); next }
        seen && /PHY Mode:/        { phy = val() }
        seen && /Channel:/         { ch = val() }
        seen && /Signal \/ Noise:/ { split(val(), sn, " "); sig = sn[1]; noise = sn[4] }
        seen && /Transmit Rate:/   { rate = val() " Mbps" }
        END { print ssid "|" sig "|" noise "|" ch "|" phy "|" rate }'
    elif _net_bsd; then
      # "ssid NAME channel 36 (5180 MHz 11a ht/40+) bssid ..."; no signal without root
      ifconfig "$iface" 2>/dev/null | awk '
        $1 == "ssid" {
          for (i = 2; i <= NF && $i != "channel"; i++) ssid = ssid (i > 2 ? " " : "") $i
          f = $(i + 2); sub(/^\(/, "", f); ch = $(i + 1) " (" f " MHz)"
          print ssid "|||" ch "||"; exit
        }'
    elif command -v iw >/dev/null 2>&1; then
      iw dev "$iface" link 2>/dev/null | awk '
        function val(s) { s = $0; sub(/^[^:]*: /, "", s); return s }
        /SSID:/       { ssid = val() }
        /freq:/       { ch = int(val()) " MHz" }
        /signal:/     { sig = $2 }
        /tx bitrate:/ { rate = $3 " " $4 }
        END { print ssid "|" sig "||" ch "||" rate }'
    else
      awk -v i="$iface:" '$1 == i { print "|" int($4) "||||" }' /proc/net/wireless 2>/dev/null
    fi
  elif _net_bsd; then
    ifconfig "$iface" | sed -nE 's/.*media: [^(]*\((.*)\).*/\1/p'
  elif [ -r "/sys/class/net/$iface/speed" ]; then
    echo "$(cat "/sys/class/net/$iface/speed" 2>/dev/null) Mbps $(cat "/sys/class/net/$iface/duplex" 2>/dev/null) duplex"
  fi
}

# VPN-like interfaces with an IPv4 address, comma separated
_net_vpn() {
  if _net_bsd; then
    ifconfig | awk '/^[a-z]/ { i = $1; sub(/:$/, "", i) } /inet / && i ~ /^(utun|tun|ppp|ipsec|wg)/ { print i " " $2 }'
  else
    ip -o -4 addr show 2>/dev/null | awk '$2 ~ /^(tun|wg|tailscale|ppp|ipsec)/ { split($4, a, "/"); print $2 " " a[1] }'
  fi | awk '{ s = s (NR > 1 ? ", " : "") $1 " (" $2 ")" } END { print s }'
}

# Ping a host, print "loss avg jitter" (jitter empty when ping reports no stddev, e.g. busybox)
_net_ping() {
  local -r host="$1" count="${2:-10}"
  local out
  out="$(ping -c "$count" -i 0.2 "$host" 2>/dev/null)"
  # Some pings reject fractional intervals: retry with defaults
  [[ "$out" == *"packet loss"* ]] || out="$(ping -c "$count" "$host" 2>/dev/null)"
  printf '%s\n' "$out" | awk '
    /packet loss/ { for (i = 1; i <= NF; i++) if ($i ~ /%,?$/) { loss = $i; gsub(/[%,]/, "", loss) } }
    /min\/avg/    { split($0, p, "= "); split(p[2], v, "/"); avg = v[2]; if (v[4] ~ /^[0-9.]/) jit = v[4] + 0 }
    END { if (loss != "") print loss, avg, jit }'
}

_net_ping_fmt() {
  awk -v l="$1" -v a="$2" -v j="$3" 'BEGIN {
    if (l == "" || a == "") { print "no reply"; exit }
    printf "%.1f ms", a; if (j != "") printf ", jitter %.1f ms", j; printf ", loss %g%%\n", l
  }'
}

# Rate connection from internet loss/latency/jitter
_net_quality() {
  awk -v l="$1" -v a="$2" -v j="${3:-0}" 'BEGIN {
    if (l == "" || a == "" || l >= 50)   q = "Offline"
    else if (l == 0 && a < 30 && j < 5)  q = "Excellent"
    else if (l < 1 && a < 60 && j < 15)  q = "Good"
    else if (l < 3 && a < 120 && j < 30) q = "Fair"
    else                                 q = "Poor"
    print q
  }'
}

_net_speedtest() {
  local down up
  if command -v networkQuality >/dev/null 2>&1; then
    networkQuality
  elif command -v curl >/dev/null 2>&1; then
    down="$(curl -sS --max-time 30 -o /dev/null -w '%{speed_download}' 'https://speed.cloudflare.com/__down?bytes=50000000')"
    up="$(head -c 20000000 /dev/zero | curl -sS --max-time 30 -o /dev/null -w '%{speed_upload}' --data-binary @- 'https://speed.cloudflare.com/__up')"
    awk -v d="$down" -v u="$up" 'BEGIN { printf "%12s: %.1f Mbps\n%12s: %.1f Mbps\n", "Download", d * 8 / 1e6, "Upload", u * 8 / 1e6 }'
  else
    echo >&2 "Speed test needs networkQuality or curl"
  fi
}

# Network overview: interface, addressing, public IP, latency and quality.
# Usage: net-stat [-a] [-s]  (-a: resolver config and open ports, -s: speed test ~20s)
net-stat() {
  local iface type link ssid sig noise ch phy rate gw dns dns_ms pub ip6 loss avg jit opt all speed
  for opt in "$@"; do
    case "$opt" in
      -a) all=1 ;;
      -s) speed=1 ;;
      *)  echo >&2 "Usage: net-stat [-a] [-s]"; return 1 ;;
    esac
  done
  iface="$(net-iface)"
  if [ -z "$iface" ]; then
    echo >&2 "No network: no default route"
    return 1
  fi
  type="$(_net_iface_type "$iface")"
  link="$(_net_link "$iface" "$type")"
  gw="$(_net_gateway)"

  echo ">> Local"
  _net_row "Hostname" "$(hostname)"
  case "$type" in
    Wi-Fi|VPN|Ethernet|Virtual) _net_row "Interface" "$iface ($type)" ;;
    *)                  _net_row "Interface" "$iface (Ethernet: $type)" ;;
  esac
  if [ "$type" = "Wi-Fi" ]; then
    IFS='|' read -r ssid sig noise ch phy rate <<<"$link"
    _net_row "SSID" "$ssid"
    if [ -n "$sig" ]; then
      _net_row "Signal" "$(awk -v s="$sig" -v n="$noise" 'BEGIN {
        q = s >= -50 ? "excellent" : s >= -60 ? "good" : s >= -70 ? "fair" : "weak"
        printf "%d dBm (%s", s, q; if (n != "") printf ", SNR %d dB", s - n; print ")"
      }')"
    fi
    _net_row "Channel" "$ch${phy:+ $phy}"
    _net_row "Link rate" "$rate"
  else
    _net_row "Link" "$link"
  fi
  _net_row "Local IP" "$(net-ip | head -n1)"
  _net_row "Network" "$(_net_cidr "$iface")"
  _net_row "Gateway" "$gw"
  _net_row "MAC" "$(net-mac 2>/dev/null)"
  dns="$(net-dns 2>/dev/null)"
  [ -z "$dns" ] && dns="$(awk '/^nameserver/ { print $2 }' /etc/resolv.conf 2>/dev/null)"
  if command -v dig >/dev/null 2>&1; then
    dns_ms="$(dig example.com 2>/dev/null | awk '/Query time/ { print $4 }')"
  fi
  _net_row "DNS" "$(echo "$dns" | awk 'NF { s = s (s ? ", " : "") $1 } END { print s }')${dns_ms:+ (lookup ${dns_ms} ms)}"
  _net_row "VPN" "$(_net_vpn)"

  echo ">> Internet"
  if command -v curl >/dev/null 2>&1; then
    pub="$(curl -fsS --max-time 4 https://ipinfo.io/json 2>/dev/null | awk -F'"' '
      /"(ip|city|country|org)":/ { v[$2] = $4 }
      END { if (v["ip"] != "") printf "%12s: %s\n%12s: %s, %s\n%12s: %s\n", "Public IP", v["ip"], "Location", v["city"], v["country"], "ISP", v["org"] }')"
    ip6="$(curl -6 -fsS --max-time 3 https://api6.ipify.org 2>/dev/null)"
  fi
  if [ -n "$pub" ]; then echo "$pub"; else _net_row "Public IP" "$(net-ip-public 2>/dev/null)"; fi
  _net_row "Public IP6" "${ip6:-none}"

  echo ">> Quality"
  if [ -n "$gw" ]; then
    read -r loss avg jit <<<"$(_net_ping "$gw" 10)"
    _net_row "Gateway" "$(_net_ping_fmt "$loss" "$avg" "$jit")"
  fi
  read -r loss avg jit <<<"$(_net_ping 1.1.1.1 10)"
  _net_row "Internet" "$(_net_ping_fmt "$loss" "$avg" "$jit") (1.1.1.1)"
  _net_row "Rating" "$(_net_quality "$loss" "$avg" "$jit")"

  if [ -n "$all" ]; then
    echo ">> Resolver (/etc/resolv.conf)"
    grep -v -e '^#' -e '^$' /etc/resolv.conf
    if command -v systemd-resolve >/dev/null 2>&1; then
      echo ">> DNS from systemd-resolve"
      systemd-resolve "$iface" --status | grep -A 3 'DNS Servers: '
    fi
    echo ">> Open ports"
    net-ps
  fi

  if [ -n "$speed" ]; then
    echo ">> Speed"
    _net_speedtest
  fi
}
