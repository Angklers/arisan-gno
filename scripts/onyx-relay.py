#!/usr/bin/env python3
"""CONNECT relay for gnokey -> Onyx testnet RPC on this VM.

Why this exists: gnokey's Tendermint RPC client uses a custom
http.Transport whose DialContext does a raw net.Dial and never honours
proxy env vars. This VM only reaches the internet through the egress
proxy (HTTPS_PROXY), and direct TCP to the RPC host is intercepted
(gnokey fails with "tls: first record does not look like a TLS
handshake"). The relay accepts gnokey's TLS connection on localhost and
forwards the raw bytes through the egress proxy via HTTP CONNECT, so
the TLS handshake terminates end-to-end at the real RPC server
(certificate verification still works: point gnokey at
https://rpc.onyx.testnets.gno.land:<LISTEN_PORT> with an /etc/hosts
entry mapping that name to 127.0.0.1).

The relay never terminates TLS itself and never sees plaintext: it only
splices bytes. Proxy credentials come from the HTTPS_PROXY env var.

Usage:
  onyx-relay.py [listen_port] [target_host:port]
Defaults: 18443, rpc.onyx.testnets.gno.land:443
"""
import base64
import os
import select
import socket
import sys
import threading
import urllib.parse

LISTEN_PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 18443
TARGET = sys.argv[2] if len(sys.argv) > 2 else "rpc.onyx.testnets.gno.land:443"


def proxy_connect(target):
    proxy_url = os.environ.get("HTTPS_PROXY") or os.environ.get("https_proxy")
    if not proxy_url:
        raise RuntimeError("HTTPS_PROXY not set")
    u = urllib.parse.urlparse(proxy_url)
    sock = socket.create_connection((u.hostname, u.port or 3128), timeout=20)
    headers = [f"CONNECT {target} HTTP/1.1", f"Host: {target}"]
    if u.username:
        creds = base64.b64encode(
            f"{urllib.parse.unquote(u.username)}:{urllib.parse.unquote(u.password or '')}".encode()
        ).decode()
        headers.append(f"Proxy-Authorization: Basic {creds}")
    headers.append("Proxy-Connection: keep-alive")
    sock.sendall(("\r\n".join(headers) + "\r\n\r\n").encode())
    resp = b""
    while b"\r\n\r\n" not in resp:
        chunk = sock.recv(4096)
        if not chunk:
            raise RuntimeError("proxy closed connection during CONNECT")
        resp += chunk
    status = resp.split(b"\r\n", 1)[0].decode(errors="replace")
    if " 200 " not in status:
        raise RuntimeError(f"CONNECT rejected: {status}")
    return sock


def splice(a, b):
    try:
        while True:
            r, _, _ = select.select([a, b], [], [], 300)
            if not r:
                break
            for s in r:
                data = s.recv(65536)
                if not data:
                    return
                (b if s is a else a).sendall(data)
    except OSError:
        pass
    finally:
        for s in (a, b):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            s.close()


def handle(client):
    try:
        upstream = proxy_connect(TARGET)
    except Exception as e:
        print(f"relay: CONNECT failed: {e}", flush=True)
        client.close()
        return
    splice(client, upstream)


def main():
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind(("127.0.0.1", LISTEN_PORT))
    srv.listen(32)
    print(f"relay: listening on 127.0.0.1:{LISTEN_PORT} -> {TARGET} via egress proxy", flush=True)
    while True:
        client, _ = srv.accept()
        threading.Thread(target=handle, args=(client,), daemon=True).start()


if __name__ == "__main__":
    main()
