"""What is behind the cable when it has internet: a resolver and something on port 443, at 1.1.1.1 and 8.8.8.8."""
import selectors, socket
s = selectors.DefaultSelector()
for a in ("1.1.1.1", "8.8.8.8"):
    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); u.bind((a, 53)); s.register(u, selectors.EVENT_READ, "dns")
    t = socket.socket(); t.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); t.bind((a, 443)); t.listen(50); s.register(t, selectors.EVENT_READ, "tcp")
while True:
    for k, _ in s.select():
        if k.data == "tcp":
            k.fileobj.accept()[0].close()
        else:
            q, f = k.fileobj.recvfrom(1500)
            if len(q) >= 12:
                k.fileobj.sendto(q[:2] + b"\x81\x80" + q[4:6] + b"\0\1" + q[8:] + b"\xc0\x0c\0\1\0\1\0\0\0\x3c\0\4\xcb\0\x71\x09", f)
