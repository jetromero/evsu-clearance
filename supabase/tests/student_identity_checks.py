import json
import uuid
from concurrent.futures import ThreadPoolExecutor

def run(ctx):
    sql, rpc, check, root = (ctx[k] for k in ('sql','rpc','check','root'))
    sql((root/'supabase/migrations/202612200019_student_email_identity.sql').read_text())
    def call(name, **args): return rpc(name,args,role='service_role')
    def reserve(email='student@example.invalid', ip='a'*64, purpose='submit'):
        ident=str(uuid.uuid4())
        result=call('student_reserve_otp',p_id=ident,p_email=email,p_purpose=purpose,p_code_hash='b'*64,p_ip_hash=ip)
        return ident,result
    for role in ('anon','authenticated'):
        sql('select * from public.student_email_verifications;',role=role,error='permission denied')
        rpc('student_lookup_reference',dict(p_reference='x',p_ip_hash='a'*64,p_device_hash='d'*64),role=role,error='permission denied')
    check(sql("select to_regprocedure('public.get_student_clearance_history(text,date)') is null;")=='t','Old identity lookup removed')
    ident,res=reserve(' Student@Example.Invalid ')
    check(res['email']=='student@example.invalid','Email normalized')
    check('error' in reserve()[1],'Cooldown enforced')
    def verify(code='c'*64, token='d'*64):
        return call('student_verify_otp',p_id=ident,p_email='student@example.invalid',p_purpose='submit',p_code_hash=code,p_token_hash=token,p_ip_hash='a'*64)
    for _ in range(5): check(not verify()['accepted'],'Wrong code rejected')
    check(not verify('b'*64)['accepted'],'Correct code blocked after five failures')
    sql("update public.student_email_verifications set created_at=now()-interval '61 seconds';")
    ident,res=reserve()
    check(verify('b'*64)['accepted'],'Correct code produces token')
    check(not verify('b'*64)['accepted'],'Code cannot be verified twice')
    details={k.removeprefix('p_'):v for k,v in ctx['submit']('VERIFIED-001').items() if k not in ('p_email','p_birthdate','p_device_push_token')}
    args=dict(p_verification_token_hash='d'*64,p_details=json.dumps(details))
    result=rpc('submit_clearance_request',args,role='service_role')
    check(len(result['reference_code'])==19,'Reference has 12 characters in three groups')
    check(sql(f"select email||':'||(birthdate is null)::text from public.clearance_requests where id='{result['request_id']}';")=='student@example.invalid:true','Submission uses verified email and nullable birthdate')
    rpc('submit_clearance_request',args,role='service_role',error='Verify your email again')
    def lookup(ref): return call('student_lookup_reference',p_reference=ref,p_ip_hash='e'*64,p_device_hash='f'*64)
    check(len(lookup(result['reference_code'].lower())['requests'])==1,'Reference lookup ignores case')
    for _ in range(5): check(lookup('wrong')['requests']==[],'Failed lookup counted')
    check(lookup(result['reference_code'])['requests']==[],'Five failures block valid lookup too')
    rpc('student_reserve_otp',dict(p_id=str(uuid.uuid4()),p_email='a@mailinator.com',p_purpose='submit',p_code_hash='b'*64,p_ip_hash='a'*64),role='service_role',error='Temporary email')
    sql("update public.app_settings set value='\"evsu_only\"' where key='student_email_policy';")
    rpc('student_reserve_otp',dict(p_id=str(uuid.uuid4()),p_email='a@gmail.com',p_purpose='submit',p_code_hash='b'*64,p_ip_hash='a'*64),role='service_role',error='allowed EVSU')
    check(reserve('a@evsu.edu.ph')[1]['accepted'],'EVSU policy accepts allowed domain')
