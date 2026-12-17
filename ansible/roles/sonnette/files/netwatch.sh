#!/bin/sh
# Bounce wifi after 3 and 6 failed minutes, reboot after 10.
# Comitup only runs as the fallback hotspot (no wifi in range): leave the radio to it.
f=/run/netwatch.fails
systemctl is-active -q comitup && { rm -f "$f"; exit 0; }
gw=$(ip -4 route show default | awk '{print $3; exit}')
if { [ -n "$gw" ] && ping -c1 -W3 "$gw" >/dev/null; } || ping -c1 -W3 1.1.1.1 >/dev/null; then
  rm -f "$f"; exit 0
fi
n=$(( $(cat "$f" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$f"
echo "network down for $n min"
case "$n" in
  3|6) nmcli radio wifi off; sleep 2; nmcli radio wifi on ;;
  10) systemctl reboot ;;
esac
