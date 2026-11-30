package com.franco.desco.infrastructure.config;

import com.franco.desco.application.identity.port.out.IdentityProviderPort;
import com.franco.desco.application.shared.service.EmailValidationService;
import com.franco.desco.domain.identity.IdentityModels.DocumentType;
import com.franco.desco.domain.identity.IdentityModels.ProviderData;
import com.franco.desco.domain.identity.IdentityModels.ProviderResult;
import org.junit.jupiter.api.Test;
import org.springframework.mock.env.MockEnvironment;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.*;

class OptionalProviderDiagnosticsTest {
    private final IdentityProviderPort identity = mock(IdentityProviderPort.class);
    private final EmailValidationService email = mock(EmailValidationService.class);
    private final MockEnvironment env = new MockEnvironment()
            .withProperty("app.factiliza.enabled", "true")
            .withProperty("app.factiliza.token", "test-only")
            .withProperty("app.factiliza.probe-dni", "12345678");

    @Test void disabledFactilizaDoesNotConsumeRequests() {
        env.setProperty("app.factiliza.enabled", "false");
        var diagnostics = new OptionalProviderDiagnostics(env, email, identity);
        diagnostics.run(null);
        assertThat(diagnostics.factilizaStatus()).isEqualTo("DISABLED");
        assertThat(diagnostics.queryFactiliza(DocumentType.DNI, "12345678").exito()).isFalse();
        verifyNoInteractions(identity);
    }

    @Test void paymentErrorDisablesUntilNextProcess() {
        when(identity.query(DocumentType.DNI, "12345678")).thenReturn(ProviderResult.error("HTTP_405"));
        var diagnostics = new OptionalProviderDiagnostics(env, email, identity);
        diagnostics.run(null);
        diagnostics.run(null);
        assertThat(diagnostics.factilizaStatus()).isEqualTo("DOWN");
        diagnostics.queryFactiliza(DocumentType.DNI, "87654321");
        verify(identity).query(DocumentType.DNI, "12345678");
        verifyNoMoreInteractions(identity);
    }

    @Test void notFoundDoesNotDisableButTechnicalFailureDoes() {
        when(identity.query(DocumentType.DNI, "12345678")).thenReturn(ProviderResult.success(mock(ProviderData.class)));
        when(identity.query(DocumentType.DNI, "87654321")).thenReturn(ProviderResult.notFound("NOT_FOUND"));
        when(identity.query(DocumentType.DNI, "11111111")).thenReturn(ProviderResult.error("NETWORK_ERROR"));
        var diagnostics = new OptionalProviderDiagnostics(env, email, identity);
        diagnostics.run(null);
        assertThat(diagnostics.factilizaAvailable()).isTrue();
        diagnostics.queryFactiliza(DocumentType.DNI, "87654321");
        assertThat(diagnostics.factilizaAvailable()).isTrue();
        diagnostics.queryFactiliza(DocumentType.DNI, "11111111");
        assertThat(diagnostics.factilizaStatus()).isEqualTo("DOWN");
        diagnostics.queryFactiliza(DocumentType.DNI, "22222222");
        verify(identity, never()).query(DocumentType.DNI, "22222222");
    }
}
