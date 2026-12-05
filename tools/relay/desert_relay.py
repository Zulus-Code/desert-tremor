#!/usr/bin/env python3
"""UDP relay for «Дрожь пустыни» co-op: lets a host behind NAT/CGNAT accept friends without tunnels.

Friends point the game at  RELAY_IP:GAME_PORT  (plain ENet, nothing to install).
The host's game keeps an outbound UDP link to  RELAY_IP:CONTROL_PORT  and authenticates with a key.
Every client address gets a numeric id; its datagrams are wrapped and handed to the host, the host's
replies are unwrapped and sent back. The relay never parses ENet itself.

Control frames (host <-> relay), all integers big-endian:
  host -> relay  b"R" u32 nonce  key-bytes     register / keepalive (every ~1 s)
  relay -> host  b"A" u16 game_port            registered
  relay -> host  b"E" utf-8 reason             rejected (wrong key)
  relay -> host  b"D" u32 client_id payload    datagram from a client
  host -> relay  b"D" u32 client_id payload    datagram to a client
  relay -> host  b"C" u32 client_id            client went idle, drop its socket

Usage:
  python3 desert_relay.py --key SECRET [--game-port 24680] [--control-port 24681] [--bind 0.0.0.0]
Only the standard library is needed (Python 3.9+).
"""

from __future__ import annotations

import argparse
import asyncio
import hmac
import logging
import os
import struct
import time
from dataclasses import dataclass, field

DEFAULT_GAME_PORT = 24680
DEFAULT_CONTROL_PORT = 24681
HOST_TIMEOUT_SEC = 10.0
CLIENT_TIMEOUT_SEC = 20.0
MAX_CLIENTS = 16
MAX_DATAGRAM = 2048
SWEEP_INTERVAL_SEC = 1.0

T_REGISTER = b"R"
T_ACK = b"A"
T_ERROR = b"E"
T_DATA = b"D"
T_CLOSE = b"C"

log = logging.getLogger("desert_relay")


def encode_data(client_id: int, payload: bytes) -> bytes:
    return T_DATA + struct.pack(">I", client_id) + payload


def encode_close(client_id: int) -> bytes:
    return T_CLOSE + struct.pack(">I", client_id)


def encode_ack(game_port: int) -> bytes:
    return T_ACK + struct.pack(">H", game_port)


def encode_error(reason: str) -> bytes:
    return T_ERROR + reason.encode("utf-8")


def encode_register(nonce: int, key: str) -> bytes:
    return T_REGISTER + struct.pack(">I", nonce) + key.encode("utf-8")


def decode_host_frame(frame: bytes):
    """Returns ("register", nonce, key) | ("data", client_id, payload) | None for junk."""
    if len(frame) < 5:
        return None
    kind = frame[:1]
    (num,) = struct.unpack(">I", frame[1:5])
    if kind == T_REGISTER:
        try:
            return ("register", num, frame[5:].decode("utf-8"))
        except UnicodeDecodeError:
            return None
    if kind == T_DATA:
        return ("data", num, frame[5:])
    return None


@dataclass
class Client:
    client_id: int
    addr: tuple
    last_seen: float


@dataclass
class RelayState:
    """Pure relay bookkeeping; the asyncio transports only move bytes in and out of it."""

    key: str
    game_port: int
    host_addr: tuple | None = None
    host_nonce: int | None = None
    host_seen: float = 0.0
    clients_by_addr: dict = field(default_factory=dict)
    clients_by_id: dict = field(default_factory=dict)
    next_id: int = 1

    def on_control(self, frame: bytes, addr: tuple, now: float) -> list:
        """Handles a frame from the host side. Returns [(dest, bytes, to_host: bool)]."""
        msg = decode_host_frame(frame)
        if msg is None:
            return []
        if msg[0] == "register":
            _, nonce, key = msg
            if not hmac.compare_digest(key.encode("utf-8"), self.key.encode("utf-8")):
                log.warning("rejected host %s: wrong key", addr)
                return [(addr, encode_error("неверный ключ relay"), True)]
            if self.host_nonce != nonce or self.host_addr != addr:
                if self.host_nonce != nonce:
                    # A new game session: old clients belong to the previous server.
                    self.clients_by_addr.clear()
                    self.clients_by_id.clear()
                log.info("host registered from %s (nonce %d)", addr, nonce)
            self.host_addr = addr
            self.host_nonce = nonce
            self.host_seen = now
            return [(addr, encode_ack(self.game_port), True)]
        # data
        if addr != self.host_addr:
            return []
        _, client_id, payload = msg
        client = self.clients_by_id.get(client_id)
        if client is None:
            return []
        return [(client.addr, payload, False)]

    def on_game(self, payload: bytes, addr: tuple, now: float) -> list:
        """Handles a datagram from a friend. Returns [(dest, bytes, to_host: bool)]."""
        if self.host_addr is None:
            return []
        client = self.clients_by_addr.get(addr)
        if client is None:
            if len(self.clients_by_addr) >= MAX_CLIENTS:
                return []
            client = Client(self.next_id, addr, now)
            self.next_id = self.next_id % 0xFFFFFFFF + 1
            self.clients_by_addr[addr] = client
            self.clients_by_id[client.client_id] = client
            log.info("client %d from %s", client.client_id, addr)
        client.last_seen = now
        return [(self.host_addr, encode_data(client.client_id, payload), True)]

    def sweep(self, now: float) -> list:
        """Expires idle clients and a silent host. Returns [(dest, bytes, to_host: bool)]."""
        out = []
        for client in list(self.clients_by_addr.values()):
            if now - client.last_seen > CLIENT_TIMEOUT_SEC:
                del self.clients_by_addr[client.addr]
                del self.clients_by_id[client.client_id]
                log.info("client %d idle, dropped", client.client_id)
                if self.host_addr is not None:
                    out.append((self.host_addr, encode_close(client.client_id), True))
        if self.host_addr is not None and now - self.host_seen > HOST_TIMEOUT_SEC:
            log.info("host %s went silent", self.host_addr)
            self.host_addr = None
            self.host_nonce = None
            self.clients_by_addr.clear()
            self.clients_by_id.clear()
        return out


class _Endpoint(asyncio.DatagramProtocol):
    def __init__(self, relay: "Relay", is_control: bool) -> None:
        self.relay = relay
        self.is_control = is_control
        self.transport = None

    def connection_made(self, transport) -> None:
        self.transport = transport

    def datagram_received(self, data: bytes, addr) -> None:
        if len(data) > MAX_DATAGRAM:
            return
        now = time.monotonic()
        state = self.relay.state
        out = state.on_control(data, addr, now) if self.is_control else state.on_game(data, addr, now)
        self.relay.send_all(out)

    def error_received(self, exc: Exception) -> None:
        log.debug("socket error: %s", exc)


class Relay:
    def __init__(self, key: str, bind: str, game_port: int, control_port: int) -> None:
        self.state = RelayState(key=key, game_port=game_port)
        self.bind = bind
        self.game_port = game_port
        self.control_port = control_port
        self.game: _Endpoint | None = None
        self.control: _Endpoint | None = None

    async def start(self) -> None:
        loop = asyncio.get_running_loop()
        _, self.game = await loop.create_datagram_endpoint(
            lambda: _Endpoint(self, False), local_addr=(self.bind, self.game_port)
        )
        _, self.control = await loop.create_datagram_endpoint(
            lambda: _Endpoint(self, True), local_addr=(self.bind, self.control_port)
        )
        log.info("relay up: friends -> UDP %d, host -> UDP %d", self.game_port, self.control_port)

    def send_all(self, out: list) -> None:
        for dest, data, to_host in out:
            ep = self.control if to_host else self.game
            if ep is not None and ep.transport is not None:
                ep.transport.sendto(data, dest)

    async def run_forever(self) -> None:
        await self.start()
        while True:
            await asyncio.sleep(SWEEP_INTERVAL_SEC)
            self.send_all(self.state.sweep(time.monotonic()))


def main() -> None:
    parser = argparse.ArgumentParser(description="UDP relay for Desert Tremor co-op")
    parser.add_argument("--key", default=os.environ.get("DESERT_RELAY_KEY", ""), help="shared key the host must present")
    parser.add_argument("--bind", default="0.0.0.0")
    parser.add_argument("--game-port", type=int, default=DEFAULT_GAME_PORT, help="port friends connect to")
    parser.add_argument("--control-port", type=int, default=DEFAULT_CONTROL_PORT, help="port the host links to")
    parser.add_argument("-v", "--verbose", action="store_true")
    args = parser.parse_args()
    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
    )
    if not args.key:
        parser.error("set --key or DESERT_RELAY_KEY: without it anyone could take over the host slot")
    try:
        asyncio.run(Relay(args.key, args.bind, args.game_port, args.control_port).run_forever())
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
