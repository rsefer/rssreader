#!/usr/bin/env python3
"""tunnel_relay.py: carry Xcode's connections to an iPhone across the tailnet.

remotepairingd connects to the address the phone advertises (here, this Mac's
LAN address, see advertise.c), first on the pairing port, then on a tunnel
port the phone opens for each connection. Many iPhones hand those out one after
another (64250, 64251, ...), so this keeps listeners open on the next WINDOW
ports after the last one it saw in remotepairingd's log, and moves the window
on as new ones appear. Each connection is forwarded byte for byte to the same
port on the phone's tailnet address; the tunnel itself stays end-to-end TLS.

If the phone's counter has run past the window (after a long time away, say),
the first attempt fails, the log shows the new port, the window moves, and the
next attempt connects. install_iphone.sh retries once for that reason.

A port the phone refuses is retried by remotepairingd without pause, so after
the first failure each further one is answered more slowly, and only changes
of state are logged.

    tunnel_relay.py   # settings from $IPHONE_TAILNET_CONF or ~/.config/iphone-tailnet/device.env
"""

import asyncio
import os
import re
import shlex
import stat
import subprocess
import sys
from pathlib import Path

CONF = Path(os.environ.get("IPHONE_TAILNET_CONF", Path.home() / ".config/iphone-tailnet/device.env"))
STATE = CONF.with_name("last-tunnel-port")
WINDOW = 160
LOW, HIGH = 49152, 65535          # the phone's dynamic port range: the counter wraps from HIGH to LOW
MAX_BACKOFF = 15                  # seconds; short enough for an install that is waiting on the phone
LOG_CAP = 1_000_000               # bytes


def cap_log(fd=1):
    """Empty the log once it is too big. launchd writes it, so this truncates the open file in place."""
    info = os.fstat(fd)
    if stat.S_ISREG(info.st_mode) and info.st_size > LOG_CAP:
        os.ftruncate(fd, 0)
        os.lseek(fd, 0, os.SEEK_SET)


def log(message):
    cap_log()
    print(message, flush=True)


def backoff(failures):
    """How long to sit on a connection that could not be carried: not at all the first time, then 1, 2, 4... seconds."""
    return 0 if failures <= 1 else min(2 ** min(failures - 2, 10), MAX_BACKOFF)


def settings():
    env = {}
    for line in CONF.read_text().splitlines():
        line = line.strip()
        if line and not line.startswith("#") and "=" in line:
            k, v = line.split("=", 1)
            parts = shlex.split(v, comments=True)
            env[k.strip()] = parts[0] if parts else ""
    return env


def default_interface():
    out = subprocess.run(["/sbin/route", "-n", "get", "default"], capture_output=True, text=True).stdout
    m = re.search(r"interface:\s*(\S+)", out)
    if m and m.group(1).startswith("en"):
        return m.group(1)
    return "en0"


def bind_address(env):
    ip = (os.environ.get("BIND_IP") or env.get("BIND_IP") or "").strip()
    if ip:
        return ip
    iface = (os.environ.get("BIND_IF") or env.get("BIND_IF") or "").strip() or default_interface()
    out = subprocess.run(["/sbin/ifconfig", iface], capture_output=True, text=True).stdout
    m = re.search(r"inet (\d+\.\d+\.\d+\.\d+)", out)
    if not m:
        sys.exit(f"{iface} has no IPv4 address")
    return m.group(1)


def after(port, n):
    """The n ports after `port`, wrapping as the phone does."""
    span = HIGH - LOW + 1
    return [LOW + (port - LOW + i) % span for i in range(1, n + 1)]


class Relay:
    def __init__(self, local, phone):
        self.local, self.phone = local, phone
        self.servers = {}          # port -> asyncio.Server
        self.failures = {}         # port -> failures in a row
        self.unlistenable = set()  # ports already reported as in use

    async def pipe(self, reader, writer):
        try:
            while data := await reader.read(65536):
                writer.write(data)
                await writer.drain()
        except (ConnectionError, OSError):
            pass
        finally:
            try:
                writer.close()
            except Exception:
                pass

    def handler(self, port):
        async def handle(r1, w1):
            try:
                r2, w2 = await asyncio.wait_for(asyncio.open_connection(self.phone, port), 15)
            except (OSError, asyncio.TimeoutError) as e:
                failures = self.failures.get(port, 0) + 1
                self.failures[port] = failures
                if failures == 1:
                    log(f"port {port}: phone unreachable ({e})")
                await asyncio.sleep(backoff(failures))
                w1.close()
                return
            if self.failures.get(port) != 0:
                log(f"port {port}: connected")
            self.failures[port] = 0
            await asyncio.gather(self.pipe(r1, w2), self.pipe(r2, w1))
        return handle

    async def open(self, port):
        if port in self.servers:
            return
        try:
            self.servers[port] = await asyncio.start_server(self.handler(port), self.local, port, reuse_address=True)
        except OSError as e:          # in use on this Mac: skip it
            if port not in self.unlistenable:
                self.unlistenable.add(port)
                log(f"port {port}: can't listen ({e.strerror})")

    async def keep(self, ports):
        """Listen on exactly `ports` (plus any connection still open on an old one)."""
        want = set(ports)
        for port in list(self.servers):
            if port not in want:
                self.servers.pop(port).close()
        for port in ports:
            await self.open(port)


async def follow_log(relay, fixed, start):
    await relay.keep(fixed + [start] + after(start, WINDOW))
    log(f"listening on {relay.local}: {', '.join(map(str, fixed))} and {start}+{WINDOW}")
    proc = await asyncio.create_subprocess_exec(
        "/usr/bin/log", "stream", "--style", "compact", "--predicate",
        'process == "remotepairingd" AND eventMessage CONTAINS "Got tunnel endpoint"',
        stdout=asyncio.subprocess.PIPE)
    seen = re.compile(r"Got tunnel endpoint: '[^']*:(\d+)'")
    last = None
    async for line in proc.stdout:
        m = seen.search(line.decode(errors="replace"))
        if m:
            port = int(m.group(1))
            if port != last:
                last = port
                STATE.write_text(str(port))
                log(f"tunnel asked for {port}")
            # keep this one open too: it's the connection being made right now
            await relay.keep(fixed + [port] + after(port, WINDOW))
    sys.exit("log stream ended")


async def main():
    s = settings()
    local = bind_address(s)
    relay = Relay(local, s["PHONE_IP"])
    saved = STATE.read_text().strip() if STATE.exists() else ""
    start = int(saved) if saved else int(s.get("TUNNEL_PORT_GUESS") or 64000)
    await follow_log(relay, [int(s["PAIR_PORT"])], start)


if __name__ == "__main__":
    asyncio.run(main())
