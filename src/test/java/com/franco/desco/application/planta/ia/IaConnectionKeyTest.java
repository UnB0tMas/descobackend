package com.franco.desco.application.planta.ia;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Base64;
import static org.junit.jupiter.api.Assertions.*;

class IaConnectionKeyTest {
    @TempDir Path temp;

    @Test void localPersistsAndIgnoresExternalSecret() throws Exception {
        Path file = temp.resolve("private/key");
        var one = new IaConnectionKey("local", file, "ignored");
        byte[] first = one.load();
        var two = new IaConnectionKey("local", file, "different");
        assertEquals(32, first.length);
        assertArrayEquals(first, two.load());
        assertArrayEquals(one.mac("access", "abc"), two.mac("access", "abc"));
        assertFalse(java.util.Arrays.equals(one.mac("access", "abc"), two.mac("report", "abc")));
        assertArrayEquals(first, Base64.getDecoder().decode(Files.readString(file)));
    }

    @Test void corruptedLocalKeyDoesNotGetReplaced() throws Exception {
        Path file = temp.resolve("key");
        Files.writeString(file, "bad");
        assertThrows(IllegalStateException.class, () -> new IaConnectionKey("local", file, "").load());
        assertEquals("bad", Files.readString(file));
    }

    @Test void externalNeverUsesLocalFallback() {
        Path file = temp.resolve("key");
        new IaConnectionKey("local", file, "").load();
        assertThrows(IllegalStateException.class, () -> new IaConnectionKey("external", file, "").load());
        byte[] key = new byte[32];
        assertArrayEquals(key, new IaConnectionKey("external", file, Base64.getEncoder().encodeToString(key)).load());
    }
}
