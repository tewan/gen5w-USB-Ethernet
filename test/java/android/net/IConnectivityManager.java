package android.net;

/** Numbers unlike stock Android's, as a car maker's would be. One call is missing. */
public interface IConnectivityManager {
    abstract class Stub {
        static final int TRANSACTION_setMobileDataEnabled = 3;
        static final int TRANSACTION_getActiveNetworkInfo = 14;
        static final int TRANSACTION_getNetworkInfo = 16;
        static final int TRANSACTION_getAllNetworkInfo = 17;
        static final int TRANSACTION_isActiveNetworkMetered = 24;
        static final int TRANSACTION_getActiveLinkProperties = 20;
        static final int TRANSACTION_getLinkProperties = 21;
    }
}
