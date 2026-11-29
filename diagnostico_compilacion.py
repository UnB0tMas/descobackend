#!/usr/bin/env python3
"""Compila el proyecto local y notifica fallos antes de que exista Spring Boot.
Uso: py diagnostico_compilacion.py (desde cualquier directorio).
No envía éxito de compilación; la aplicación enviará su propio resultado de arranque.
"""
from pathlib import Path
import json
import os
import re
import smtplib
import ssl
import subprocess
import sys
from email.message import EmailMessage
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parent


def properties():
    result = {}
    for line in (ROOT / 'src/main/resources/application.properties').read_text(encoding='utf-8-sig').splitlines():
        line = line.strip()
        if line and not line.startswith(('#', '!')) and '=' in line:
            key, value = line.split('=', 1)
            result[key.strip()] = value.strip()
    return result


def notify(p, summary):
    if p.get('app.database.environment', 'dev').lower() != 'prod' or p.get('app.brevo.enabled', 'true').lower() != 'true':
        print('[DIAGNOSTIC] Correo de compilación omitido (DEV o Brevo desactivado).')
        return
    sender = p['app.brevo.sender-email']
    target = p.get('app.diagnostics.recipient', 'tresdynx@gmail.com')
    subject = '[DESCO PROD] Error de compilación Maven'
    body = 'Sistema: NO INICIADO. La compilación falló.\n' + summary + '\nConsulte el log Maven completo localmente.'
    def api():
        payload = json.dumps({'sender': {'email': sender, 'name': p.get('app.brevo.sender-name', 'DESCO')},
                              'to': [{'email': target}], 'subject': subject, 'textContent': body}).encode('utf-8')
        req = Request('https://api.brevo.com/v3/smtp/email', data=payload,
                      headers={'api-key': p['app.brevo.api-key'], 'Content-Type': 'application/json'}, method='POST')
        with urlopen(req, timeout=15) as response:
            if response.status != 201:
                raise RuntimeError('API no aceptó el mensaje')
    if p.get('app.brevo.transport', 'smtp').lower() == 'api':
        api()
    else:
        smtp = None
        try:
            smtp = smtplib.SMTP(p.get('app.brevo.smtp-host', 'smtp-relay.brevo.com'), int(p.get('app.brevo.smtp-port', '2525')), timeout=12)
            smtp.ehlo()
            smtp.starttls(context=ssl.create_default_context())
            smtp.ehlo()
            smtp.login(p['app.brevo.smtp-user'], p['app.brevo.smtp-key'])
        except Exception:
            if smtp is not None:
                smtp.close()
            if p.get('app.brevo.api-key'):
                api()
                print('[DIAGNOSTIC] Alerta de compilación aceptada por API.')
                return
            raise
        try:
            msg = EmailMessage()
            msg['From'] = sender
            msg['To'] = target
            msg['Subject'] = subject
            msg.set_content(body)
            smtp.send_message(msg)
        finally:
            smtp.close()
    print('[DIAGNOSTIC] Alerta de compilación aceptada por Brevo.')


def main():
    errors = []
    # No reenviar líneas de log crudas: podrían contener secretos o datos de negocio.
    def remember(line):
        if '[ERROR]' not in line:
            return
        match = re.search(r'([\w$.-]+\.java):\[(\d+),(\d+)\]', line)
        if match:
            location = f'{match.group(1)}:{match.group(2)}:{match.group(3)}'
        else:
            location = 'Maven: error de compilación / resolución de dependencias'
        for label in ('cannot find symbol', 'incompatible types', 'package does not exist', 'cannot be applied', 'unreported exception', 'compilation failure', 'could not resolve dependencies'):
            if label in line.lower():
                location += ' | ' + label
                break
        if location not in errors and len(errors) < 30:
            errors.append(location)
    try:
        cmd = ['cmd.exe', '/d', '/c', 'mvnw.cmd', '-B', '-ntp', '-DskipTests', 'package'] if os.name == 'nt' else ['sh', './mvnw', '-B', '-ntp', '-DskipTests', 'package']
        with subprocess.Popen(cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace') as proc:
            for line in proc.stdout:
                print(line, end='', flush=True)
                remember(line)
            code = proc.wait()
    except OSError as ex:
        code = 1
        errors.append('No se pudo ejecutar Maven: ' + type(ex).__name__)
    if code != 0:
        try:
            notify(properties(), '\n'.join(errors) or f'Maven terminó con código {code}.')
        except Exception as ex:
            print('[DIAGNOSTIC] No se pudo enviar alerta: ' + type(ex).__name__, file=sys.stderr)
    return code


if __name__ == '__main__':
    sys.exit(main())
