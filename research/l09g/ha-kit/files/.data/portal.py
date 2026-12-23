#!/data/py/bin/python3.11
"""Setup hotspot + captive portal for the L09G (like ESPHome's ap: fallback).

- Watches wlan0. If Wi-Fi has been down for DOWN_SECONDS (after BOOT_GRACE), or the light
  service asks for it (Vol+ & Vol- held 5 s -> /tmp/.portal_request), it starts an OPEN
  hotspot "Speaker-Setup-XXXX" on uap0 (hostapd), hands out addresses (dnsmasq, DHCP only)
  and answers every DNS name with its own IP, so phones show the sign-in page.
- The setup page is always reachable on the speaker's LAN address (http://<speaker IP>/) and,
  while the hotspot is up, on http://192.168.4.1/.
- The page sets Wi-Fi (network + password) and the Home Assistant / MQTT / music server
  settings in /data/speaker.json, /data/.ha_token and /data/.mqtt_cred.
- Saving Wi-Fi closes the hotspot and tries the network (single radio: the hotspot cannot
  stay on another channel). Success -> green flash; failure -> red flash, hotspot returns.
"""
import hashlib, html, json, os, signal, socket, socketserver, subprocess, threading, time, logging
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

AP_IF, AP_IP = "uap0", "192.168.4.1"
WPA_CONF, WPA_CTRL = "/data/wifi/wpa_supplicant.conf", "/data/wifi"
CFG_FILE, TOKEN_FILE, MQTT_FILE = "/data/speaker.json", "/data/.ha_token", "/data/.mqtt_cred"
FLAG, REQUEST, RESULT = "/tmp/.portal_active", "/tmp/.portal_request", "/tmp/.portal_result"
BOOT_GRACE, DOWN_SECONDS, MANUAL_SECONDS, CONNECT_TIMEOUT = 60, 120, 600, 45
HOSTAPD_CONF, DNSMASQ_CONF = "/tmp/portal_hostapd.conf", "/tmp/portal_dnsmasq.conf"

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
log = logging.getLogger("portal")
os.environ["PATH"] = "/system/bin:/bin:/usr/bin:/sbin:/usr/sbin"

state = {"ap": None, "busy": False, "message": "", "scan": [], "since": 0.0, "scanned": 0.0}
lock = threading.Lock()


def run(*cmd, timeout=10):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout
    except Exception as e:
        log.warning("%s failed: %s", cmd[0], e)
        return ""


def wpa(*args, timeout=10):
    return run("wpa_cli", "-p", WPA_CTRL, "-i", "wlan0", *args, timeout=timeout)


def wifi_status():
    st = dict(l.split("=", 1) for l in wpa("status").splitlines() if "=" in l)
    ok = st.get("wpa_state") == "COMPLETED" and bool(st.get("ip_address"))
    return ok, st.get("ssid", ""), st.get("ip_address", "")


def ap_ssid():
    try:
        mac = open("/sys/class/net/wlan0/address").read().strip().replace(":", "")
    except OSError:
        mac = "0000"
    return "Speaker-Setup-" + mac[-4:].upper()


def sta_channel():
    """Channel of the current Wi-Fi link (the hotspot must share it), else None."""
    for line in run("iw", "dev", "wlan0", "link").splitlines():
        line = line.strip()
        if line.startswith("freq:"):
            f = int(line.split()[1])
            return (f - 2407) // 5 if f < 3000 else (f - 5000) // 5
    return None


def flash(result):
    with open(RESULT, "w") as f:
        f.write(result)


# ---------------- Wi-Fi scan + configuration ----------------
def scan():
    wpa("scan")
    time.sleep(4)
    best = {}
    for line in wpa("scan_results").splitlines()[1:]:
        parts = line.split("\t")
        if len(parts) < 5 or not parts[4] or parts[4].startswith("\\x00"):
            continue
        ssid, sig, flags = parts[4], int(parts[2]), parts[3]
        if ssid not in best or sig > best[ssid][0]:
            best[ssid] = (sig, "WPA" in flags or "WEP" in flags)
    nets = sorted(best.items(), key=lambda x: -x[1][0])
    with lock:
        state["scan"] = [(s, sig, sec) for s, (sig, sec) in nets]
        state["scanned"] = time.monotonic()


def parse_networks(text):
    """Split wpa_supplicant.conf into (header lines, [network block text])."""
    header, blocks, cur = [], [], None
    for line in text.splitlines():
        if line.strip().startswith("network={"):
            cur = [line]
        elif cur is not None:
            cur.append(line)
            if line.strip() == "}":
                blocks.append("\n".join(cur)); cur = None
        else:
            header.append(line)
    return header, blocks


def block_ssid(block):
    for line in block.splitlines():
        line = line.strip()
        if line.startswith("ssid="):
            v = line[5:]
            if v.startswith('"'):
                return v.strip('"')
            try:
                return bytes.fromhex(v).decode("utf-8", "replace")
            except ValueError:
                return v
    return None


def write_wifi(ssid, password):
    text = open(WPA_CONF).read()
    header, blocks = parse_networks(text)
    if not any(l.startswith("ctrl_interface=") for l in header):
        header.insert(0, "ctrl_interface=" + WPA_CTRL)  # firmware script expects this line
    blocks = [b for b in blocks if block_ssid(b) != ssid]
    lines = ["network={", "\tssid=" + ssid.encode().hex(), "\tscan_ssid=1", "\tpriority=10"]
    if password:
        psk = hashlib.pbkdf2_hmac("sha1", password.encode(), ssid.encode(), 4096, 32).hex()
        lines += ["\tkey_mgmt=WPA-PSK", "\tpsk=" + psk]
    else:
        lines += ["\tkey_mgmt=NONE"]
    lines.append("}")
    new = "\n".join(header).rstrip() + "\n\n" + "\n".join(lines) + "\n"
    for b in blocks:
        new += "\n" + b + "\n"
    with open(WPA_CONF + ".bak", "w") as f:
        f.write(text)
    tmp = WPA_CONF + ".new"
    with open(tmp, "w") as f:
        f.write(new)
    os.chmod(tmp, os.stat(WPA_CONF).st_mode & 0o777)
    os.rename(tmp, WPA_CONF)
    log.info("wifi config written for %r (old copy: %s.bak)", ssid, WPA_CONF)


def apply_wifi(ssid, password):
    """Runs in a thread after the page has been sent."""
    mode = state["ap"]
    with lock:
        state["busy"] = True
    try:
        write_wifi(ssid, password)
        time.sleep(3)  # let the phone receive the response page
        stop_ap()
        wpa("reconfigure")
        end = time.monotonic() + CONNECT_TIMEOUT
        while time.monotonic() < end:
            ok, cur, ip = wifi_status()
            if ok and cur == ssid:
                log.info("connected to %r, ip %s", ssid, ip)
                flash("ok")
                with lock:
                    state["message"] = ""
                return
            time.sleep(2)
        log.warning("could not connect to %r", ssid)
        flash("fail")
        with lock:
            state["message"] = "Could not connect to “%s”. Check the password and try again." % ssid
        start_ap(mode or "manual")
    finally:
        with lock:
            state["busy"] = False


def load_cfg():
    try:
        return json.load(open(CFG_FILE))
    except Exception:
        return {}


def restart_services(restart_satellite=False):
    """ledd + squeezelite (and optionally the satellite) re-read settings on supervisor restart."""
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            cl = open("/proc/%s/cmdline" % pid, "rb").read().replace(b"\0", b" ")
        except OSError:
            continue
        hit = cl.startswith(b"/data/py/bin/python3.11 /data/ledd.py") or cl.startswith(b"/system/bin/squeezelite ")
        if restart_satellite and b"wyoming_satellite" in cl:
            hit = True
        if hit:
            os.kill(int(pid), signal.SIGTERM)


def apply_settings(form):
    cfg = load_cfg()
    old_name = cfg.get("name", "")
    for key in ("ha_url", "mqtt_host", "music_server", "name"):
        if key in form:
            cfg[key] = form[key].strip()
    if form.get("mqtt_port", "").strip().isdigit():
        cfg["mqtt_port"] = int(form["mqtt_port"])
    with open(CFG_FILE, "w") as f:
        json.dump(cfg, f, indent=2)
    if form.get("ha_token", "").strip():
        with open(TOKEN_FILE, "w") as f:
            f.write(form["ha_token"].strip())
        os.chmod(TOKEN_FILE, 0o600)
    user = form.get("mqtt_user", "").strip()
    pw = form.get("mqtt_pass", "")
    if user or pw:
        try:
            old_user, old_pw = (open(MQTT_FILE).read().split("\n") + ["", ""])[:2]
        except OSError:
            old_user, old_pw = "", ""
        with open(MQTT_FILE, "w") as f:
            f.write("%s\n%s\n" % (user or old_user, pw or old_pw))
        os.chmod(MQTT_FILE, 0o600)
    restart_services(restart_satellite=(cfg.get("name", "") != old_name))
    run("/data/py/bin/python3.11", "/data/ha_time.py", timeout=20)  # time sync follows the HA address
    log.info("settings saved")


# ---------------- DNS: every name -> AP_IP ----------------
class DNSHandler(socketserver.BaseRequestHandler):
    def handle(self):
        data, sock = self.request
        try:
            i, labels = 12, []
            while data[i]:
                labels.append(data[i + 1:i + 1 + data[i]]); i += 1 + data[i]
            qend = i + 5
            qtype = int.from_bytes(data[i + 1:i + 3], "big")
            answer = b""
            if qtype == 1:  # A
                answer = b"\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04" + socket.inet_aton(AP_IP)
            hdr = data[:2] + b"\x81\x80" + b"\x00\x01" + (b"\x00\x01" if answer else b"\x00\x00") + b"\x00\x00\x00\x00"
            sock.sendto(hdr + data[12:qend] + answer, self.client_address)
        except Exception:
            pass


# ---------------- Web page ----------------
CSS = """body{font-family:sans-serif;max-width:30em;margin:1em auto;padding:0 1em;color:#222}
h1{font-size:1.4em}h2{font-size:1.1em;margin-top:1.5em}label{display:block;margin:.6em 0 .2em}
input,select{width:100%;padding:.5em;font-size:1em;box-sizing:border-box}
button{margin-top:1em;padding:.7em 1.2em;font-size:1em}.note{color:#666;font-size:.9em}
.err{background:#fdd;padding:.6em;border-radius:4px}.ok{background:#dfd;padding:.6em;border-radius:4px}
details{margin-top:1.5em}"""


def page_main():
    ok, cur, ip = wifi_status()
    cfg = load_cfg()
    with lock:
        nets, msg = list(state["scan"]), state["message"]
    e = html.escape
    opts = "".join('<option value="%s">%s%s (%d dBm)</option>' % (e(s), e(s), " \U0001F512" if sec else "", sig)
                   for s, sig, sec in nets)
    status = ('<p class="ok">Connected to <b>%s</b> (%s)</p>' % (e(cur), e(ip)) if ok
              else '<p class="note">Not connected to Wi-Fi.</p>')
    err = '<p class="err">%s</p>' % e(msg) if msg else ""
    return """<!DOCTYPE html><html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Speaker setup</title>
<style>%s</style></head><body><h1>Speaker setup</h1>%s%s
<form method="post" action="/save">
<label>Speaker name</label><input name="name" value="%s" placeholder="Living Room Speaker">
<h2>Wi-Fi</h2>
<label>Network</label><select name="ssid_pick"><option value="">— choose —</option>%s</select>
<label>or type a network name</label><input name="ssid_manual" autocomplete="off">
<label>Password</label><input name="password" type="password" autocomplete="off">
<p class="note">Leave both network fields empty to keep the current Wi-Fi.
<a href="/rescan">Scan again</a></p>
<details><summary>Home Assistant &amp; music settings</summary>
<label>Home Assistant URL</label><input name="ha_url" value="%s" placeholder="http://homeassistant.local:8123">
<label>Home Assistant long-lived token</label><input name="ha_token" type="password" placeholder="(unchanged)" autocomplete="off">
<label>MQTT broker</label><input name="mqtt_host" value="%s">
<label>MQTT port</label><input name="mqtt_port" value="%s" inputmode="numeric">
<label>MQTT user</label><input name="mqtt_user" placeholder="(unchanged)" autocomplete="off">
<label>MQTT password</label><input name="mqtt_pass" type="password" placeholder="(unchanged)" autocomplete="off">
<label>Music server (Music Assistant / LMS)</label><input name="music_server" value="%s" placeholder="empty = find automatically">
<p class="note">Empty token / MQTT login fields keep the saved values.</p>
</details>
<button type="submit">Save</button></form>
%s
</body></html>""" % (CSS, status, err, e(cfg.get("name", "")), opts, e(cfg.get("ha_url", "")), e(cfg.get("mqtt_host", "")),
                     e(str(cfg.get("mqtt_port", 1883))), e(cfg.get("music_server", "")), hotspot_form())


def hotspot_form():
    if state["ap"]:
        return ('<form method="post" action="/close"><button type="submit">Close setup hotspot</button></form>'
                '<p class="note">Setup hotspot <b>%s</b> is on.</p>' % html.escape(ap_ssid()))
    return ('<form method="post" action="/open"><button type="submit">Turn on setup hotspot</button></form>'
            '<p class="note">Same as holding Volume+ and Volume− for 5 seconds; closes after 10 minutes.</p>')


def page_msg(title, body):
    return ('<!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" '
            'content="width=device-width,initial-scale=1"><title>%s</title><style>%s</style></head>'
            '<body><h1>%s</h1>%s</body></html>' % (title, CSS, title, body))


class Web(BaseHTTPRequestHandler):
    def log_message(self, fmt, *a):
        pass

    def send(self, code, body, ctype="text/html; charset=utf-8", extra=None):
        b = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(b)))
        self.send_header("Cache-Control", "no-store")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(b)

    def via_hotspot(self):
        return self.connection.getsockname()[0] == AP_IP

    def redirect(self):
        # on the hotspot, send captive-portal probes to the AP address; on the LAN, just "/"
        self.send(302, "", extra={"Location": ("http://%s/" % AP_IP) if self.via_hotspot() else "/"})

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/":
            if time.monotonic() - state["scanned"] > 60:
                threading.Thread(target=scan, daemon=True).start()
            self.send(200, page_main())
        elif path == "/rescan":
            scan()
            self.redirect()
        else:  # Android /generate_204, Apple /hotspot-detect.html, Windows /connecttest.txt, ...
            self.redirect()

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        form = {k: v[0] for k, v in urllib.parse.parse_qs(self.rfile.read(n).decode(), keep_blank_values=True).items()}
        path = self.path.split("?")[0]
        if path == "/close":
            msg = "<p>You can disconnect from this network.</p>" if self.via_hotspot() else '<p><a href="/">Back</a></p>'
            self.send(200, page_msg("Hotspot closing", msg))
            threading.Thread(target=lambda: (time.sleep(2), stop_ap()), daemon=True).start()
            return
        if path == "/open":
            open(REQUEST, "w").close()
            return self.send(200, page_msg("Hotspot starting", '<p>The light bar will pulse purple.</p><p><a href="/">Back</a></p>'))
        if path != "/save":
            return self.redirect()
        ssid = (form.get("ssid_manual") or "").strip() or (form.get("ssid_pick") or "").strip()
        pw = form.get("password", "")
        if pw and not 8 <= len(pw) <= 63:
            with lock:
                state["message"] = "Wi-Fi passwords are 8–63 characters."
            return self.redirect()
        apply_settings(form)
        if not ssid:
            with lock:
                state["message"] = ""
            return self.send(200, page_msg("Saved", '<p class="ok">Settings saved.</p><p><a href="/">Back</a></p>'))
        leaving = "This hotspot will close." if self.via_hotspot() else "It will leave the current network."
        body = ("<p>The speaker is now joining <b>{ssid}</b>. {leaving}</p>"
                "<p>If the light bar flashes <b>green</b>, it worked and the speaker is on that network.</p>"
                "<p>If it flashes <b>red</b>, the password was wrong: the speaker goes back to its previous "
                "network if it can, and the setup hotspot <b>{ap}</b> turns on so you can retry.</p>").format(
                    ssid=html.escape(ssid), leaving=leaving, ap=html.escape(ap_ssid()))
        self.send(200, page_msg("Connecting\u2026", body))
        threading.Thread(target=apply_wifi, args=(ssid, pw), daemon=True).start()


# ---------------- Hotspot ----------------
procs, servers = {}, {}


def start_ap(mode):
    if state["ap"]:
        return
    ch = sta_channel() or 6
    ssid = ap_ssid()
    with open(HOSTAPD_CONF, "w") as f:
        f.write("interface=%s\ndriver=nl80211\nssid=%s\nhw_mode=%s\nchannel=%d\nieee80211n=1\n"
                "auth_algs=1\nignore_broadcast_ssid=0\n" % (AP_IF, ssid, "a" if ch > 14 else "g", ch))
    with open(DNSMASQ_CONF, "w") as f:
        f.write("no-daemon\nuser=root\nport=0\ninterface=%s\nbind-interfaces\n"
                "dhcp-range=192.168.4.10,192.168.4.60,255.255.255.0,1h\n"
                "dhcp-option=option:router,%s\ndhcp-option=option:dns-server,%s\n"
                "dhcp-leasefile=/tmp/portal.leases\n" % (AP_IF, AP_IP, AP_IP))
    run("ifconfig", AP_IF, AP_IP, "netmask", "255.255.255.0", "up")
    procs["hostapd"] = subprocess.Popen(["hostapd", HOSTAPD_CONF], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(2)
    procs["dnsmasq"] = subprocess.Popen(["dnsmasq", "-C", DNSMASQ_CONF], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        socketserver.UDPServer.allow_reuse_address = True
        servers["dns"] = socketserver.ThreadingUDPServer((AP_IP, 53), DNSHandler)
        for s in servers.values():
            threading.Thread(target=s.serve_forever, daemon=True).start()
    except OSError as e:
        log.warning("portal servers failed: %s", e)
    open(FLAG, "w").close()
    with lock:
        state.update(ap=mode, since=time.monotonic())
    log.info("hotspot %r up on channel %d (%s mode)", ssid, ch, mode)
    threading.Thread(target=scan, daemon=True).start()


def stop_ap():
    if not state["ap"]:
        return
    for s in list(servers.values()):
        try:
            s.shutdown(); s.server_close()
        except Exception:
            pass
    servers.clear()
    for p in list(procs.values()):
        p.terminate()
        try:
            p.wait(5)
        except Exception:
            p.kill()
    procs.clear()
    run("ifconfig", AP_IF, "down")
    try:
        os.remove(FLAG)
    except OSError:
        pass
    with lock:
        state["ap"] = None
    log.info("hotspot down")


def main():
    for f in (FLAG, REQUEST):
        try:
            os.remove(f)
        except OSError:
            pass
    ThreadingHTTPServer.allow_reuse_address = True
    web = ThreadingHTTPServer(("0.0.0.0", 80), Web)  # LAN + hotspot
    threading.Thread(target=web.serve_forever, daemon=True).start()
    start = time.monotonic()
    down_since, up_since = None, None
    log.info("portal watchdog started (hotspot name %s)", ap_ssid())
    while True:
        now = time.monotonic()
        ok, _, _ = wifi_status()
        if ok:
            down_since, up_since = None, up_since or now
        else:
            down_since, up_since = down_since or now, None
        if os.path.exists(REQUEST):
            os.remove(REQUEST)
            if not state["ap"] and not state["busy"]:
                start_ap("manual")
        if (not state["ap"] and not state["busy"] and down_since and now - start >= BOOT_GRACE
                and now - down_since >= DOWN_SECONDS):
            start_ap("auto")
        if state["ap"] == "auto" and up_since and now - up_since >= 10 and not state["busy"]:
            stop_ap()  # Wi-Fi came back on its own
        if state["ap"] == "manual" and now - state["since"] >= MANUAL_SECONDS and not state["busy"]:
            stop_ap()
        time.sleep(3)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, lambda *a: (stop_ap(), os._exit(0)))
    main()
