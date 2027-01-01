package gen5w.ethernet;

import android.net.LinkAddress;
import android.net.LinkProperties;
import android.net.NetworkInfo;
import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import android.os.RemoteException;
import android.os.ServiceManager;
import com.android.internal.os.WrapperInit;
import java.io.BufferedReader;
import java.io.FileReader;
import java.io.IOException;
import java.lang.reflect.Field;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InterfaceAddress;
import java.net.NetworkInterface;
import java.util.HashMap;

/**
 * Runs inside one added app, before the app's own code, and answers its questions about the connection.
 *
 * Android 4.4 knows no second wired link, so it goes on naming the car's modem while everything the app sends
 * uses the cable. Apps that must not use the modem then refuse to work. With the cable as the default route this
 * says what is true for the app: Ethernet, connected, and no mobile connection. Without it, Android's own answer.
 *
 * Android starts the app this way because of the system property wrap.[app] (bin/app.sh, svc/apps.sh), which
 * exists for debugging tools. Every question still goes to Android first, from the app itself, so its permissions
 * count as before. Neither the app's files nor Android's are changed, and no other app sees any of it.
 */
public final class Front extends Binder {
    static final String SERVICE = "connectivity", DESCRIPTOR = "android.net.IConnectivityManager";
    static final int MOBILE = 0, ETHERNET = 9;
    static String routes = "/proc/net/route";
    static boolean always;   // for the check: as if the cable were in

    private final IBinder android;
    private final int active, provisioning, byType, all, metered, activeLink, linkByType;

    Front(IBinder android) throws Exception {
        this.android = android;
        attachInterface(null, "gen5w.ethernet.Front");   // 4.4 fails on a binder in the same process that has no name
        Class<?> stub = Class.forName(DESCRIPTOR + "$Stub");
        active = code(stub, "getActiveNetworkInfo", true);
        byType = code(stub, "getNetworkInfo", true);
        all = code(stub, "getAllNetworkInfo", true);
        provisioning = code(stub, "getProvisioningOrActiveNetworkInfo", false);
        metered = code(stub, "isActiveNetworkMetered", false);
        activeLink = code(stub, "getActiveLinkProperties", false);
        linkByType = code(stub, "getLinkProperties", false);
    }

    /** The number of a call, from this unit's own Android: makers add calls and shift them. */
    private static int code(Class<?> stub, String call, boolean needed) throws Exception {
        try {
            Field f = stub.getDeclaredField("TRANSACTION_" + call);
            f.setAccessible(true);
            return f.getInt(null);
        } catch (NoSuchFieldException e) {
            if (needed) throw e;
            return -1;
        }
    }

    @Override
    protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
        boolean known = android.transact(code, data, reply, flags);
        if (!known || reply == null || !mine(code)) return known;
        String wired = cable();
        if (wired == null) return known;
        try {
            return rewrite(code, data, reply, wired);
        } catch (RuntimeException surprise) {
            fresh(reply).setDataSize(0);
            data.setDataPosition(0);
            return android.transact(code, data, reply, flags);
        }
    }

    private boolean rewrite(int code, Parcel data, Parcel reply, String wired) {
        try {
            reply.setDataPosition(0);
            reply.readException();   // refused by Android: the app gets that answer
        } catch (RuntimeException refused) {
            reply.setDataPosition(0);
            return true;
        }
        int type = -1;
        if (code == byType || code == linkByType) {
            data.setDataPosition(0);
            data.readInt();      // the call's header: a policy, and the interface
            data.readString();
            type = data.readInt();
        }
        if (code == active || code == provisioning) {
            info(fresh(reply), ethernet());
        } else if (code == byType && type == ETHERNET) {
            info(fresh(reply), ethernet());
        } else if (code == byType && reply.readInt() != 0) {
            NetworkInfo n = NetworkInfo.CREATOR.createFromParcel(reply);
            if (mobile(n.getType())) info(fresh(reply), off(n));
        } else if (code == all) {
            NetworkInfo[] was = reply.createTypedArray(NetworkInfo.CREATOR);
            int n = 0, count = was == null ? 0 : was.length;
            NetworkInfo[] now = new NetworkInfo[count + 1];
            for (int i = 0; i < count; i++) {
                if (was[i] == null || was[i].getType() == ETHERNET) continue;
                now[n++] = mobile(was[i].getType()) ? off(was[i]) : was[i];
            }
            now[n++] = ethernet();
            NetworkInfo[] exact = new NetworkInfo[n];
            System.arraycopy(now, 0, exact, 0, n);
            fresh(reply).writeTypedArray(exact, 1);
        } else if (code == metered) {
            fresh(reply).writeInt(0);
        } else if (code == activeLink || code == linkByType && type == ETHERNET) {
            LinkProperties link = link(wired);
            Parcel p = fresh(reply);
            p.writeInt(1);
            link.writeToParcel(p, 1);
        }
        reply.setDataPosition(0);
        return true;
    }

    private boolean mine(int code) {
        return code == active || code == byType || code == all || code == provisioning || code == metered
                || code == activeLink || code == linkByType;
    }

    private static Parcel fresh(Parcel reply) {
        reply.setDataSize(0);
        reply.setDataPosition(0);
        reply.writeNoException();
        return reply;
    }

    private static void info(Parcel p, NetworkInfo n) {
        p.writeInt(1);
        n.writeToParcel(p, 1);
    }

    static boolean mobile(int type) {
        return type == MOBILE || type >= 2 && type <= 5 || type >= 10 && type <= 12 || type >= 14;
    }

    private static NetworkInfo ethernet() {
        NetworkInfo n = new NetworkInfo(ETHERNET, 0, "ETHERNET", "");
        n.setDetailedState(NetworkInfo.DetailedState.CONNECTED, null, null);
        n.setIsAvailable(true);
        return n;
    }

    /** The modem is there, but not for this app: the package's firewall refuses it. */
    private static NetworkInfo off(NetworkInfo was) {
        NetworkInfo n = new NetworkInfo(was.getType(), was.getSubtype(), was.getTypeName(), was.getSubtypeName());
        n.setDetailedState(NetworkInfo.DetailedState.DISCONNECTED, null, null);
        return n;
    }

    private static LinkProperties link(String wired) {
        LinkProperties l = new LinkProperties();
        l.setInterfaceName(wired);
        try {
            NetworkInterface i = NetworkInterface.getByName(wired);
            if (i != null) for (InterfaceAddress a : i.getInterfaceAddresses()) {
                if (a.getAddress() instanceof Inet4Address) l.addLinkAddress(new LinkAddress(a.getAddress(), 32));
            }
            l.addDns(InetAddress.getByName("1.1.1.1"));
            l.addDns(InetAddress.getByName("8.8.8.8"));
        } catch (IOException e) {
            // the name of the link is what counts
        }
        return l;
    }

    /**
     * The cable's interface if it is the default route: the first of the lowest metric, as the kernel picks it.
     * Not counting a phone's by YAWL USB Tether or YAWL AA Tunnel, which may stand in front although the cable is used (svc/yawl.sh).
     */
    static String cable() {
        if (always) return "ethusb0";
        String best = null;
        long metric = Long.MAX_VALUE;
        BufferedReader r = null;
        try {
            r = new BufferedReader(new FileReader(routes));
            r.readLine();
            for (String l; (l = r.readLine()) != null; ) {
                String[] f = l.trim().split("\\s+");
                if (f.length < 8 || !f[1].equals("00000000") || !f[7].equals("00000000")
                        || f[0].equals("usbtether0") || f[0].equals("enyawl0")) continue;
                long m = Long.parseLong(f[6]);
                if (m < metric) {
                    metric = m;
                    best = f[0];
                }
            }
        } catch (IOException e) {
            return null;
        } catch (NumberFormatException e) {
            return null;
        } finally {
            try {
                if (r != null) r.close();
            } catch (IOException e) {
                // nothing was written
            }
        }
        return best != null && best.startsWith("ethusb") ? best : null;
    }

    /**
     * What this process asks Android's list of services for. The list is private to the process. It has to look
     * empty: Android fills it once the app is attached, and stops the app if something is in it already.
     */
    static final class Services extends HashMap<String, IBinder> {
        private static final long serialVersionUID = 1;
        private final transient IBinder front;

        Services(IBinder front) {
            this.front = front;
        }

        @Override
        public IBinder get(Object name) {
            return SERVICE.equals(name) ? front : super.get(name);
        }
    }

    static void install() throws Exception {
        IBinder android = ServiceManager.getService(SERVICE);
        if (android == null) throw new IllegalStateException("no " + SERVICE + " service");
        Field cache = ServiceManager.class.getDeclaredField("sCache");
        cache.setAccessible(true);
        if (!((HashMap<?, ?>) cache.get(null)).isEmpty()) throw new IllegalStateException("services in use already");
        cache.set(null, new Services(new Front(android)));
    }

    /** Asks as an app does, all the way through. "ok" and nothing else means apps can be started like this. */
    private static String check() throws Exception {
        String before = ask();
        install();
        ServiceManager.initServiceCache(new HashMap<String, IBinder>());
        String unplugged = always ? before : ask();
        always = true;
        String wired = ask();
        if (!wired.startsWith("9 CONNECTED")) return "Android says " + before + ", with the cable " + wired;
        System.out.println("Android says " + before + ", now " + unplugged + ", with the cable " + wired);
        return "ok";
    }

    private static String ask() throws Exception {
        IBinder service = ServiceManager.getService(SERVICE);
        if (service.queryLocalInterface(DESCRIPTOR) != null) return "a local service";
        Class<?> stub = Class.forName(DESCRIPTOR + "$Stub");
        Parcel data = Parcel.obtain(), reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(DESCRIPTOR);
            service.transact(code(stub, "getActiveNetworkInfo", true), data, reply, 0);
            reply.readException();
            if (reply.readInt() == 0) return "nothing";
            NetworkInfo n = NetworkInfo.CREATOR.createFromParcel(reply);
            return n.getType() + " " + n.getState();
        } finally {
            data.recycle();
            reply.recycle();
        }
    }

    public static void main(String[] args) {
        if (args.length == 1 && args[0].equals("check")) {
            String result;
            try {
                result = check();
            } catch (Throwable t) {
                result = t.toString();
            }
            System.out.println(result);
            System.exit(result.equals("ok") ? 0 : 1);
        }
        try {
            install();
        } catch (Throwable t) {
            System.err.println("USB-ETH: the app gets Android's own answers: " + t);
        }
        WrapperInit.main(args);   // what Android would have run; it starts the app and does not return
    }
}
