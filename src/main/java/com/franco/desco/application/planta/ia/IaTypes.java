package com.franco.desco.application.planta.ia;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;
import java.util.List;

public final class IaTypes {
    private IaTypes() {}
    public record Scope(long uotId, long convenioId, long predioId, long plantaId, Long parcelaCultivoId) {}
    public record Ticket(String token, long expiraEn, String modoConexion) {}
    public record HistoryItem(String analisisId, String modo, String resultado, String fechaRegistro, Long usuarioId) {}
    public record History(List<HistoryItem> items) {}
    public record Registered(String analisisId) {}
    public record Review(@NotBlank @Size(max=2000000) String comprobante,
                         @NotBlank @Size(max=12000) String resultado,
                         @Size(max=5) List<@NotNull @Positive Long> archivoIds) {}
}
