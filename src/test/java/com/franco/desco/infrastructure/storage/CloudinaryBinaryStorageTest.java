package com.franco.desco.infrastructure.storage;

import org.junit.jupiter.api.Test;
import org.springframework.mock.env.MockEnvironment;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class CloudinaryBinaryStorageTest {
    @Test void buildsPrivateRawIdentifierWithoutLosingFileExtension() {
        var env=new MockEnvironment().withProperty("app.cloudinary.cloud-name","demo")
                .withProperty("app.cloudinary.api-key","123")
                .withProperty("app.cloudinary.api-secret","test-not-a-real-secret");
        var storage=new CloudinaryBinaryStorage(env);
        assertThat(storage.publicId("exports/123.xlsx")).isEqualTo("desco/prod/exports/123.xlsx");
        assertThat(storage.publicId("gp/test.png")).isEqualTo("desco/prod/gp/test.png");
        assertThatThrownBy(()->storage.publicId("files/../test.pdf")).isInstanceOf(IllegalArgumentException.class);
        assertThatThrownBy(()->storage.publicId("https://example.com/a")).isInstanceOf(IllegalArgumentException.class);
    }
}
