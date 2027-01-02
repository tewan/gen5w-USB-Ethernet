"""The phone for test/tunnel.sh: Android Auto's port, which only stays open, and YAWL AA Tunnel's, behind which DNS answers."""
import socket, struct, threading


def server(port):
    s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", port)); s.listen(5)
    return s


def checksum(b):
    n = sum(struct.unpack("!%dH" % (len(b) // 2), b))
    n = (n & 0xffff) + (n >> 16)
    return ~((n & 0xffff) + (n >> 16)) & 0xffff


def exactly(c, n):
    b = b""
    while len(b) < n:
        more = c.recv(n - len(b))
        if not more:
            raise EOFError
        b += more
    return b


def android_auto():
    s, kept = server(5277), []
    while True:
        kept.append(s.accept()[0])


def link(c):
    try:
        if exactly(c, 8) != b"YAWLAA01":
            return
        c.sendall(b"YAWLAA01" + b"\0\0\0\1")
        while True:
            head = exactly(c, 20)
            p = head + exactly(c, struct.unpack("!H", head[2:4])[0] - 20)
            if p[9] == 253:   # the car's heartbeat
                c.sendall(p)
            elif p[9] == 17 and p[22:24] == b"\0\x35":
                q = p[28:]
                a = q[:2] + b"\x81\x80" + q[4:6] + b"\0\1" + q[8:] + b"\xc0\x0c\0\1\0\1\0\0\0\x3c\0\4\xcb\0\x71\x09"
                u = p[22:24] + p[20:22] + struct.pack("!HH", 8 + len(a), 0) + a
                h = b"\x45\0" + struct.pack("!HHHBBH", 20 + len(u), 0, 0, 64, 17, 0) + p[16:20] + p[12:16]
                c.sendall(h[:10] + struct.pack("!H", checksum(h)) + h[12:] + u)
    except (EOFError, OSError):
        pass
    finally:
        c.close()


threading.Thread(target=android_auto, daemon=True).start()
s = server(39831)
while True:
    threading.Thread(target=link, args=(s.accept()[0],), daemon=True).start()
