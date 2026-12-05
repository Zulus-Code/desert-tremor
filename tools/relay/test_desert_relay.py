"""Unit tests for the co-op relay: python3 -m unittest discover -s tools/relay"""

import asyncio
import socket
import struct
import unittest

import desert_relay as dr

HOST = ("203.0.113.5", 40000)
FRIEND_A = ("198.51.100.7", 50001)
FRIEND_B = ("198.51.100.8", 50002)


def _state() -> dr.RelayState:
    return dr.RelayState(key="secret", game_port=24680)


def _register(state, nonce=1, key="secret", addr=HOST, now=0.0):
    return state.on_control(dr.encode_register(nonce, key), addr, now)


class RelayStateTest(unittest.TestCase):
    def test_register_with_right_key_is_acked(self):
        st = _state()
        out = _register(st)
        self.assertEqual(out, [(HOST, dr.encode_ack(24680), True)])
        self.assertEqual(st.host_addr, HOST)

    def test_wrong_key_is_rejected_and_not_registered(self):
        st = _state()
        out = _register(st, key="nope")
        self.assertEqual(out[0][1][:1], dr.T_ERROR)
        self.assertIsNone(st.host_addr)

    def test_friend_traffic_dropped_until_host_registers(self):
        st = _state()
        self.assertEqual(st.on_game(b"hello", FRIEND_A, 0.0), [])

    def test_friend_datagrams_are_wrapped_for_host_with_stable_ids(self):
        st = _state()
        _register(st)
        a1 = st.on_game(b"a1", FRIEND_A, 1.0)
        b1 = st.on_game(b"b1", FRIEND_B, 1.0)
        a2 = st.on_game(b"a2", FRIEND_A, 1.5)
        id_a = struct.unpack(">I", a1[0][1][1:5])[0]
        id_b = struct.unpack(">I", b1[0][1][1:5])[0]
        self.assertNotEqual(id_a, id_b)
        self.assertEqual(a2[0], (HOST, dr.encode_data(id_a, b"a2"), True))

    def test_host_replies_reach_the_right_friend(self):
        st = _state()
        _register(st)
        st.on_game(b"x", FRIEND_A, 1.0)
        st.on_game(b"y", FRIEND_B, 1.0)
        id_b = st.clients_by_addr[FRIEND_B].client_id
        out = st.on_control(dr.encode_data(id_b, b"reply"), HOST, 1.2)
        self.assertEqual(out, [(FRIEND_B, b"reply", False)])

    def test_data_from_a_stranger_on_control_port_is_ignored(self):
        st = _state()
        _register(st)
        st.on_game(b"x", FRIEND_A, 1.0)
        cid = st.clients_by_addr[FRIEND_A].client_id
        self.assertEqual(st.on_control(dr.encode_data(cid, b"evil"), FRIEND_B, 1.1), [])

    def test_new_session_nonce_drops_old_clients(self):
        st = _state()
        _register(st, nonce=1)
        st.on_game(b"x", FRIEND_A, 1.0)
        _register(st, nonce=1, now=2.0)
        self.assertIn(FRIEND_A, st.clients_by_addr, "keepalive keeps clients")
        _register(st, nonce=2, now=3.0)
        self.assertEqual(st.clients_by_addr, {}, "a restarted game starts with an empty lobby")

    def test_host_moving_address_with_same_nonce_keeps_clients(self):
        st = _state()
        _register(st, nonce=7)
        st.on_game(b"x", FRIEND_A, 1.0)
        new_addr = ("203.0.113.5", 40111)
        _register(st, nonce=7, addr=new_addr, now=2.0)
        self.assertEqual(st.host_addr, new_addr)
        self.assertIn(FRIEND_A, st.clients_by_addr)

    def test_idle_client_expires_and_host_is_told(self):
        st = _state()
        _register(st)
        st.on_game(b"x", FRIEND_A, 1.0)
        cid = st.clients_by_addr[FRIEND_A].client_id
        _register(st, now=dr.CLIENT_TIMEOUT_SEC)
        out = st.sweep(1.0 + dr.CLIENT_TIMEOUT_SEC + 0.1)
        self.assertEqual(out, [(HOST, dr.encode_close(cid), True)])
        self.assertEqual(st.clients_by_addr, {})

    def test_silent_host_is_forgotten(self):
        st = _state()
        _register(st)
        st.on_game(b"x", FRIEND_A, 1.0)
        st.sweep(dr.HOST_TIMEOUT_SEC + 0.5)
        self.assertIsNone(st.host_addr)
        self.assertEqual(st.on_game(b"y", FRIEND_A, 11.0), [])

    def test_client_cap(self):
        st = _state()
        _register(st)
        for i in range(dr.MAX_CLIENTS):
            self.assertTrue(st.on_game(b"x", ("10.0.0.1", 1000 + i), 1.0))
        self.assertEqual(st.on_game(b"x", ("10.0.0.2", 9), 1.0), [])

    def test_junk_frames_are_ignored(self):
        st = _state()
        self.assertEqual(st.on_control(b"", HOST, 0.0), [])
        self.assertEqual(st.on_control(b"Zxxxxxx", HOST, 0.0), [])
        self.assertEqual(st.on_control(b"R\x00\x00\x00\x01\xff\xfe", HOST, 0.0), [])


class RelaySocketTest(unittest.TestCase):
    """Real UDP round trip on localhost: friend -> relay -> host -> relay -> friend."""

    def test_round_trip(self):
        asyncio.run(self._round_trip())

    async def _round_trip(self):
        game_port = _free_udp_port()
        control_port = _free_udp_port()
        relay = dr.Relay("k", "127.0.0.1", game_port, control_port)
        await relay.start()
        host = _udp_socket()
        friend = _udp_socket()
        loop = asyncio.get_running_loop()
        try:
            host.sendto(dr.encode_register(1, "k"), ("127.0.0.1", control_port))
            ack = await loop.sock_recv(host, 64)
            self.assertEqual(ack, dr.encode_ack(game_port))

            friend.sendto(b"ping", ("127.0.0.1", game_port))
            wrapped = await loop.sock_recv(host, 64)
            self.assertEqual(wrapped[:1], dr.T_DATA)
            cid = struct.unpack(">I", wrapped[1:5])[0]
            self.assertEqual(wrapped[5:], b"ping")

            host.sendto(dr.encode_data(cid, b"pong"), ("127.0.0.1", control_port))
            reply = await loop.sock_recv(friend, 64)
            self.assertEqual(reply, b"pong")
        finally:
            host.close()
            friend.close()
            for ep in (relay.game, relay.control):
                ep.transport.close()


def _udp_socket() -> socket.socket:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    s.setblocking(False)
    return s


def _free_udp_port() -> int:
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


if __name__ == "__main__":
    unittest.main()
