/*
 * A phone that shares its internet (CDC Ethernet), by gadgetfs, for the tests with YAWL USB Tether: the USB side, and
 * behind it a hotspot with DHCP, ARP, ping and DNS. It has internet as long as /tmp/hotspot exists.
 */
#include <arpa/inet.h>
#include <fcntl.h>
#include <linux/types.h>
#include <linux/usb/ch9.h>
#include <linux/usb/gadgetfs.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define EP(a, s) 7, 5, a, 2, (s) & 255, (s) >> 8, 0
#define CONFIG(s) 9, 2, 9 + 9 + 5 + 5 + 13 + 9 + 9 + 14, 0, 2, 1, 0, 0xc0, 250, \
	9, 4, 0, 0, 0, 2, 6, 0, 0, 5, 0x24, 0, 0x10, 1, 5, 0x24, 6, 0, 1, \
	13, 0x24, 15, 4, 0, 0, 0, 0, 0xea, 5, 0, 0, 0, \
	9, 4, 1, 0, 0, 10, 0, 0, 0, 9, 4, 1, 1, 2, 10, 0, 0, 0, EP(0x86, s), EP(0x07, s)
static unsigned char setup[] = { 0, 0, 0, 0, CONFIG(64), CONFIG(512),
	18, 1, 0, 2, 0, 0, 0, 64, 0xd1, 0x18, 0xeb, 0x4e, 0, 1, 1, 2, 3, 1 };
static const unsigned char mac[] = { 2, 0, 0, 5, 0xac, 1 }, me[] = { 172, 20, 10, 1 }, you[] = { 172, 20, 10, 3 };
static int ep[13], alt;

static int is(const char *f) { return !access(f, F_OK); }
static void ep_open(const char *name, int addr)
{
	char p[64];
	unsigned char d[] = { 1, 0, 0, 0, EP(addr, 64), EP(addr, 512) };
	int n = addr & 15;

	snprintf(p, sizeof p, "/gadget/%s", name);
	ep[n] = open(p, O_RDWR);
	if (ep[n] < 0 || write(ep[n], d, sizeof d) != sizeof d) perror(p);
}
static unsigned short sum(const unsigned char *p, int n)
{
	unsigned s = 0;
	for (; n > 1; n -= 2, p += 2) s += p[0] << 8 | p[1];
	if (n) s += p[0] << 8;
	while (s >> 16) s = (s & 0xffff) + (s >> 16);
	return ~s;
}
static void put16(unsigned char *p, unsigned v) { p[0] = v >> 8; p[1] = v; }

static void send_block(const unsigned char *f, int n)
{
	if (write(ep[6], f, n) < 0) perror("send");
}
static void ip_back(unsigned char *f, int n, const unsigned char *to) /* n: after the IP header */
{
	unsigned char *i = f + 14, from[4];

	memcpy(from, i + 16, 4);
	put16(i + 2, 20 + n); i[8] = 64; put16(i + 10, 0);
	memcpy(i + 16, to ? to : i + 12, 4); memcpy(i + 12, to ? me : from, 4);
	put16(i + 10, sum(i, 20));
	memcpy(f, f + 6, 6); memcpy(f + 6, mac, 6);
	send_block(f, 34 + n);
}
static void frame(unsigned char *f, int n)
{
	unsigned char *i = f + 14, *u = i + 20;

	int out = f[12] == 8 && f[13] == 0 && memcmp(i + 16, me, 4) && i[16] != 255;	/* to the internet */

	if (out && !is("/tmp/hotspot")) return;
	if (f[12] == 8 && f[13] == 6 && !memcmp(f + 38, me, 4)) {
		memcpy(f, f + 6, 6); memcpy(f + 6, mac, 6);
		f[21] = 2; memcpy(f + 32, f + 22, 10); memcpy(f + 22, mac, 6); memcpy(f + 28, me, 4);
		send_block(f, 42);
	} else if (f[12] == 8 && f[13] == 0 && i[9] == 1 && u[0] == 8) {
		int l = (i[2] << 8 | i[3]) - 20;
		u[0] = 0; put16(u + 2, 0); put16(u + 2, sum(u, l));
		ip_back(f, l, NULL);
	} else if (f[12] == 8 && f[13] == 0 && i[9] == 17 && u[3] == 67 && !u[2]) {
		unsigned char *b = u + 8, *o = b + 240, type = 0;
		static const unsigned char opts[] = { 54, 4, 172, 20, 10, 1, 51, 4, 0, 1, 0, 0, 1, 4, 255, 255, 255, 240,
			3, 4, 172, 20, 10, 1, 6, 4, 172, 20, 10, 1, 255 };
		for (; o < f + n && *o != 255; o += *o ? o[1] + 2 : 1) if (*o == 53) type = o[2];
		b[0] = 2; memcpy(b + 16, you, 4); memcpy(b + 20, me, 4);
		o = b + 240; o[0] = 53; o[1] = 1; o[2] = type == 1 ? 2 : 5; memcpy(o + 3, opts, sizeof opts);
		n = 8 + 240 + 3 + sizeof opts;
		put16(u, 67); put16(u + 2, 68); put16(u + 4, n); put16(u + 6, 0);
		ip_back(f, n, you);
		printf("dhcp %d\n", type);
	} else if (f[12] == 8 && f[13] == 0 && i[9] == 17 && u[3] == 53 && !u[2]) {
		static const unsigned char a[] = { 0xc0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 203, 0, 113, 9 };
		int l = (u[4] << 8 | u[5]) + sizeof a;
		u[10] |= 0x80; u[11] = 0x80; u[15] = 1;
		memcpy(u + l - sizeof a, a, sizeof a);
		put16(u + 2, u[0] << 8 | u[1]); put16(u, 53); put16(u + 4, l); put16(u + 6, 0);
		ip_back(f, l, NULL);
	}
}
static void *net(void *x)
{
	unsigned char b[4096];
	int n;

	while (!alt) usleep(100000);
	while ((n = read(ep[7], b, 2048)) >= 0)
		if (n > 14) frame(b, n);
	return x;
}
static void answer(int fd, struct usb_ctrlrequest *r)
{
	unsigned char b[256] = { 0 };
	const char *s = NULL;
	int n = -1, k, in = r->bRequestType & USB_DIR_IN;
	pthread_t t;

	switch (r->bRequestType << 8 | r->bRequest) {
	case 0x8006: /* string */
		k = r->wValue & 255;
		if (r->wValue >> 8 != 3) break;
		if (!k) { n = 4; memcpy(b, "\4\3\t\4", 4); break; }
		s = k == 4 ? "020005AC0102" : k == 3 ? "0123456789" : "Phone";
		n = 2 + 2 * strlen(s); b[0] = n; b[1] = 3;
		for (k = 0; s[k]; k++) b[2 + 2 * k] = s[k];
		break;
	case 0x0009:
		if (r->wValue) {
			ep_open("ep6in-bulk", 0x86); ep_open("ep7out-bulk", 0x07);
			pthread_create(&t, NULL, net, NULL);
		}
		n = 0; break;
	case 0x010b: if (r->wIndex == 1) alt = r->wValue; n = 0; break;
	case 0x2143: n = 0; break; /* packet filter */
	}
	if (n < 0) { printf("stall %02x %02x\n", r->bRequestType, r->bRequest); if (in) read(fd, b, 0); else write(fd, b, 0); }
	else if (in) write(fd, b, n < r->wLength ? n : r->wLength);
	else read(fd, b, 0);
	fflush(stdout);
}
int main(void)
{
	struct usb_gadgetfs_event e[5];
	int fd = open("/gadget/dummy_udc", O_RDWR), n, i;

	if (fd < 0 || write(fd, setup, sizeof setup) < 0) { perror("gadget"); return 1; }
	while ((n = read(fd, e, sizeof e)) > 0)
		for (i = 0; i < n / (int)sizeof *e; i++) {
			if (e[i].type == GADGETFS_SETUP) answer(fd, &e[i].u.setup);
			if (e[i].type == GADGETFS_DISCONNECT) printf("disconnected\n");
		}
	perror("events");
	return 1;
}
