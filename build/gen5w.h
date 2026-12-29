/* SPDX-License-Identifier: GPL-2.0 */
/* Gen5W additions to the stock USB Ethernet drivers. */
#ifndef GEN5W_H
#define GEN5W_H
#include <linux/usb.h>

/* Not ethN: the car uses eth0 itself (192.168.0.123), and Android 4.4 manages anything named eth<digit>. */
#define GEN5W_NAME "ethusb%d"

/*
 * Android opens every new USB device through usbfs to ask whether it is an Android Auto phone.
 * usbfs finds a device by its devt, so an extra bit hides an adapter that a driver owns. The bit
 * has to be off again before the device is deleted. Technique from the HKG USB Wi-Fi drivers.
 */
#define GEN5W_HIDE 0x00080000U

static inline void gen5w_hide(struct usb_interface *intf, bool hide)
{
	struct usb_device *udev = interface_to_usbdev(intf);

	if (hide)
		udev->dev.devt |= GEN5W_HIDE;
	else
		udev->dev.devt &= ~GEN5W_HIDE;
}

/* For Realtek's driver, whose own compatibility.h leaves these out: the 3.18 names of newer helpers. */
#ifdef LINUX_COMPATIBILITY_H
#define netif_trans_update(dev)		((dev)->trans_start = jiffies)
#define skb_queue_len_lockless		skb_queue_len
#define strscpy				strlcpy
#endif

/* The rest is for drivers on top of usbnet, which would call them eth%d if FLAG_ETHER was set. */
#ifdef __LINUX_USB_USBNET_H
#define GEN5W_BIND(fn)							\
static int fn##_named(struct usbnet *dev, struct usb_interface *intf)	\
{									\
	strcpy(dev->net->name, GEN5W_NAME);				\
	return fn(dev, intf);						\
}

static int __maybe_unused gen5w_probe(struct usb_interface *intf, const struct usb_device_id *id)
{
	int ret;

	gen5w_hide(intf, true);
	ret = usbnet_probe(intf, id);
	if (ret)
		gen5w_hide(intf, false);
	return ret;
}

static void __maybe_unused gen5w_disconnect(struct usb_interface *intf)
{
	usbnet_disconnect(intf);
	gen5w_hide(intf, false);
}
#endif
#endif
