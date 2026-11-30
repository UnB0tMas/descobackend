package com.franco.desco.application.auth.service;

import com.franco.desco.application.auth.command.LoginCommand;
import com.franco.desco.application.auth.port.out.*;
import com.franco.desco.application.shared.RequestMetadata;
import com.franco.desco.domain.auth.*;
import org.junit.jupiter.api.Test;
import java.time.Instant;
import java.util.Optional;
import java.util.UUID;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.*;

class AuthProductionMailDisabledTest {
    private final AuthPersistencePort db = mock(AuthPersistencePort.class);
    private final PasswordHashPort passwords = mock(PasswordHashPort.class);
    private final DeviceFingerprintPort device = mock(DeviceFingerprintPort.class);
    private final OtpPort otp = mock(OtpPort.class);
    private final RefreshTokenPort refresh = mock(RefreshTokenPort.class);
    private final SecurityMailPort mail = mock(SecurityMailPort.class);
    private final SecurityNotificationPort notifications = mock(SecurityNotificationPort.class);
    private final AccessTokenPort access = mock(AccessTokenPort.class);
    private final AuthApplicationService service = new AuthApplicationService(db, passwords, device,
            otp, refresh, mail, notifications, access, false, false, true);
    private final RequestMetadata metadata = new RequestMetadata(UUID.randomUUID(), UUID.randomUUID(),
            null, "127.0.0.1", "/api/auth/login", "test", "test", "test", "device");

    private void credential(boolean valid, String next) {
        when(db.findCredential("admin")).thenReturn(Optional.of(new Credential(1L, "hash")));
        when(passwords.matches("password", "hash")).thenReturn(valid);
        when(db.registerCredentialResult(any())).thenReturn(new LoginDecision(next, true, true, "OK"));
        when(device.fingerprint(metadata)).thenReturn("device-hash");
    }

    @Test void adminConPasswordValidoCompletaLoginSinCorreo() {
        credential(true, "SEGUNDO_FACTOR");
        UUID session = UUID.randomUUID();
        when(otp.generate()).thenReturn(new OtpPort.GeneratedOtp("123456", "otp-hash"));
        when(otp.hash("123456")).thenReturn("otp-hash");
        when(db.requestTwoFactor(any())).thenReturn(new OtpIssue(2L, 3L, "admin@example.test", true, true, "OK"));
        when(refresh.generate()).thenReturn(new RefreshTokenPort.PendingRefreshToken("secret", "refresh-hash"));
        when(db.verifyTwoFactor(any())).thenReturn(new SessionState(4L, session, Instant.now().plusSeconds(3600), false, true, "OK"));
        AccessContext context = new AccessContext(null, null, null, null);
        when(db.accessContext(1L, session)).thenReturn(new AuthPersistencePort.AccessContextResult(true, "OK", context));
        when(access.issue(context)).thenReturn(new AccessTokenPort.IssuedAccessToken("access", Instant.now().plusSeconds(300)));
        when(refresh.compose(session, "secret")).thenReturn("refresh");
        var result = service.login(new LoginCommand("admin", "password"), metadata);
        assertThat(result.exitoso()).isTrue();
        assertThat(result.codigo()).isEqualTo("LOGIN_EXITOSO");
        verify(db).verifyTwoFactor(any());
        verify(notifications).markResult(3L, "CANCELADO", null);
        verifyNoInteractions(mail);
    }

    @Test void passwordIncorrectoNoEmiteOtpNiCreaSesion() {
        credential(false, "SEGUNDO_FACTOR");
        var result = service.login(new LoginCommand("admin", "password"), metadata);
        assertThat(result.exitoso()).isFalse();
        verify(db, never()).requestTwoFactor(any());
        verify(db, never()).verifyTwoFactor(any());
        verify(db, never()).createSession(any());
        verifyNoInteractions(otp, mail);
    }

    @Test void correoNoVerificadoContinuaPorPaTrasPasswordValido() {
        credential(true, "VALIDAR_CORREO");
        when(db.registerCredentialResult(any())).thenReturn(
                new LoginDecision("VALIDAR_CORREO", true, true, "OK"),
                new LoginDecision("SEGUNDO_FACTOR", true, true, "OK"));
        UUID session = UUID.randomUUID();
        when(otp.generate()).thenReturn(new OtpPort.GeneratedOtp("123456", "otp-hash"));
        when(otp.hash("123456")).thenReturn("otp-hash");
        when(db.requestEmailVerification(any())).thenReturn(new OtpIssue(5L, 6L, "admin@example.test", true, true, "OK"));
        when(db.verifyEmail(any())).thenReturn(new AuthPersistencePort.ProcedureResult(true, "OK"));
        when(db.requestTwoFactor(any())).thenReturn(new OtpIssue(2L, 3L, "admin@example.test", true, true, "OK"));
        when(refresh.generate()).thenReturn(new RefreshTokenPort.PendingRefreshToken("secret", "refresh-hash"));
        when(db.verifyTwoFactor(any())).thenReturn(new SessionState(4L, session, Instant.now().plusSeconds(3600), false, true, "OK"));
        AccessContext context = new AccessContext(null, null, null, null);
        when(db.accessContext(1L, session)).thenReturn(new AuthPersistencePort.AccessContextResult(true, "OK", context));
        when(access.issue(context)).thenReturn(new AccessTokenPort.IssuedAccessToken("access", Instant.now().plusSeconds(300)));
        when(refresh.compose(session, "secret")).thenReturn("refresh");
        var result = service.login(new LoginCommand("admin", "password"), metadata);
        assertThat(result.exitoso()).isTrue();
        verify(db).verifyEmail(any());
        verify(notifications).markResult(6L, "CANCELADO", null);
        verifyNoInteractions(mail);
    }
}
