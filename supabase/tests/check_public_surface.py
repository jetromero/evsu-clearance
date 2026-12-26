"""Non-mutating deployment probes using only the Flutter public configuration.

Never supplies student identities, account IDs, passwords, or worker secrets.
Table probes request zero rows; function probes have no authentication or input.
Prints status codes only, never keys, response bodies, or personal data.
Usage: python supabase/tests/check_public_surface.py
"""
from pathlib import Path
import base64
import json
import urllib.error
import urllib.request
from urllib.parse import urlparse

root = Path(__file__).resolve().parents[2]
values = {}
for line in (root / '.env').read_text(encoding='utf-8').splitlines():
    if '=' in line and not line.lstrip().startswith('#'):
        key, value = line.split('=', 1)
        values[key.strip()] = value.strip().strip('\"\'')
url = values.get('SUPABASE_URL', '').rstrip('/')
key = values.get('SUPABASE_ANON_KEY', '')
if urlparse(url).scheme != 'https' or not key or key.startswith('sb_secret_'):
    raise SystemExit('Configure the public Supabase URL and public key first.')
if not key.startswith('sb_publishable_'):
    try:
        payload = key.split('.')[1]
        claims = json.loads(base64.urlsafe_b64decode(payload + '=' * (-len(payload) % 4)))
        if claims.get('role') != 'anon':
            raise ValueError('Not an anonymous key')
    except (IndexError, ValueError, TypeError):
        raise SystemExit('This check accepts only a public publishable or anon key.') from None

results = []


def probe(label, path, *, function=False, expected=(401, 403), method=None, origin=None, required_setting=None):
    headers = {'apikey': key}
    if function:
        headers['Content-Type'] = 'application/json'
    if origin:
        headers['Origin'] = origin
    # Missing Authorization is deliberate. No handler should act on this call.
    request = urllib.request.Request(url + path, headers=headers,
                                     data=b'{}' if function else None, method=method)
    setting_ok = required_setting is None
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            status = response.status
            if required_setting:
                # Inspect only a public configuration flag, never log the body.
                setting_ok = json.load(response).get(required_setting) is True
    except urllib.error.HTTPError as error:
        status = error.code
        error.close()
    except (urllib.error.URLError, TimeoutError):
        status = 'connection_failed'
    results.append({'check': label, 'status': status, 'passed': status in expected and setting_ok})


probe('Public reference data is reachable', '/rest/v1/student_types?select=code&limit=0', expected=(200,))
probe('Public staff signup is disabled', '/auth/v1/settings', expected=(200,), required_setting='disable_signup')
for table in ['profiles', 'clearance_requests', 'clearance_approvals',
              'exit_survey_responses', 'audit_log', 'notification_log', 'staff_push_tokens',
              'student_email_verifications', 'approval_pins', 'request_attachments',
              'request_comments', 'request_holds', 'completed_comments', 'releases',
              'delegations', 'setup_audit_log']:
    probe('Anonymous table denied: ' + table, '/rest/v1/' + table + '?select=*&limit=0')
for name in ['admin-create-staff', 'admin-set-staff-active', 'admin-reset-staff-password',
             'complete-password-change', 'complete-password-recovery', 'login-alert', 'send-notifications',
             'request-approval-pin', 'cleanup-request-attachments', 'admin-test-email']:
    probe('Unauthenticated function denied: ' + name, '/functions/v1/' + name, function=True)
for name in ['student-send-otp', 'student-verify-otp', 'student-submit-request',
             'student-check-status', 'student-find-references', 'request-attachments',
             'request-approval-pin', 'admin-create-staff']:
    # A denied preflight exits before email, rate counters or privileged clients.
    probe('Untrusted website denied: ' + name, '/functions/v1/' + name,
          method='OPTIONS', origin='https://audit-untrusted.example.invalid', expected=(403,))
print(json.dumps(results, indent=2))
raise SystemExit(0 if all(result['passed'] for result in results) else 1)
