<img src="pkg/icon.png" width="96" alt="">

# gen5w-USB-Ethernet

**1.3.2-alpha**, a [NEMESIS](https://github.com/xwtk/hmg_nemesis) package

Wired internet for the head unit through a USB Ethernet adapter, by DHCP, next to wireless CarPlay.
For kernel `3.18.24-tcc` on `tcc803x` (EV6, Ioniq 5) and `tcc897x`.

**Status: early, but working in one car**: a 2022 Kia EV6 (`tcc803x`) with an ASIX AX88179 adapter (`0b95:1790`).
There, it connects, the NEMESIS store works over the cable, and with *App compatibility* on so do Gen5W
YouTube App and Gen5W Web Browser. Wireless CarPlay and Kia Connect keep working. Jellyfin on GEN5W does not work.
Realtek adapters and `tcc897x` units have only been tested in an emulator or not at all. **Installed beside YAWL USB
Tether 0.2.5** it works in the same car, with an iPad mini and the cable one after the other. YAWL AA Tunnel was installed
there as well, but switched off. A phone and the cable at the same time, and AA Tunnel in use, have only been tested in the
emulator.

> [!WARNING]
> **Use at your own risk.** This changes software in your car and runs as root on its head unit.
>
> - It can break features, make the head unit unusable ("brick" it) or affect other systems in the car.
> - It may void your warranty, or breach Kia, Hyundai, Genesis or connected service terms, which can end those services.
> - Install and set it up only while parked. Never let it distract you from driving.
> - Follow your local laws, and know how to restore your head unit before you start.
>
> It is provided as is, without any warranty. You alone are responsible for what you install, and the authors and
> contributors are not liable for any damage, loss, injury or cost that results.
>
> This is an independent project. It is not affiliated with, endorsed by or supported by Hyundai Motor Group, Hyundai,
> Kia, Genesis, Apple, Google, Realtek, ASIX or the NEMESIS project. Names and trademarks belong to their owners.

## Adapters

| Chip | Speed | Examples |
| --- | --- | --- |
| Realtek RTL8153 (`0bda:8153`), **recommended** | 1 Gbit | TP-Link UE300 (`2357:0601`) |
| Realtek RTL8152, RTL8156 | 100 Mbit, 2.5 Gbit | `0bda:8152`, `0bda:8156` |
| ASIX AX88179, AX88178A, AX88772 | up to 1 Gbit | `0b95:1790`, `0b95:178a`, `0b95:772b` |

Makers change chips between revisions, so check the USB ID on a PC. The other end of the cable has to be a router
(anything that hands out addresses). **Its range must not use 192.168.0.1 or 192.168.0.123**, the car's own addresses;
192.168.8.x is a good choice.

## Install

1. Unzip `gen5w-usb-ethernet-1.3.2-alpha.zip` to the root of a FAT32 stick: `NEMESIS.data` and `packages/`.
2. Parked, plug it into the USB data port and install through NEMESIS. Take the stick out.
3. Plug in the adapter with the router on, and restart the head unit.
4. After an update from 1.0-alpha, restart once more: it can leave DNS choices behind that only a restart clears.
5. Open **gen5w-USB-Ethernet** in NEMESIS Manager. *Connection* should say `Connected: <address>`.

**Remove:** uninstall it in NEMESIS. **If the unit misbehaves:** unplug the adapter, restart, uninstall.

## First test in the car

1. Without the adapter: wireless CarPlay as always. *Connection* says `No adapter`.
2. With it: *Connection* says `Connected`. Open a page in the Gen5W browser.
3. Connect wireless CarPlay with the adapter in: audio, Siri, maps, then drive off and restart once.
4. Check a Kia Connect feature, with the cable and without it. It uses the car's modem either way.
5. Pull the adapter: within a few seconds the car is back on its own connection.

If a step fails, press **Report** on the package's page and open an issue with the log (Manager, Logs, `usb-ethernet`).

**Issues are public, so read the log before you post it.** The package does not look up your VIN or
location, but the log does list your installed packages, your network and mobile addresses, the servers the car talks to, firewall rules, and some
lines of Android's own log. Remove what you do not want to share, and do not post the whole NEMESIS logs folder.
Read it first: it holds network addresses and names of apps.

| *Connection* says | Meaning |
| --- | --- |
| No adapter | None plugged in, or its chip is not supported (the report lists USB IDs) |
| Adapter found, no cable or the router is off | No link |
| Cable connected, waiting for an address | The router does not answer DHCP |
| Not connected: ... is the car's own address | Change the router's address range |

## How it stays out of CarPlay's way

- The adapter is `ethusb0`, never `ethN`. The car has an `eth0`, and Android manages names like that itself.
- Its routes are in their own table (77). Rules send only what has no route of its own there, so the hotspot
  (`wlan0`) and Kia's hosts on the modem keep theirs. The car's main table gets one line, a default route by the cable,
  while it is connected.
- Phones on the hotspot are not given this connection, and IPv6, which CarPlay uses, is off on `ethusb0`.
- The adapter is hidden from Android's check for Android Auto phones on USB, and the kernel does not announce it as a USB
  device, only as a network.
- Newer adapters (AX88179A, RTL8153) can also work in a generic way, and the car's kernel has a driver for that built in,
  `cdc_ncm`. The drivers here choose the adapter's own way, or the car would keep it for itself as `usb0`.
- DNS on the cable is 1.1.1.1 and 8.8.8.8, whatever the router offers. Only if neither answers, as on networks that block
  other DNS servers, the router's own is used. Kia's software keeps the modem's own servers.
- The firewall lets nothing start a connection into the car from the cable.

## The modem guard

Only the car's own software may use the built-in modem, with or without the cable. *Built-in modem* on the package's page
should say `Only the car's own software may use it`. Leave NEMESIS's "Use built-in modem for network services" off.

| | Cable in | No cable |
| --- | --- | --- |
| Kia's apps and Android's system users | modem | modem |
| Added apps, NEMESIS Manager, root scripts, media players, Android's downloads | cable | refused |
| Phones on the car's hotspot | refused | refused |

**This is a safeguard, not a guarantee.** The modem should not be used by anything else, but unexpected bugs or quirks that
nobody has found yet may still allow it.

What it cannot do:

- **Changes inside Kia's own apps count as Kia's.** A package that patches a factory app, or an added app that runs as
  Android's system user, looks like the car itself. The second kind is named in the log and the report.
- **It starts late.** The rules go in some seconds after Android has started, so as not to disturb Android's own.
- It is off after uninstalling. There is no switch for it.
- It sees only the head unit. The car's telematics unit has its own connection.
- A root program that sends DNS queries itself to the modem's own DNS servers is not stopped. To any other server it is.

Without the cable, names that added apps look up lead nowhere, because Android would ask by the modem. When the car is on a Wi-Fi
network and uses that for the internet, lookups are left to Android and work as usual.

If a Kia Connect feature fails, uninstall the package to see whether it is the cause, and open an issue with the report,
which counts what was refused.

## App compatibility

Android 4.4 still names the car's modem as the active connection, and apps that never use the modem then block themselves,
such as Gen5W Web Browser and Gen5W YouTube App up to 1.0.3. *App compatibility (experimental)* on the package's page is
for them. It is off by default. **Restart the head unit after changing it.**

- Android starts each added app with one small class of this package in front (`app/src`). When the app asks what the
  connection is, it hears "Ethernet, connected" while the cable is the default route, and Android's own answer otherwise.
- It uses `wrap.<app>`, a system property of Android's own for starting an app through a tool. **No app and no part of Android
  is changed**, a restart clears the properties, and with the switch off they do not come back.
- The car's own software is never on the list, nor NEMESIS Manager, nor what already runs when the car has started.
- Before it touches an app, it tries the same thing on its own, as that app. If that fails, it stays off and says so.
- Apps on the list take longer to open, because Android does not start them from its prepared process.
- It does not help apps that insist on Wi-Fi or on one interface (Jellyfin on GEN5W up to 1.0.1), or that only listen for
  Android's announcements. The firewall is not affected: an app that is on the list still cannot use the modem.

For developers, without any of this: the cable is `ethusb0`, the first default route in `/proc/net/route`.

## Beside YAWL

[YAWL USB Tether](https://github.com/alexkozler/Gen5W-YAWL-USB-Tether) and [YAWL AA Tunnel](https://github.com/alexkozler/Gen5W-YAWL-AA-Tunnel)
by Alex Kozler bring a phone's internet to the head unit, by USB or by wireless Android Auto. Either can be installed beside this
package (made for 0.2.5 and 0.3.4). It needs no setting, and nothing of YAWL is changed or stopped.

| | The head unit uses |
| --- | --- |
| Cable with internet, with or without a phone | the cable |
| Cable without internet (a satellite dish in a garage), and a phone | the phone |
| Only the phone | the phone |
| Neither | the modem, for the car's own software only |

- **USB devices:** the drivers here take only the adapters listed above, by their USB ID. Phones, hotspots and everything else are
  left alone.
- With a phone there, the cable is checked every 30 seconds (can it reach 1.1.1.1 or 8.8.8.8 on port 443?). After two failures it
  stands by: it keeps its address and nothing else. It is used again after the check has worked twice. So a change takes up to
  about a minute and a half, and connections that are open at that moment break.
- While a phone is in use, all public internet goes by it, the car's own software too. That is how YAWL works. The modem guard stays
  on, but until YAWL is connected, names that apps look up may go by the modem: from when the phone is plugged in, or from when
  Android Auto starts with AA Tunnel switched on.
- While the cable is in use, USB Tether says that the phone is ready and another connection is used first. It takes over when the
  cable goes.
- AA Tunnel tries to connect once, when Android Auto starts. If the cable is in use at that moment, it cannot. When the cable goes,
  this package asks it to try again, with the same message that its own app sends when Android Auto starts (`build/look.c`).
- USB Tether and AA Tunnel do not work at the same time. That is between the two.
- App compatibility is for the cable only.
- Cable and a phone on USB at the same time need a USB hub, which has not been tried in a car.

## Known limits

- Do not run it together with another package that brings internet to the head unit by its own default route and DNS. The
  exceptions are YAWL USB Tether and YAWL AA Tunnel, see above.
- **Some apps say there is no internet**, although the cable works: see App compatibility.
- The head unit may still say that the USB device or its media is not supported. The drivers now keep the adapter's arrival
  from every other program, but only once they are loaded, some seconds into the start.
- If another driver has the adapter, this package cannot use it. The page then says so.
- Names that only your router knows do not resolve (see DNS above). Use the address of a server at home instead.
- IPv4 only.

## Build

Needs Ubuntu 24.04 on x86-64: a PC, a VM or WSL2. Keep the folder on the Linux side, not under `/mnt/c`.

```sh
sudo bash build/setup.sh    # once: compilers
bash build.sh               # dist/gen5w-usb-ethernet-1.3.2-alpha.zip
```

Or with Docker: `docker build -t usbeth . && docker run --rm -v "$PWD:/src" usbeth`. (The Docker way has not been run.)

Test without a car: an emulated ARM board with this kernel, a USB adapter, and stand-ins for the hotspot, `eth0`,
the modem and a strict firewall. It also fetches and builds YAWL USB Tether and YAWL AA Tunnel themselves, to run beside them.
They are not part of the package.

```sh
sudo apt-get install qemu-system-arm cpio curl gcc-arm-linux-gnueabihf autoconf automake libtool pkg-config
sudo bash test/setup.sh     # once
sudo bash test.sh
```

`pkg/` is what goes on the car: `pkg/svc/ethernet.sh` is the connection, `pkg/svc/modem.sh` the guard. `build/patch_drivers.py` has every change to
the drivers.

## License and credits

Idea by Tewan. Designed and written mostly with AI, and reviewed with limited knowledge.

[GPL-2.0](LICENSE): use it, fork it and change it. If you pass on a changed
version, pass on its source too.

- Kernel configurations, build method and the USB hiding technique:
  [HKG_Gen5W_Native_USB_WiFi](https://github.com/pratyaksh123/HKG_Gen5W_Native_USB_WiFi), built on
  [GRT47's HKG USB Wi-Fi](https://github.com/GRT47/HKG_5W_USB_Wlan)
- Tying each app's DNS to the cable, so that a modem reconnect does not change it: an idea from
  [YAWL USB Tether](https://github.com/alexkozler/Gen5W-YAWL-USB-Tether) by Alex Kozler. None of its code is used.
- Drivers: Linux 3.18.24 and Realtek r8152 2.22.1. DHCP client: BusyBox 1.36.1. `build.sh` fetches their exact sources,
  and each release has copies of them attached.
