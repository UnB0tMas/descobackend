package com.franco.desco.application.planta.ia;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.PropertySource;
import java.nio.file.Path;

@Configuration(proxyBeanMethods = false)
@PropertySource("classpath:ia-connection.properties")
public class IaConnectionConfiguration {
    private static final Logger LOG = LoggerFactory.getLogger(IaConnectionConfiguration.class);

    @Bean
    IaConnectionKey iaConnectionKey(
            @Value("${app.ia.connection.mode}") String mode,
            @Value("${app.ia.connection.key-file}") String file,
            @Value("${app.ia.connection.secret-base64}") String secret) {
        var key = new IaConnectionKey(mode.strip(), Path.of(file), secret);
        try {
            key.load();
            LOG.info(">> IA CONEXION CONFIGURADA modo={} claveDisponible=true", mode);
        } catch (RuntimeException ex) {
            LOG.error(">> IA CONEXION NO DISPONIBLE: revise la configuración local o externa.");
        }
        return key;
    }
}
