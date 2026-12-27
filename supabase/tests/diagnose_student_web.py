"""Read-only checks: public configuration counts and browser preflights; no mail."""
import json
from pathlib import Path
from urllib.request import Request, urlopen
from urllib.error import HTTPError
root = Path(__file__).resolve().parents[2]
config = json.loads((root/'env/web.json').read_text())
url, key = config['SUPABASE_URL'].rstrip('/'), config['SUPABASE_ANON_KEY']
for path in [
    '/rest/v1/programs?select=id&is_active=eq.true',
    '/rest/v1/departments?select=id&is_active=eq.true',
    '/rest/v1/programs?select=id,code,name,departments!inner(is_active)&is_active=eq.true&departments.is_active=eq.true&order=name.asc',
    '/rest/v1/academic_terms?select=id&accepts_requests=eq.true',
    '/rest/v1/document_types?select=id&is_active=eq.true',
    '/rest/v1/clearance_purposes?select=id&is_active=eq.true',
    '/functions/v1/student-send-otp', '/functions/v1/student-verify-otp',
]:
    edge = '/functions/' in path
    headers = {'apikey': key, 'Origin': 'http://localhost:7357'}
    if edge:
        headers.update({'Access-Control-Request-Method':'POST',
                        'Access-Control-Request-Headers':'authorization,apikey,content-type,x-client-info'})
    try:
        with urlopen(Request(url+path, headers=headers, method='OPTIONS' if edge else 'GET'), timeout=20) as r:
            data = r.read()
            print(json.dumps({'path':path, 'status':r.status,
                              'allow_origin':r.headers.get('Access-Control-Allow-Origin'),
                              'rows':None if edge else len(json.loads(data))}))
    except HTTPError as e:
        print(json.dumps({'path':path, 'status':e.code, 'allow_origin':e.headers.get('Access-Control-Allow-Origin')}))
