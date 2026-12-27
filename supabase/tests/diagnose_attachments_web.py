"""Check public deployment/CORS; optionally list an existing request without printing its data.

Usage: python supabase/tests/diagnose_attachments_web.py
       python supabase/tests/diagnose_attachments_web.py --check-reference
The optional reference is entered privately, never as a command-line argument.
No upload, email, deletion or secret access. Listing consumes normal rate limits.
"""
import argparse
import getpass
import json
from pathlib import Path
import uuid
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--check-reference', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parents[2]
config = json.loads((root / 'env/web.json').read_text(encoding='utf-8'))
base, key = config['SUPABASE_URL'].rstrip('/'), config['SUPABASE_ANON_KEY']
origin = 'http://localhost:7357'


def probe(path, method, body=None, browser=False):
    headers = {'apikey': key, 'Authorization': 'Bearer ' + key}
    if browser:
        headers['Origin'] = origin
    if method == 'OPTIONS':
        headers.update({'Access-Control-Request-Method': 'POST',
                        'Access-Control-Request-Headers': 'authorization,apikey,content-type,x-client-info'})
    if body is not None:
        headers['Content-Type'] = 'application/json'
    try:
        response = urlopen(Request(base + path, method=method, headers=headers,
                                  data=None if body is None else json.dumps(body).encode()), timeout=20)
    except HTTPError as error:
        response = error
    except URLError:
        print(json.dumps({'path': path, 'result': 'network_unavailable'}))
        return
    with response:
        raw = response.read()
        try:
            result = json.loads(raw) if raw else {}
        except ValueError:
            result = {}
        if not isinstance(result, dict):
            result = {}
        # No response bodies, names, references, file paths or signed URLs printed.
        print(json.dumps({'path': path, 'status': response.status,
                          'allow_origin': response.headers.get('Access-Control-Allow-Origin'),
                          'error_code': result.get('code'),
                          'file_count': len(result['files']) if isinstance(result.get('files'), list) else None,
                          'request_count': len(result['requests']) if isinstance(result.get('requests'), list) else None}))


probe('/functions/v1/request-attachments?action=list', 'OPTIONS', browser=True)
probe('/functions/v1/cleanup-request-attachments', 'POST', {})  # Must return 401.
probe('/rest/v1/request_attachments?select=id&limit=0', 'GET')  # Must deny anon.
probe('/rest/v1/student_service_diagnostics?select=action&limit=0', 'GET')
if args.check_reference:
    reference = getpass.getpass('Existing test request reference (hidden): ').strip()
    if not reference:
        raise SystemExit('No reference entered; skipped.')
    body = {'reference': reference, 'device_id': str(uuid.uuid4())}
    probe('/functions/v1/student-check-status', 'POST', body, browser=True)
    probe('/functions/v1/request-attachments?action=list', 'POST', body, browser=True)
