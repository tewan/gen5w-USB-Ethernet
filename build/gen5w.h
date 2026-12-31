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

/*
 * No announcement either: the kernel tells every program about a new USB device, and the head unit answers with
 * "not supported". The bus calls this just before that message, so for the adapters in a driver's own table it
 * can be left out, with the one for unplugging. The network interface is announced as usual.
 */
static const struct usb_device_id *gen5w_ids;
static struct bus_type *gen5w_bus;

/*
 * Newer adapters (AX88179A, RTL8153) can work in two ways: their own, which is what these drivers speak, and a
 * generic one. Linux prefers the generic one, and the car's kernel has cdc_ncm built in, which then owns the adapter.
 * So the maker's own configuration is chosen here: the one that starts with a vendor-specific interface.
 */
static int __maybe_unused gen5w_own_config(struct usb_device *udev)
{
	struct usb_host_config *c = udev->config;
	int i;

	for (i = 0; c && i < udev->descriptor.bNumConfigurations; i++, c++)
		if (c->desc.bNumInterfaces > 0 && c->intf_cache[0] &&
		    c->intf_cache[0]->altsetting->desc.bInterfaceClass == USB_CLASS_VENDOR_SPEC)
			return c->desc.bConfigurationValue;
	return 0;
}

static bool __maybe_unused gen5w_ours(struct usb_device *udev)
{
	const struct usb_device_id *id;

	for (id = gen5w_ids; id->match_flags; id++)
		if ((id->match_flags & USB_DEVICE_ID_MATCH_DEVICE) == USB_DEVICE_ID_MATCH_DEVICE &&
		    id->idVendor == le16_to_cpu(udev->descriptor.idVendor) &&
		    id->idProduct == le16_to_cpu(udev->descriptor.idProduct))
			return true;
	return false;
}

/* For one that is set up the generic way already. The kernel does it a moment later, from a work queue. */
static void __maybe_unused gen5w_switch(struct usb_device *udev)
{
	int own = gen5w_own_config(udev);

	if (own && udev->actconfig && udev->actconfig->desc.bConfigurationValue != own)
		usb_driver_set_configuration(udev, own);
}

static int __maybe_unused gen5w_added(struct notifier_block *nb, unsigned long action, void *data)
{
	struct device *dev = data;
	struct usb_device *udev;

	if (action != BUS_NOTIFY_ADD_DEVICE || !dev->type || !dev->type->name)
		return NOTIFY_DONE;
	if (!strcmp(dev->type->name, "usb_interface")) {
		if (dev->parent && dev_get_uevent_suppress(dev->parent))
			dev_set_uevent_suppress(dev, true);
		udev = interface_to_usbdev(to_usb_interface(dev));
		if (gen5w_ours(udev) && udev->actconfig && udev->actconfig->interface[0] == to_usb_interface(dev))
			gen5w_switch(udev);
	} else if (!strcmp(dev->type->name, "usb_device")) {
		udev = to_usb_device(dev);
		if (gen5w_ours(udev)) {
			dev_set_uevent_suppress(dev, true);
			/* The kernel chooses next. For a device of this class it takes the first configuration */
			if (udev->config && gen5w_own_config(udev) == udev->config[0].desc.bConfigurationValue)
				udev->descriptor.bDeviceClass = USB_CLASS_VENDOR_SPEC;
		}
	}
	return NOTIFY_DONE;
}

static struct notifier_block gen5w_nb = { .notifier_call = gen5w_added };

static int __maybe_unused gen5w_find_bus(struct usb_device *udev, void *data)
{
	gen5w_bus = udev->dev.bus;	/* not exported, but every device has it, and root hubs are always there */
	return 1;
}

static int __maybe_unused gen5w_present(struct usb_device *udev, void *data)
{
	if (gen5w_ours(udev))
		gen5w_switch(udev);	/* it was there before the driver */
	return 0;
}

static void __maybe_unused gen5w_quiet(const struct usb_device_id *ids)
{
	gen5w_ids = ids;
	usb_for_each_dev(NULL, gen5w_find_bus);
	if (gen5w_bus && bus_register_notifier(gen5w_bus, &gen5w_nb))
		gen5w_bus = NULL;
	usb_for_each_dev(NULL, gen5w_present);
}

static void __maybe_unused gen5w_loud(void)
{
	if (gen5w_bus)
		bus_unregister_notifier(gen5w_bus, &gen5w_nb);
}

#define GEN5W_USB_DRIVER(drv)						\
static int __init drv##_start(void)					\
{									\
	int ret;							\
									\
	gen5w_quiet(drv.id_table);					\
	ret = usb_register(&drv);					\
	if (ret)							\
		gen5w_loud();						\
	return ret;							\
}									\
module_init(drv##_start);						\
static void __exit drv##_stop(void)					\
{									\
	usb_deregister(&drv);						\
	gen5w_loud();							\
}									\
module_exit(drv##_stop)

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

	/* the tables go by the adapter's ID, so they fit the generic configuration's interfaces too */
	if (intf->cur_altsetting->desc.bInterfaceClass != USB_CLASS_VENDOR_SPEC &&
	    gen5w_own_config(interface_to_usbdev(intf)))
		return -ENODEV;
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
