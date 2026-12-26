import asyncio
import importlib.util
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

spec = importlib.util.spec_from_file_location("tunnel_relay", Path(__file__).parents[1] / "scripts/tailnet/tunnel_relay.py")
relay = importlib.util.module_from_spec(spec)
spec.loader.exec_module(relay)


class TunnelRelayChecks(unittest.TestCase):
    def test_backoff_starts_after_the_first_failure_and_is_capped(self):
        self.assertEqual([relay.backoff(n) for n in range(1, 8)], [0, 1, 2, 4, 8, 15, 15])
        self.assertEqual(relay.backoff(10_000), 15)

    def test_a_refusing_port_is_logged_once_per_state(self):
        async def run():
            # The relay listens on 127.0.0.1 and the "phone" is ::1, so one port number serves both.
            probe = await asyncio.start_server(lambda r, w: w.close(), "::1", 0)
            port = probe.sockets[0].getsockname()[1]
            probe.close()
            await probe.wait_closed()
            subject = relay.Relay("127.0.0.1", "::1")
            await subject.open(port)

            async def connect():
                reader, writer = await asyncio.open_connection("127.0.0.1", port)
                writer.write_eof()
                await reader.read()
                writer.close()

            await connect()
            await connect()
            phone = await asyncio.start_server(lambda r, w: w.close(), "::1", port)
            await connect()
            await connect()
            phone.close()
            subject.servers[port].close()

        lines = []
        with mock.patch.object(relay, "log", lines.append), mock.patch.object(relay, "MAX_BACKOFF", 0):
            asyncio.run(run())
        self.assertEqual(len(lines), 2, lines)
        self.assertIn("unreachable", lines[0])
        self.assertIn("connected", lines[1])

    def test_a_large_log_is_emptied(self):
        with tempfile.TemporaryFile() as log:
            log.write(b"x" * (relay.LOG_CAP + 1))
            log.flush()
            relay.cap_log(log.fileno())
            self.assertEqual(os.fstat(log.fileno()).st_size, 0)


if __name__ == "__main__":
    unittest.main()
