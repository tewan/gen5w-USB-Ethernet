package android.os;

import java.util.HashMap;
import java.util.Map;

/** getService and initServiceCache as in 4.4.2, in front of a list the test fills. */
public final class ServiceManager {
    public static final Map<String, IBinder> registry = new HashMap<String, IBinder>();
    private static HashMap<String, IBinder> sCache = new HashMap<String, IBinder>();

    public static IBinder getService(String name) {
        IBinder s = sCache.get(name);
        return s != null ? s : registry.get(name);
    }

    public static void initServiceCache(Map<String, IBinder> cache) {
        if (sCache.size() != 0) throw new IllegalStateException("setServiceCache may only be called once");
        sCache.putAll(cache);
    }
}
