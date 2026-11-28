package com.franco.desco.adapter.in.web.planta;

import com.franco.desco.adapter.in.security.JwtSessionIdentityResolver;
import com.franco.desco.adapter.in.web.common.*;
import com.franco.desco.adapter.in.web.common.idempotency.IdempotentOperation;
import com.franco.desco.adapter.in.web.openapi.OpenApiConstants;
import com.franco.desco.application.planta.ia.*;
import io.swagger.v3.oas.annotations.Operation;
import io.swagger.v3.oas.annotations.Parameter;
import io.swagger.v3.oas.annotations.security.SecurityRequirement;
import io.swagger.v3.oas.annotations.tags.Tag;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import jakarta.validation.constraints.Positive;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.validation.annotation.Validated;
import org.springframework.web.bind.annotation.*;
import tools.jackson.databind.json.JsonMapper;

@RestController
@RequestMapping("/api/v1/apappss/plantas/{plantaId}/inteligencia")
@Tag(name = "Análisis inteligente de plantas")
@SecurityRequirement(name = OpenApiConstants.BEARER_AUTH)
@Validated
public class E3IaController {
    private final IaService service;
    private final ApiResponseFactory responses;
    private final JwtSessionIdentityResolver identities;
    private final ClientRequestContextResolver metadata;
    private final JsonMapper json;

    public E3IaController(IaService service, ApiResponseFactory responses, JwtSessionIdentityResolver identities,
                          ClientRequestContextResolver metadata, JsonMapper json) {
        this.service = service;
        this.responses = responses;
        this.identities = identities;
        this.metadata = metadata;
        this.json = json;
    }

    @PostMapping("/acceso")
    @Operation(operationId = "apappssIaAutorizar")
    @PreAuthorize("@permissionGuard.has(authentication,'APAPPSS_PREDIOS_EDITAR')")
    public ResponseEntity<ApiResponse<IaTypes.Ticket>> ticket(@PathVariable @Positive long plantaId,
            @RequestParam @Positive long uotId, @RequestParam @Positive long convenioId,
            @RequestParam @Positive long predioId, @RequestParam(required = false) @Positive Long parcelaCultivoId,
            @Parameter(hidden = true) JwtAuthenticationToken auth, @Parameter(hidden = true) HttpServletRequest request) {
        return responses.from(service.ticket(new IaTypes.Scope(uotId, convenioId, predioId, plantaId, parcelaCultivoId),
                identities.resolve(auth), metadata.resolve(request)), request);
    }

    @GetMapping
    @Operation(operationId = "apappssIaListar")
    @PreAuthorize("@permissionGuard.has(authentication,'APAPPSS_PREDIOS_VER')")
    public ResponseEntity<ApiResponse<IaTypes.History>> list(@PathVariable @Positive long plantaId,
            @RequestParam @Positive long uotId, @RequestParam @Positive long convenioId,
            @RequestParam @Positive long predioId, @RequestParam(required = false) @Positive Long parcelaCultivoId,
            @Parameter(hidden = true) JwtAuthenticationToken auth, @Parameter(hidden = true) HttpServletRequest request) {
        return responses.from(service.list(new IaTypes.Scope(uotId, convenioId, predioId, plantaId, parcelaCultivoId),
                identities.resolve(auth), metadata.resolve(request)), request, value -> json.convertValue(value, IaTypes.History.class));
    }

    @PostMapping @IdempotentOperation
    @Operation(operationId = "apappssIaRegistrar")
    @PreAuthorize("@permissionGuard.has(authentication,'APAPPSS_PREDIOS_EDITAR')")
    public ResponseEntity<ApiResponse<IaTypes.Registered>> save(@PathVariable @Positive long plantaId,
            @RequestParam @Positive long uotId, @RequestParam @Positive long convenioId,
            @RequestParam @Positive long predioId, @RequestParam(required = false) @Positive Long parcelaCultivoId,
            @Valid @RequestBody IaTypes.Review body, @Parameter(hidden = true) JwtAuthenticationToken auth,
            @Parameter(hidden = true) HttpServletRequest request) {
        return responses.from(service.save(new IaTypes.Scope(uotId, convenioId, predioId, plantaId, parcelaCultivoId),
                body, identities.resolve(auth), metadata.resolve(request)), request, value -> json.convertValue(value, IaTypes.Registered.class));
    }
}
