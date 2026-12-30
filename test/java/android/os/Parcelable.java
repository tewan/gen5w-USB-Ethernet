package android.os;

public interface Parcelable {
    interface Creator<T> {
        T createFromParcel(Parcel p);
        T[] newArray(int n);
    }

    void writeToParcel(Parcel p, int flags);
}
