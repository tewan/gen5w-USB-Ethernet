package gen5w.ethernet;

import android.net.NetworkInfo;
import android.net.NetworkInfo.DetailedState;
import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import android.os.RemoteException;
import android.os.ServiceManager;
import com.android.internal.os.WrapperInit;
import java.io.File;
import java.io.FileWriter;
import java.util.HashMap;
import java.util.Map;

public class FrontTest {
    static final String D = "android.net.IConnectivityManager";
    static int failed;
    static boolean refuse;
    static int lastCode;

    static void check(String what, Object want, Object got) {
        boolean ok = want.equals(got);
        if (!ok) failed++;
        System.out.println((ok ? "PASS " : "FAIL ") + what + (ok ? "" : ": wanted " + want + ", got " + got));
    }

    static NetworkInfo net(int type, String name, DetailedState s) {
        NetworkInfo n = new NetworkInfo(type, 0, name, "");
        n.setDetailedState(s, null, null);
        return n;
    }

    /** The car's: the modem is active, whatever the cable does. */
    static class Car extends Binder {
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            lastCode = code;
            data.enforceInterface(D);
            if (refuse) { reply.writeException(new SecurityException("ACCESS_NETWORK_STATE")); return true; }
            NetworkInfo modem = net(0, "mobile", DetailedState.CONNECTED);
            switch (code) {
                case 14: reply.writeNoException(); reply.writeInt(1); modem.writeToParcel(reply, 1); return true;
                case 16:
                    int t = data.readInt();
                    reply.writeNoException();
                    if (t == 0) { reply.writeInt(1); modem.writeToParcel(reply, 1); }
                    else if (t == 1) { reply.writeInt(1); net(1, "WIFI", DetailedState.DISCONNECTED).writeToParcel(reply, 1); }
                    else reply.writeInt(0);
                    return true;
                case 17:
                    reply.writeNoException();
                    reply.writeTypedArray(new NetworkInfo[] {modem, net(1, "WIFI", DetailedState.DISCONNECTED),
                        net(15, "mobile_hipri2", DetailedState.CONNECTED)}, 1);
                    return true;
                case 20: reply.writeNoException(); reply.writeInt(1); reply.writeString("rmnet0"); return true;
                case 21: data.readInt(); reply.writeNoException(); reply.writeInt(1); reply.writeString("rmnet0"); return true;
                case 24: reply.writeNoException(); reply.writeInt(1); return true;
                case 3: reply.writeNoException(); return true;
                default: return false;
            }
        }
    }

    static Parcel call(int code, int... args) throws Exception {
        Parcel d = Parcel.obtain(), r = Parcel.obtain();
        d.writeInterfaceToken(D);
        for (int a : args) d.writeInt(a);
        if (!ServiceManager.getService("connectivity").transact(code, d, r, 0)) return null;
        return r;
    }
    static String info(Parcel r) {
        r.readException();
        if (r.readInt() == 0) return "null";
        return show(NetworkInfo.CREATOR.createFromParcel(r));
    }
    static String show(NetworkInfo n) { return n.getType() + n.getState().name() + (n.isAvailable() ? "+" : ""); }
    static String all() throws Exception {
        Parcel r = call(17);
        r.readException();
        String s = "";
        for (NetworkInfo n : r.createTypedArray(NetworkInfo.CREATOR)) s += show(n) + " ";
        return s.trim();
    }
    static int number(Parcel r) { r.readException(); return r.readInt(); }
    static String link(Parcel r) { r.readException(); return r.readInt() == 0 ? "null" : r.readString(); }

    static File file;
    static void routes(String... lines) throws Exception {
        FileWriter w = new FileWriter(file);
        w.write("Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT\n");
        for (String l : lines) {
            String[] f = l.split(" ");
            w.write(f[0] + "\t" + f[1] + "\t0101A8C0\t0003\t0\t0\t" + f[2] + "\t" + f[3] + "\t0\t0\t0\n");
        }
        w.close();
    }
    static final String MODEM = "rmnet0 00000000 0 00000000", LATE = "rmnet0 00000000 203 00000000",
        CABLE = "ethusb0 00000000 0 00000000", HOTSPOT = "wlan0 0000A8C0 0 00FFFFFF";

    public static void main(String[] a) throws Exception {
        file = File.createTempFile("route", "");
        Front.routes = file.getPath();
        ServiceManager.registry.put("connectivity", new Car());
        IBinder other = new Car();
        ServiceManager.registry.put("window", other);
        Front.main(new String[] {"7", "19", "android.app.ActivityThread"});
        check("the app is started, with what Android gave", "7 19 android.app.ActivityThread", String.join(" ", WrapperInit.started));
        Map<String, IBinder> androids = new HashMap<String, IBinder>();
        androids.put("window", other);
        ServiceManager.initServiceCache(androids);
        check("Android can still hand the app its services", true, ServiceManager.getService("window") == other);

        check("an app takes it for a service of another process, as always", true,
            ServiceManager.getService("connectivity").queryLocalInterface(D) == null);

        routes(MODEM, HOTSPOT);
        check("no cable: the active connection is Android's answer", "0CONNECTED", info(call(14)));
        check("no cable: the list too", "0CONNECTED 1DISCONNECTED 15CONNECTED", all());
        check("no cable: metered too", 1, number(call(24)));
        routes(MODEM, CABLE);
        check("cable not first: still Android's answer", "0CONNECTED", info(call(14)));
        file.delete();
        check("no routing table to read: still Android's answer", "0CONNECTED", info(call(14)));

        routes(CABLE.replace("ethusb0", "usbtether0"), MODEM, HOTSPOT);
        check("YAWL's phone only: Android's answer", true, Front.cable() == null);
        routes(CABLE.replace("ethusb0", "usbtether0"), CABLE, MODEM);
        check("YAWL's phone in front of the cable", "ethusb0", Front.cable());
        routes(CABLE.replace("ethusb0", "enyawl0"), CABLE, MODEM);
        check("the same by Android Auto's Wi-Fi", "ethusb0", Front.cable());
        routes(CABLE, MODEM, LATE, HOTSPOT);
        check("cable: the active connection is Ethernet", "9CONNECTED+", info(call(14)));
        check("cable: asked for Ethernet, though Android has none", "9CONNECTED+", info(call(16, 9)));
        check("cable: the modem is not connected", "0DISCONNECTED", info(call(16, 0)));
        check("cable: Wi-Fi is Android's answer", "1DISCONNECTED", info(call(16, 1)));
        check("cable: the list", "0DISCONNECTED 1DISCONNECTED 15DISCONNECTED 9CONNECTED+", all());
        check("cable: not metered", 0, number(call(24)));
        check("cable: the link is the cable", "ethusb0", link(call(20)));
        check("cable: asked for the modem's link, Android's answer", "rmnet0", link(call(21, 0)));
        lastCode = 0;
        call(3, 1).readException();
        check("other calls go to Android as they are", 3, lastCode);
        check("a call Android does not know stays unknown", true, call(99) == null);
        refuse = true;
        String said = "";
        try { info(call(14)); } catch (SecurityException e) { said = e.getMessage(); }
        check("an app without the permission is still refused", "ACCESS_NETWORK_STATE", said);
        refuse = false;
        routes(MODEM);
        check("unplugged: Android's answer again", "0CONNECTED", info(call(14)));
        file.delete();
        if (failed > 0) System.exit(1);
    }
}
