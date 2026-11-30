package com.franco.desco.application.shared.service;

import com.franco.desco.application.shared.AppStatus;
import com.franco.desco.application.shared.port.out.EmailValidationPort;
import org.junit.jupiter.api.Test;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import static com.franco.desco.application.shared.port.out.EmailValidationPort.Result.*;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.*;

class EmailValidationServiceTest {
    private final EmailValidationPort provider = mock(EmailValidationPort.class);
    private final AtomicLong clock = new AtomicLong(1);
    private EmailValidationService service(boolean enabled) {
        return new EmailValidationService(provider, enabled, clock::get);
    }
    private void advance(long seconds) { clock.addAndGet(TimeUnit.SECONDS.toNanos(seconds)); }
    private static final String REAL = "real@example.com", FALSE = "test@example.invalid";

    private EmailValidationService active() {
        when(provider.probe(REAL)).thenReturn(VALID);
        when(provider.probe(FALSE)).thenReturn(INVALID);
        var service = service(true);
        service.verifyAtStartup(true, REAL, FALSE);
        assertThat(service.enabled()).isTrue();
        clearInvocations(provider);
        return service;
    }

    @Test void disabledNeverCallsApiEvenWithoutEmail() {
        var service = service(false);
        service.verifyAtStartup(true, REAL, FALSE);
        assertThat(service.required(null)).isNull();
        assertThat(service.ifProvided("test@example.com")).isNull();
        verifyNoInteractions(provider);
    }
    @Test void missingKeySkipsProbeAndValidation() {
        var service = service(true);
        service.verifyAtStartup(false, REAL, FALSE);
        assertThat(service.status()).isEqualTo("DISABLED");
        assertThat(service.required(REAL)).isNull();
        verifyNoInteractions(provider);
    }
    @Test void startupRequiresPositiveAndNegativeResult() {
        var service = service(true);
        when(provider.probe(REAL)).thenReturn(VALID);
        when(provider.probe(FALSE)).thenReturn(UNKNOWN);
        service.verifyAtStartup(true, REAL, FALSE);
        assertThat(service.status()).isEqualTo("RECOVERING");
        assertThat(service.required(REAL).codigo()).isEqualTo("CORREO_VALIDACION_OCUPADA");
        verify(provider).probe(REAL);
        verify(provider).probe(FALSE);
    }
    @Test void startupTechnicalFailureStopsFurtherRequests() {
        var service = service(true);
        when(provider.probe(REAL)).thenReturn(UNAVAILABLE);
        service.verifyAtStartup(true, REAL, FALSE);
        assertThat(service.status()).isEqualTo("RECOVERING");
        assertThat(service.required(REAL).codigo()).isEqualTo("CORREO_VALIDACION_OCUPADA");
        verify(provider).probe(REAL);
        verify(provider).retryAfterMillis();
        verifyNoMoreInteractions(provider);
    }
    @Test void invalidEmailStopsOnlyThatSave() {
        var service = active();
        when(provider.validate("bad@example.com")).thenReturn(INVALID);
        var result = service.<Long>required("BAD@example.com");
        assertThat(result.estado()).isEqualTo(AppStatus.BAD_REQUEST);
        assertThat(result.codigo()).isEqualTo("CORREO_NO_NOTIFICABLE");
        assertThat(service.enabled()).isTrue();
        when(provider.validate("other@example.com")).thenReturn(VALID);
        assertThat(service.required("other@example.com")).isNull();
    }
    @Test void unknownDoesNotClaimNonexistentOrDisableProvider() {
        var service = active();
        when(provider.validate("test@example.com")).thenReturn(UNKNOWN);
        assertThat(service.required("test@example.com")).isNull();
        assertThat(service.enabled()).isTrue();
    }
    @Test void technicalFailureReturnsBusyWhileRecoveryIsPending() {
        var service = active();
        when(provider.validate("test@example.com")).thenReturn(UNAVAILABLE);
        assertThat(service.required("test@example.com").codigo()).isEqualTo("CORREO_VALIDACION_OCUPADA");
        assertThat(service.status()).isEqualTo("RECOVERING");
        assertThat(service.required("other@example.com").codigo()).isEqualTo("CORREO_VALIDACION_OCUPADA");
        assertThat(service.ifProvided("other@example.com").estado()).isEqualTo(AppStatus.CONFLICT);
        service.verifyAtStartup(true, REAL, FALSE);
        assertThat(service.status()).isEqualTo("RECOVERING");
        verify(provider).validate("test@example.com");
        verify(provider).retryAfterMillis();
        verifyNoMoreInteractions(provider);
    }
    @Test void confirmedDeliverabilityProceeds() {
        var service = active();
        when(provider.validate("test@example.com")).thenReturn(VALID);
        assertThat(service.required("TEST@EXAMPLE.COM")).isNull();
        verify(provider).validate("test@example.com");
    }
    @Test void malformedEmailAvoidsExternalCall() {
        var service = active();
        assertThat(service.required("bad-email")).isNotNull();
        verifyNoInteractions(provider);
    }

    @Test void recoveryReactivatesOnlyAfterFreshControls() {
        var service = active();
        when(provider.validate("outage@example.com")).thenReturn(UNAVAILABLE);
        assertThat(service.required("outage@example.com").codigo()).isEqualTo("CORREO_VALIDACION_OCUPADA");
        assertThat(service.enabled()).isFalse();
        service.recoverIfDue();
        advance(59);
        service.recoverIfDue();
        verify(provider, never()).probe(REAL);
        advance(1);
        service.recoverIfDue();
        assertThat(service.enabled()).isTrue();
        verify(provider).probe(REAL);
        verify(provider).probe(FALSE);
        service.recoverIfDue();
        verify(provider, times(1)).probe(REAL);
    }

    @Test void failedRecoveryRemainsDownUntilRestart() {
        var service = active();
        when(provider.validate("outage@example.com")).thenReturn(UNAVAILABLE);
        service.required("outage@example.com");
        when(provider.probe(REAL)).thenReturn(INVALID);
        advance(60);
        service.recoverIfDue();
        assertThat(service.status()).isEqualTo("DOWN");
        advance(3600);
        service.recoverIfDue();
        verify(provider).probe(REAL);
        verify(provider, never()).probe(FALSE);
        assertThat(service.required("other@example.com")).isNull();
    }

    @Test void startupRespectsProviderRetryAfterAndRecovers() {
        var service = service(true);
        when(provider.probe(REAL)).thenReturn(UNAVAILABLE, VALID);
        when(provider.probe(FALSE)).thenReturn(INVALID);
        when(provider.retryAfterMillis()).thenReturn(120_000L);
        service.verifyAtStartup(true, REAL, FALSE);
        advance(60);
        service.recoverIfDue();
        verify(provider, times(1)).probe(REAL);
        advance(60);
        service.recoverIfDue();
        assertThat(service.enabled()).isTrue();
        verify(provider, times(2)).probe(REAL);
    }

    @Test void excessiveRetryAfterDisablesUntilRestart() {
        var service = service(true);
        when(provider.probe(REAL)).thenReturn(UNAVAILABLE);
        when(provider.retryAfterMillis()).thenReturn(3_600_000L);
        service.verifyAtStartup(true, REAL, FALSE);
        assertThat(service.status()).isEqualTo("DOWN");
        advance(7200);
        service.recoverIfDue();
        verify(provider, times(1)).probe(REAL);
    }
    @Test void concurrentValidationReturnsBusyWithoutCallingProviderAgain() throws Exception {
        var service = active();
        var entered = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        when(provider.validate("first@example.com")).thenAnswer(invocation -> {
            entered.countDown();
            if (!release.await(5, TimeUnit.SECONDS)) throw new IllegalStateException("test timeout");
            return VALID;
        });
        try (var executor = Executors.newSingleThreadExecutor()) {
            var pending = executor.submit(() -> service.required("first@example.com"));
            try {
                assertThat(entered.await(5, TimeUnit.SECONDS)).isTrue();
                assertThat(service.required("second@example.com").codigo()).isEqualTo("CORREO_VALIDACION_OCUPADA");
                verify(provider, never()).validate("second@example.com");
            } finally {
                release.countDown();
            }
            assertThat(pending.get(5, TimeUnit.SECONDS)).isNull();
            assertThat(service.enabled()).isTrue();
        }
    }

    @Test void failedRecoveryAllowsNextSaveWithoutProvider() {
        var service = active();
        when(provider.validate("outage@example.com")).thenReturn(UNAVAILABLE);
        assertThat(service.required("outage@example.com").codigo()).isEqualTo("CORREO_VALIDACION_OCUPADA");
        when(provider.probe(REAL)).thenReturn(UNAVAILABLE);
        advance(60);
        service.recoverIfDue();
        assertThat(service.status()).isEqualTo("DOWN");
        assertThat(service.required("outage@example.com")).isNull();
        verify(provider, times(1)).validate("outage@example.com");
        advance(3600);
        service.recoverIfDue();
        verify(provider, times(1)).probe(REAL);
    }

}
