import { corsForOrigin, type Clients } from "../_shared/platform.ts";
import { studentEndpoint } from "../_shared/student_identity.ts";
import { EmailError } from "../_shared/email.ts";
function assert(v: unknown) { if (!v) throw new Error("Assertion failed"); }
Deno.test("Development CORS is exact, loopback-only, separate and opt-in", () => {
  const prod = "https://clearance.example.edu";
  const dev = "http://localhost:7357,http://evil.invalid,*,https://localhost:7357";
  assert(corsForOrigin("http://localhost:7357", prod, dev)?.["Access-Control-Allow-Origin"] === "http://localhost:7357");
  assert(corsForOrigin(prod, prod, dev)?.["Access-Control-Allow-Origin"] === prod);
  for (const value of ["http://localhost:7358", "http://evil.invalid", "https://localhost:7357", "null"]) {
    assert(corsForOrigin(value, prod, dev) === null);
  }
  assert(corsForOrigin("http://localhost:7357", prod, "") === null);
});
Deno.test("Private diagnostics classify failure without leaking email, code or provider details", async () => {
  for (const mode of ["secret", "ip", "rpc", "email"]) {
    const logs: unknown[] = [];
    const clients = { admin: { rpc: (name: string, args: unknown) => {
      if (name === "record_student_service_failure") { logs.push(args); return Promise.resolve({error:null}); }
      if (name === "student_endpoint_rate_limit") return Promise.resolve(mode === "rpc"
        ? {error:{code:"PGRST202",message:"private database details"}} : {data:true,error:null});
      return Promise.resolve({data:{accepted:true},error:null});
    } } } as unknown as Clients;
    const handler = studentEndpoint("send", () => clients, {
      secret: mode === "secret" ? "" : "test-only-verification-secret-at-least-32",
      sender: async () => { throw new EmailError("missing_RESEND_API_KEY"); },
    });
    const response = await handler(new Request("https://test.invalid", {
      method:"POST", headers:mode === "ip" ? {} : {"cf-connecting-ip":"192.0.2.1"},
      body:JSON.stringify({email:"private@example.invalid"}),
    }));
    assert(response.status === 503);
    const publicBody = await response.text();
    assert(!/RESEND|PGRST|private|managed_ip/.test(publicBody));
    assert(logs.length === 1);
    const saved = JSON.stringify(logs);
    assert(!saved.includes("private@example.invalid") && !saved.includes("192.0.2.1"));
    assert(saved.includes({secret:"missing_or_short_verification_secret",ip:"missing_or_invalid_managed_ip",rpc:"PGRST202",email:"missing_RESEND_API_KEY"}[mode]!));
  }
});
