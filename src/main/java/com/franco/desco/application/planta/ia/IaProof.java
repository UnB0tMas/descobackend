package com.franco.desco.application.planta.ia;

import org.springframework.stereotype.Component;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Base64;
import java.util.LinkedHashMap;
import java.util.Map;
import java.time.Instant;
import com.franco.desco.application.shared.SessionIdentity;

/** Firma de propósito limitado, independiente de las claves de acceso de DESCO. */
@Component
public final class IaProof {
    private final JsonMapper json;
    private final IaConnectionKey connectionKey;

    public IaProof(JsonMapper json, IaConnectionKey connectionKey) {
        this.json = json;
        this.connectionKey = connectionKey;
    }

    private byte[] mac(String kind, String payload) {
        return connectionKey.mac(kind, payload);
    }

    private Map<String, String> scope(IaTypes.Scope s, SessionIdentity id) {
        return Map.of("sub", id.usuarioId().toString(), "sid", id.sesionPublicaId().toString(),
                "uot", Long.toString(s.uotId()), "convenio", Long.toString(s.convenioId()),
                "predio", Long.toString(s.predioId()), "planta", Long.toString(s.plantaId()),
                "parcela", s.parcelaCultivoId() == null ? "0" : s.parcelaCultivoId().toString());
    }

    public IaTypes.Ticket issue(IaTypes.Scope s, SessionIdentity id) {
        long expiry = Instant.now().getEpochSecond() + 120;
        Map<String, Object> claims = new LinkedHashMap<>(scope(s, id));
        claims.put("aud", "apappss-ia");
        claims.put("exp", expiry);
        var encoder = Base64.getUrlEncoder().withoutPadding();
        String payload = encoder.encodeToString(json.writeValueAsString(claims).getBytes(StandardCharsets.UTF_8));
        return new IaTypes.Ticket(payload + "." + encoder.encodeToString(mac("access", payload)), expiry, connectionKey.mode());
    }

    public JsonNode verify(String proof, IaTypes.Scope s, SessionIdentity id) {
        String[] parts = proof.split("\\.", -1);
        if (parts.length != 2) throw new IllegalArgumentException("Comprobante inválido");
        var decoder = Base64.getUrlDecoder();
        if (!MessageDigest.isEqual(mac("report", parts[0]), decoder.decode(parts[1])))
            throw new IllegalArgumentException("Comprobante inválido");
        JsonNode claims = json.readTree(new String(decoder.decode(parts[0]), StandardCharsets.UTF_8));
        if (!"apappss-ia".equals(claims.path("aud").asString()) || claims.path("exp").asLong() <= Instant.now().getEpochSecond())
            throw new IllegalArgumentException("Comprobante vencido");
        for (var entry : scope(s, id).entrySet()) {
            if (!entry.getValue().equals(claims.path(entry.getKey()).asString()))
                throw new IllegalArgumentException("Ámbito incorrecto");
        }
        if (!claims.path("analisis").asString().matches("[0-9a-f]{32}") || !claims.path("informe").isObject())
            throw new IllegalArgumentException("Resultado inválido");
        return claims;
    }
}
