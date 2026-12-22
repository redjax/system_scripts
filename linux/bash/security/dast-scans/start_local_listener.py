"""Runs a local webserver that prints incoming request headers.

Helps to verify that scanners are sending the X-Scan-Bypass token.
"""

from __future__ import annotations

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
import sys

HEADER = "x-scan-bypass"


class QuietServer(ThreadingHTTPServer):
    """Use a threaded server to prevent crashes on mass requests from a scanner."""

    daemon_threads = True
    request_queue_size = 128

    def handle_error(self, request, client_address):
        pass


def mask(value: str) -> str:
    if len(value) <= 4:
        return "*" * len(value)

    return f"{'*' * (len(value) - 4)}{value[-4:]} (len={len(value)})"


def diff_hint(received: str, expected: str) -> str:
    index = next(
        (i for i, (a, b) in enumerate(zip(received, expected)) if a != b),
        min(len(received), len(expected)),
    )

    return (
        f"first difference at index {index}; "
        f"received len={len(received)}, expected len={len(expected)}"
    )


def port_number(value: str) -> int:
    port = int(value)

    if not 1 <= port <= 65535:
        raise argparse.ArgumentTypeError("port must be between 1 and 65535")
    return port


def make_handler(show_token: bool, expected: str | None):
    class Handler(BaseHTTPRequestHandler):
        def _handle(self):
            value = self.headers.get(HEADER)

            if value is None:
                status = "MISSING"
                shown = ""
            else:
                status = "OK"

                if expected is not None:
                    if value == expected:
                        status = "OK (matches env token)"
                    else:
                        status = f"PRESENT (differs from env token: {diff_hint(value, expected)})"

                shown = value if show_token else mask(value)

            print(
                f"{self.command} {self.path} {HEADER}: {status} {shown}".rstrip(),
                flush=True,
            )

            body = b"ok"

            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()

            if self.command != "HEAD":
                self.wfile.write(body)

        do_GET = do_POST = do_PUT = do_DELETE = do_HEAD = do_OPTIONS = _handle

        def log_message(self, *args):
            pass

    return Handler


def main():
    parser = argparse.ArgumentParser(description=__doc__)

    parser.add_argument(
        "-H",
        "--host",
        default="0.0.0.0",
        help="address to bind to, e.g. 0.0.0.0 or 192.168.1.12 (default: 0.0.0.0)",
    )

    parser.add_argument(
        "-p",
        "--port",
        type=port_number,
        default=8000,
        help="port to listen on (default: 8000)",
    )

    parser.add_argument(
        "--show-token",
        action="store_true",
        help="print the full header value instead of a masked one",
    )

    args = parser.parse_args()

    expected = os.environ.get("SCAN_BYPASS_TOKEN") or None

    try:
        server = QuietServer(
            (args.host, args.port), make_handler(args.show_token, expected)
        )
    except OSError as exc:
        raise SystemExit(f"Could not bind to {args.host}:{args.port}: {exc}")

    print(f"Listening on {args.host}:{args.port} (Ctrl-C to stop)", flush=True)

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopped.")
    finally:
        server.server_close()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\nCancelled by user (Ctrl+C).")
        sys.exit(130)
