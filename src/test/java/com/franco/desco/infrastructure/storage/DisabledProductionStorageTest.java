package com.franco.desco.infrastructure.storage;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.springframework.mock.env.MockEnvironment;
import org.springframework.mock.web.MockMultipartFile;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.io.IOException;
import static org.assertj.core.api.Assertions.*;

class DisabledProductionStorageTest {
    @TempDir Path temp;
    @Test void disabledProdDoesNotFallBackToDisk() throws Exception {
        Path root=temp.resolve("storage");
        var properties=new LocalStorageProperties(root.toString(), 100000L, Duration.ofHours(24));
        var env=new MockEnvironment().withProperty("app.database.environment","prod")
                .withProperty("app.cloudinary.enabled","false");
        var storage=new LocalBinaryStorage(properties,env);
        assertThat(storage.remote()).isTrue();
        assertThat(storage.enabled()).isFalse();
        storage.probe();
        assertThatThrownBy(()->storage.store("docs/file.pdf",new MockMultipartFile("archivo","file.pdf","application/pdf",new byte[]{1})))
                .isInstanceOf(IOException.class);
        assertThatThrownBy(()->storage.delete("docs/file.pdf")).isInstanceOf(IOException.class);
        assertThat(Files.exists(root)).isFalse();
    }
    @Test void disabledCloudinaryInDevDoesNotDisableLocalStorage() throws Exception {
        var props=new LocalStorageProperties(temp.resolve("dev").toString(),100000L,Duration.ofHours(24));
        var env=new MockEnvironment().withProperty("app.database.environment","dev")
                .withProperty("app.cloudinary.enabled","false");
        var storage=new LocalBinaryStorage(props,env);
        assertThat(storage.enabled()).isTrue();
        assertThat(storage.remote()).isFalse();
        storage.store("docs/file.pdf",new MockMultipartFile("archivo","file.pdf","application/pdf",new byte[]{1}));
        assertThat(Files.exists(temp.resolve("dev/docs/file.pdf"))).isTrue();
    }
}
