#!/data/py/bin/python3.11
"""Point the speaker's time sync at Home Assistant.

sntpd has time.google.com built in, so we map that name to the HA host from
/data/speaker.json ("ha_url") in /etc/hosts (-> /tmp/hosts, recreated by init.rc
at every boot), then restart sntpd. Run at boot (start_wifi_bt.sh) and by the
setup portal when the HA address changes.
"""
import ipaddress, json, socket, subprocess, sys, urllib.parse

HOSTS, NAME, DEFAULT = "/etc/hosts", "time.google.com", "homeassistant.local"


def ha_ip():
    try:
        url = json.load(open("/data/speaker.json")).get("ha_url", "")
    except Exception:
        url = ""
    host = urllib.parse.urlparse(url if "://" in url else "http://" + url).hostname or DEFAULT
    try:
        ipaddress.ip_address(host)
        return host
    except ValueError:
        pass
    try:
        return socket.gethostbyname(host)  # e.g. homeassistant.local via DNS
    except OSError:
        return None


def main():
    ip = ha_ip()
    try:
        lines = [l for l in open(HOSTS).read().splitlines() if NAME not in l]
    except OSError:
        lines = ["127.0.0.1 localhost"]
    if ip:
        lines.append("%s %s  # time sync from Home Assistant (ha_time.py)" % (ip, NAME))
    with open(HOSTS, "w") as f:
        f.write("\n".join(lines) + "\n")
    subprocess.run(["stop", "sntpd"])
    subprocess.run(["start", "sntpd"])
    print("time sync ->", ip or "(HA host not resolvable; sntpd uses DNS)")


if __name__ == "__main__":
    sys.exit(main())
