import {
  clientIp,
  identityHash,
  lookupFailure,
  studentAction,
  studentEndpoint,
} from "../_shared/student_identity.ts";
import type { Clients } from "../_shared/platform.ts";
const secret = "test-only-secret-with-more-than-32-characters";
Deno.test("Client IP validation accepts canonical addresses and rejects malformed headers", () => {
  const parse = (ip: string) =>
    clientIp(
      new Request("https://test.invalid", {
        headers: { "cf-connecting-ip": ip },
      }),
    );
  assert(parse("192.0.2.1") === "192.0.2.1");
  assert(parse("2001:0db8:0:0:0:0:0:1") === "[2001:db8::1]");
  for (
    const invalid of [
      "",
      "999.1.1.1",
      "127.1",
      "01.2.3.4",
      "example.com",
      "::gg",
      "192.0.2.1, 192.0.2.2",
      "[::1]:80",
    ]
  ) {
    let rejected = false;
    try {
      parse(invalid);
    } catch {
      rejected = true;
    }
    assert(rejected);
  }
});
function assert(v: unknown) {
  if (!v) throw new Error("Assertion failed");
}
function request(body: unknown) {
  return new Request("https://test.invalid", {
    method: "POST",
    headers: { "cf-connecting-ip": "192.0.2.1" },
    body: JSON.stringify(body),
  });
}
Deno.test("OTP stores only a bound hash and sends through shared email sender", async () => {
  let args: Record<string, unknown> = {};
  let text = "";
  const clients = {
    admin: {
      rpc: (_name: string, a: Record<string, unknown>) => {
        args = a;
        return Promise.resolve({ data: { accepted: true }, error: null });
      },
    },
  } as unknown as Clients;
  const result = await studentAction("send", request({ email: " Student@Example.com " }), clients, {
    secret,
    sender: async (m) => {
      text = m.text;
    },
  });
  const code = text.match(/\b\d{6}\b/)?.[0];
  assert(code);
  assert(args.p_email === "student@example.com");
  assert(
    args.p_code_hash ===
      await identityHash(
        secret,
        "code",
        JSON.stringify([result.verification_id, "student@example.com", "submit", code]),
      ),
  );
  assert(!JSON.stringify(args).includes(`"${code}"`));
});
Deno.test("Public endpoint permits anonymous callers, enforces CORS and redacts lookup failures", async () => {
  const factory = () => {
    throw new Error("PRIVATE DATABASE FAILURE");
  };
  const response = await studentEndpoint("lookup", factory, { secret })(
    request({ reference: "invalid" }),
  );
  assert(response.status === 400 && (await response.json()).message === lookupFailure);
  const cors = await studentEndpoint("send", factory)(
    new Request("https://test.invalid", {
      method: "OPTIONS",
      headers: { origin: "https://evil.invalid" },
    }),
  );
  assert(cors.status === 403);
});
Deno.test("Missing IP and honeypot reject before privileged RPC", async () => {
  let rejected = 0;
  try {
    clientIp(new Request("https://test.invalid", { headers: { "x-forwarded-for": "192.0.2.1" } }));
  } catch {
    rejected++;
  }
  try {
    await studentAction(
      "send",
      request({ website: "bot", email: "a@example.com" }),
      {} as Clients,
      { secret },
    );
  } catch {
    rejected++;
  }
  assert(rejected === 2);
});
Deno.test("Submission forwards token hash and never trusts caller email as verified identity", async () => {
  let args: Record<string, unknown> = {};
  const clients = {
    admin: {
      rpc: (_name: string, a: Record<string, unknown>) => {
        args = a;
        return Promise.resolve({ data: { reference_code: "EVSU-ABCD-EFGH-JKLM" }, error: null });
      },
    },
  } as unknown as Clients;
  const token = "a".repeat(64);
  await studentAction(
    "submit",
    request({ verification_token: token, details: { email: "forged@example.com" } }),
    clients,
    { secret },
  );
  assert(args.p_verification_token_hash === await identityHash(secret, "token", token));
  assert(!("p_email" in args));
});
