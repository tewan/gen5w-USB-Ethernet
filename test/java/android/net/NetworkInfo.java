package android.net;

import android.os.Parcel;
import android.os.Parcelable;

public class NetworkInfo implements Parcelable {
    public enum State { CONNECTED, DISCONNECTED, UNKNOWN }
    public enum DetailedState { IDLE, CONNECTED, DISCONNECTED }

    private final int type, subtype;
    private final String name, subname;
    private DetailedState state = DetailedState.IDLE;
    private boolean available;

    public NetworkInfo(int type, int subtype, String name, String subname) {
        this.type = type; this.subtype = subtype; this.name = name; this.subname = subname;
    }
    public int getType() { return type; }
    public int getSubtype() { return subtype; }
    public String getTypeName() { return name; }
    public String getSubtypeName() { return subname; }
    public boolean isAvailable() { return available; }
    public void setIsAvailable(boolean b) { available = b; }
    public void setDetailedState(DetailedState s, String reason, String extra) { state = s; }
    public State getState() {
        return state == DetailedState.CONNECTED ? State.CONNECTED : state == DetailedState.IDLE ? State.UNKNOWN : State.DISCONNECTED;
    }

    public void writeToParcel(Parcel p, int flags) {
        p.writeInt(type); p.writeInt(subtype); p.writeString(name); p.writeString(subname);
        p.writeString(state.name()); p.writeInt(available ? 1 : 0);
    }
    public static final Creator<NetworkInfo> CREATOR = new Creator<NetworkInfo>() {
        public NetworkInfo createFromParcel(Parcel p) {
            NetworkInfo n = new NetworkInfo(p.readInt(), p.readInt(), p.readString(), p.readString());
            n.state = DetailedState.valueOf(p.readString());
            n.available = p.readInt() != 0;
            return n;
        }
        public NetworkInfo[] newArray(int n) { return new NetworkInfo[n]; }
    };
}
