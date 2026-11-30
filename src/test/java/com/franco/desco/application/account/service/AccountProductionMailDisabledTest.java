package com.franco.desco.application.account.service;

import com.franco.desco.application.account.AccountCommands.RequestEmailChange;
import com.franco.desco.application.account.port.out.AccountPersistencePort;
import com.franco.desco.application.auth.port.out.*;
import com.franco.desco.application.shared.*;
import com.franco.desco.application.shared.service.EmailValidationService;
import com.franco.desco.domain.account.AccountModels.EmailChangeIssue;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.*;
import static org.mockito.Mockito.*;

class AccountProductionMailDisabledTest {
    private final AccountPersistencePort db = mock(AccountPersistencePort.class);
    private final PasswordHashPort passwords = mock(PasswordHashPort.class);
    private final OtpPort otp = mock(OtpPort.class);
    private final SecurityMailPort mail = mock(SecurityMailPort.class);
    private final SecurityNotificationPort notifications = mock(SecurityNotificationPort.class);
    private final EmailValidationService email = mock(EmailValidationService.class);
    private final SessionIdentity identity = new SessionIdentity(1L, UUID.randomUUID(), 1, "jwt");
    private final RequestMetadata metadata = new RequestMetadata(UUID.randomUUID(), UUID.randomUUID(), null,
            "127.0.0.1", "/api/mi-cuenta/security/email-change/request", "test", "test", "test", "device");

    private AccountApplicationService service(boolean smtp) {
        return new AccountApplicationService(db, passwords, otp, mail, notifications, smtp, !smtp, email);
    }
    private void prepareIssue() {
        when(otp.generate()).thenReturn(new OtpPort.GeneratedOtp("123456", "otp-hash"));
        when(db.requestEmailChange(identity, metadata, "new@example.test", "otp-hash"))
                .thenReturn(PersistenceResult.ok("OK", new EmailChangeIssue(2L, 3L, 4L, "new@example.test", true)));
    }
    @Test void smtpOffConfirmaConPasswordSinEnviar() {
        prepareIssue();
        when(db.currentPasswordHash(identity, metadata)).thenReturn(PersistenceResult.ok("OK", "hash"));
        when(passwords.matches("current", "hash")).thenReturn(true);
        when(db.confirmEmailChange(identity, metadata, "otp-hash")).thenReturn(PersistenceResult.ok("OK", null));
        var result = service(false).requestEmailChange(new RequestEmailChange("new@example.test", "current"), identity, metadata);
        assertThat(result.codigo()).isEqualTo("CORREO_ACTUALIZADO_SIN_OTP");
        verify(db).confirmEmailChange(identity, metadata, "otp-hash");
        verify(notifications).markResult(4L, "CANCELADO", null);
        verifyNoInteractions(mail);
    }
    @Test void smtpOffPasswordIncorrectoNoIniciaCambio() {
        when(db.currentPasswordHash(identity, metadata)).thenReturn(PersistenceResult.ok("OK", "hash"));
        when(passwords.matches("incorrect", "hash")).thenReturn(false);
        var result = service(false).requestEmailChange(new RequestEmailChange("new@example.test", "incorrect"), identity, metadata);
        assertThat(result.exitoso()).isFalse();
        verify(db, never()).requestEmailChange(any(), any(), anyString(), anyString());
        verify(db, never()).confirmEmailChange(any(), any(), anyString());
        verifyNoInteractions(otp, mail);
    }
    @Test void smtpOnConservaEnvioYConfirmacionManual() {
        prepareIssue();
        var result = service(true).requestEmailChange(new RequestEmailChange("new@example.test"), identity, metadata);
        assertThat(result.codigo()).isEqualTo("CAMBIO_CORREO_SOLICITADO");
        verify(mail).sendEmailChangeCode("new@example.test", "123456");
        verify(db, never()).confirmEmailChange(any(), any(), anyString());
    }
}
