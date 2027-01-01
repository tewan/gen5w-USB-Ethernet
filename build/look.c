/*
 * Asks YAWL AA Tunnel to look for its phone (svc/yawl.sh), with the one letter that its own app sends when Android Auto
 * has started. No C library, so that it stays small.
 */
static long call(long number, long a, const void *b, long c)
{
	register long r7 __asm__("r7") = number, r0 __asm__("r0") = a, r2 __asm__("r2") = c;
	register const void *r1 __asm__("r1") = b;

	__asm__ volatile("svc 0" : "+r"(r0) : "r"(r7), "r"(r1), "r"(r2) : "memory");
	return r0;
}

void _start(void)
{
	static const struct { unsigned short family; char name[15]; } to = { 1, "\0yawl.aa.tunnel" };
	long s = call(281, 1, (void *)(1 | 02000000), 0);	/* socket */
	int ok = s >= 0 && !call(283, s, &to, 2 + 15) && call(4, s, "l", 1) == 1;	/* connect, write */

	call(1, !ok, 0, 0);
}
