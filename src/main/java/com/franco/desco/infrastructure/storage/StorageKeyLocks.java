package com.franco.desco.infrastructure.storage;
public final class StorageKeyLocks {
    private static final Object[] LOCKS = new Object[256];
    static { for (int i=0;i<LOCKS.length;i++) LOCKS[i]=new Object(); }
    private StorageKeyLocks() {}
    public static Object forKey(String key) { return LOCKS[Math.floorMod(key.hashCode(),LOCKS.length)]; }
}
