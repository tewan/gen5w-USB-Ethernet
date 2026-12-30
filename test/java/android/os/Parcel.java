package android.os;

import java.util.ArrayList;

/** Values in order, strictly typed. Sizes and positions count values, not bytes. */
public class Parcel {
    private final ArrayList<Object> v = new ArrayList<Object>();
    private int at;

    public static Parcel obtain() { return new Parcel(); }
    public void recycle() { }
    public int dataSize() { return v.size(); }
    public void setDataPosition(int p) { at = p; }
    public void setDataSize(int n) { while (v.size() > n) v.remove(v.size() - 1); at = Math.min(at, n); }

    private void put(Object o) { if (at < v.size()) v.set(at, o); else v.add(o); at++; }
    private Object get(Class<?> c) {
        Object o = v.get(at++);
        if (o != null && !c.isInstance(o)) throw new IllegalStateException("read " + c + ", found " + o);
        return o;
    }

    public void writeInt(int i) { put(i); }
    public int readInt() { return (Integer) get(Integer.class); }
    public void writeString(String s) { put(s); }
    public String readString() { return (String) get(String.class); }
    public void writeInterfaceToken(String s) { writeInt(0); put(s); }
    public void enforceInterface(String s) { readInt(); if (!s.equals(readString())) throw new SecurityException("wrong interface"); }
    public void writeNoException() { writeInt(0); }
    public void writeException(Exception e) { writeInt(-1); writeString(e.getMessage()); }
    public void readException() { if (readInt() != 0) throw new SecurityException(readString()); }

    public <T extends Parcelable> void writeTypedArray(T[] a, int flags) {
        writeInt(a.length);
        for (T t : a) { writeInt(t == null ? 0 : 1); if (t != null) t.writeToParcel(this, flags); }
    }
    public <T> T[] createTypedArray(Parcelable.Creator<T> c) {
        T[] a = c.newArray(readInt());
        for (int i = 0; i < a.length; i++) if (readInt() != 0) a[i] = c.createFromParcel(this);
        return a;
    }
}
