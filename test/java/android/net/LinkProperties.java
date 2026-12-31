package android.net;

import android.os.Parcel;
import android.os.Parcelable;
import java.net.InetAddress;

public class LinkProperties implements Parcelable {
    private String name;

    public void setInterfaceName(String s) { name = s; }
    public boolean addLinkAddress(LinkAddress a) { return true; }
    public void addDns(InetAddress a) { }
    public void writeToParcel(Parcel p, int flags) { p.writeString(name); }
}
