import { createClient } from "npm:@supabase/supabase-js@2.118.0";
import { staffRecoveryEndpoint } from "../_shared/staff_recovery.ts";
import { changeStaffEmail } from "../_shared/staff_email_change.ts";
import { type Clients, endpoint } from "../_shared/platform.ts";

function assert(value: unknown, message = "Assertion failed"): asserts value {
  if (!value) throw new Error(message);
}
const staffId = "00000000-0000-4000-8000-000000000002";
const adminId = "00000000-0000-4000-8000-000000000001";
Deno.env.set("PUBLIC_SITE_URL", "https://clearance.example.edu");
Deno.env.set("ALLOWED_WEB_ORIGINS", "https://clearance.example.edu");
Deno.env.set(
  "STUDENT_VERIFICATION_SECRET",
  "synthetic-test-secret-with-at-least-32-characters",
);

class Fake {
  calls: { path: string; body: Record<string, unknown>; url: URL }[] = [];
  diagnostics: Record<string, unknown>[] = [];
  fail: string | null = null;
  allowed = true;
  role = "admin";
  revoked = false;
  sessionCurrent = true;
  used = false;
  clients(): Clients {
    const make = () =>
      createClient("https://test.supabase.co", "fixture", {
        auth: {
          persistSession: false,
          autoRefreshToken: false,
          detectSessionInUrl: false,
        },
        global: {
          fetch: async (input, init) => {
            const req = new Request(input, init);
            const url = new URL(req.url);
            const path = url.pathname;
            const body = req.method === "GET" ? {} : await req.json();
            this.calls.push({ path, body, url });
            const json = (value: unknown, status = 200) =>
              Response.json(value, { status });
            if (path === "/rest/v1/staff_account_diagnostics") {
              this.diagnostics.push(body);
              return json(null, 201);
            }
            if (this.fail === path) {
              return json({
                code: "unexpected_failure",
                error_code: "unexpected_failure",
                message: "private provider failure",
                status: 503,
              }, 503);
            }
            if (path === "/rest/v1/rpc/staff_recovery_rate_limit") {
              return json(this.allowed);
            }
            if (path === "/auth/v1/recover") return json({});
            if (path === "/auth/v1/verify") {
              if (this.used) {
                return json({
                  code: "otp_expired",
                  error_code: "otp_expired",
                  msg: "Token has expired or is invalid",
                }, 403);
              }
              this.used = true;
              return json({
                access_token: "synthetic-access-token",
                refresh_token: "synthetic-refresh-token",
                expires_in: 600,
                token_type: "bearer",
                user: { id: staffId, email: "staff@example.invalid" },
              });
            }
            if (path === "/auth/v1/user") {
              return json({ id: adminId, email: "admin@example.invalid" });
            }
            if (path === "/rest/v1/profiles") {
              return json({
                id: adminId,
                role: this.role,
                is_active: true,
                must_change_password: false,
                sessions_revoked_at: this.revoked ? "2026-12-30" : null,
              });
            }
            if (path === "/rest/v1/rpc/staff_session_is_current") {
              return json(this.sessionCurrent);
            }
            if (
              path === "/rest/v1/rpc/prepare_staff_email_change"
            ) {
              return json({ id: "change-id", email: body.p_email });
            }
            if (path === `/auth/v1/admin/users/${staffId}`) {
              return json({ id: staffId, email: body.email });
            }
            throw new Error(`Unexpected test endpoint ${path}`);
          },
        },
      });
    return { admin: make(), passwordClient: make };
  }
  call(body: Record<string, unknown>, admin = false) {
    const request = new Request("https://test.supabase.co/functions/v1/test", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "cf-connecting-ip": "192.0.2.1",
        Origin: "https://clearance.example.edu",
        Authorization: "Bearer fixture",
      },
      body: JSON.stringify(body),
    });
    return admin
      ? endpoint(changeStaffEmail, () => this.clients())(request)
      : staffRecoveryEndpoint(() => this.clients())(request);
  }
}

Deno.test("Public reset normalizes email and uses only configured site, without PKCE", async () => {
  const fake = new Fake();
  const response = await fake.call({
    action: "send",
    email: " Staff@Example.Invalid ",
    redirect_to: "https://evil.invalid",
  });
  assert(response.status === 200);
  const send = fake.calls.find((c) => c.path === "/auth/v1/recover")!;
  assert(
    send.body.email === "staff@example.invalid" && !send.body.code_challenge,
  );
  assert(
    send.url.searchParams.get("redirect_to") ===
      "https://clearance.example.edu/auth/reset-password",
  );
});

Deno.test("Missing public site fails closed and records the configuration cause", async () => {
  const before = Deno.env.get("PUBLIC_SITE_URL")!;
  Deno.env.delete("PUBLIC_SITE_URL");
  try {
    const fake = new Fake();
    assert((await fake.call({ action: "send", email: "staff@example.invalid" })).status === 503);
    assert(fake.diagnostics[0].error_code === "invalid_public_site_url");
    assert(!fake.calls.some((c) => c.path.startsWith("/auth")));
  } finally {
    Deno.env.set("PUBLIC_SITE_URL", before);
  }
});

Deno.test("Fresh-browser recovery and invite hashes reach verifyOtp without an email or verifier", async () => {
  for (const type of ["recovery", "invite"]) {
    const fake = new Fake();
    const response = await fake.call({
      action: "verify",
      token_hash: "synthetic-hash-123456789012345",
      type,
    });
    assert(
      response.status === 200 &&
        response.headers.get("cache-control") === "no-store",
    );
    assert((await response.json()).refresh_token === "synthetic-refresh-token");
    const verify = fake.calls.find((c) => c.path === "/auth/v1/verify")!;
    assert(
      verify.body.type === type &&
        verify.body.token_hash === "synthetic-hash-123456789012345",
    );
    assert(!verify.body.email && !verify.body.code_verifier);
  }
});

Deno.test("Six-digit backup code verifies email with the chosen recovery or invite type", async () => {
  for (const type of ["recovery", "invite"]) {
    const fake = new Fake();
    assert(
      (await fake.call({
        action: "verify",
        email: " Staff@Example.Invalid ",
        code: "012345",
        type,
      })).status === 200,
    );
    const verify = fake.calls.find((c) => c.path === "/auth/v1/verify")!;
    assert(
      verify.body.email === "staff@example.invalid" &&
        verify.body.token === "012345" && verify.body.type === type,
    );
  }
});

Deno.test("Reused/expired links return clear errors; server logs the actual Auth code", async () => {
  const fake = new Fake();
  fake.used = true;
  const response = await fake.call({
    action: "verify",
    token_hash: "synthetic-hash-123456789012345",
    type: "recovery",
  });
  assert(response.status === 400);
  assert(
    (await response.json()).message ===
      "This link has expired. Request a new one.",
  );
  assert(fake.diagnostics[0].error_code === "otp_expired");
  assert(!JSON.stringify(fake.diagnostics).includes("synthetic-hash"));
});

Deno.test("Rate limiting happens before send or verification; failures never expose provider text", async () => {
  const limited = new Fake();
  limited.allowed = false;
  assert(
    (await limited.call({ action: "send", email: "staff@example.invalid" }))
      .status === 429,
  );
  assert(!limited.calls.some((c) => c.path.startsWith("/auth")));
  const failed = new Fake();
  failed.fail = "/auth/v1/recover";
  const response = await failed.call({
    action: "send",
    email: "staff@example.invalid",
  });
  assert(
    response.status === 503 &&
      !(await response.text()).includes("private provider failure"),
  );
  assert(failed.diagnostics[0].error_code === "http_503");
  assert(failed.diagnostics[0].http_status === 503);
});

Deno.test("Admin email change passes normalized address through service RPC and Auth update", async () => {
  const fake = new Fake();
  assert(
    (await fake.call(
      { profile_id: staffId, email: " New@Example.Invalid " },
      true,
    )).status === 200,
  );
  const prepare = fake.calls.find((c) =>
    c.path.endsWith("prepare_staff_email_change")
  )!;
  assert(
    prepare.body.p_actor === adminId &&
      prepare.body.p_email === "new@example.invalid",
  );
  const update = fake.calls.find((c) => c.path.includes("/admin/users/"))!;
  assert(
    update.body.email_confirm === true &&
      update.body.email === "new@example.invalid",
  );
  assert(!update.body.app_metadata);
});

Deno.test("Staff, Registrar, self-change and revoked sessions cannot change an email", async () => {
  for (const role of ["staff", "registrar"]) {
    const fake = new Fake();
    fake.role = role;
    assert(
      (await fake.call(
        { profile_id: staffId, email: "new@example.invalid" },
        true,
      )).status === 403,
    );
    assert(
      !fake.calls.some((c) => c.path.includes("prepare_staff_email_change")),
    );
  }
  const self = new Fake();
  assert(
    (await self.call(
      { profile_id: adminId, email: "new@example.invalid" },
      true,
    )).status === 403,
  );
  const revoked = new Fake();
  revoked.revoked = true;
  revoked.sessionCurrent = false;
  assert(
    (await revoked.call(
      { profile_id: staffId, email: "new@example.invalid" },
      true,
    )).status === 401,
  );
});

Deno.test("Failed email preparation never updates Auth; Auth failure is logged and remains generic", async () => {
  for (
    const path of [
      "/rest/v1/rpc/prepare_staff_email_change",
      `/auth/v1/admin/users/${staffId}`,
    ]
  ) {
    const fake = new Fake();
    fake.fail = path;
    const response = await fake.call({
      profile_id: staffId,
      email: "new@example.invalid",
    }, true);
    assert(
      response.status >= 400 &&
        !(await response.text()).includes("private provider failure"),
    );
    assert(
      ["unexpected_failure", "http_503"].includes(
        String(fake.diagnostics[0].error_code),
      ),
    );
    if (path.includes("prepare_")) {
      assert(!fake.calls.some((c) => c.path.includes("/admin/users/")));
    }
  }
});
