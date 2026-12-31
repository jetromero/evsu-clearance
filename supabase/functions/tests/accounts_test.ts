// The real Supabase SDK talks to this in-memory HTTP fake. No credentials,
// outbound network access, live accounts, or deployed project are used.
import { createClient } from "npm:@supabase/supabase-js@2.118.0";
import { completePasswordChange, createStaff, setStaffActive } from "../_shared/handlers.ts";
import {
  completePasswordRecovery,
  resetStaffPassword,
} from "../_shared/recovery.ts";
import { type Clients, endpoint } from "../_shared/platform.ts";

Deno.env.set("PUBLIC_SITE_URL", "https://clearance.example.edu");
const passwordResetRedirect = "https://clearance.example.edu/auth/reset-password";

const ids = {
  admin: "00000000-0000-4000-8000-000000000001",
  staff: "00000000-0000-4000-8000-000000000002",
  registrar: "00000000-0000-4000-8000-000000000003",
  created: "00000000-0000-4000-8000-000000000004",
  position: "00000000-0000-4000-8000-000000000010",
  department: "00000000-0000-4000-8000-000000000020",
};

// Tokens only accepted by this fake Auth server; signature verification is tested
// by rejecting everything except its explicit allowlist (including forged AMR).
function recoveryToken(role: "admin" | "staff" | "registrar", method = "recovery") {
  return btoa("{}") + "." + btoa(JSON.stringify({ sub: ids[role], amr: [{ method }] })) +
    ".test-signature";
}

function assert(condition: unknown, message = "Assertion failed"): asserts condition {
  if (!condition) throw new Error(message);
}

type Row = Record<string, unknown>;
class FakePlatform {
  profiles: Row[] = [
    {
      id: ids.admin,
      email: "admin@example.invalid",
      role: "admin",
      is_active: true,
      must_change_password: false,
    },
    {
      id: ids.staff,
      email: "staff@example.invalid",
      role: "staff",
      is_active: true,
      must_change_password: true,
    },
    {
      id: ids.registrar,
      email: "registrar@example.invalid",
      role: "registrar",
      is_active: true,
      must_change_password: false,
    },
  ];
  operations: string[] = [];
  createdPassword = "";
  currentPassword = "Temporary123!";
  departmentScoped = false;
  positionActive = true;
  allowedDomains: unknown = ["example.invalid"];
  failDomainLookup = false;
  failInsert = false;
  failProfileUpdate = false;
  failPassword = false;
  failBan = false;
  failDelete = false;
  failEmail = false;
  sentEmail = "";
  sentRedirect = "";
  clientCounter = 0;

  clients(): Clients {
    const make = (key: string) =>
      createClient("https://unit-test.supabase.co", key, {
        auth: {
          persistSession: false,
          autoRefreshToken: false,
          detectSessionInUrl: false,
          storageKey: `test-${crypto.randomUUID()}-${this.clientCounter++}`,
        },
        global: { fetch: (input, init) => this.fetch(new Request(input, init)) },
      });
    return { admin: make("service-test-key"), passwordClient: () => make("public-test-key") };
  }

  async fetch(req: Request): Promise<Response> {
    const url = new URL(req.url);
    const path = url.pathname;
    if (path === "/rest/v1/staff_account_diagnostics") return Response.json(null, { status: 201 });
    const method = req.method;
    const rawBody = method === "GET" || method === "DELETE" ? "" : await req.text();
    const body = rawBody ? JSON.parse(rawBody) : {};
    const json = (data: unknown, status = 200) =>
      new Response(JSON.stringify(data), {
        status,
        headers: { "Content-Type": "application/json" },
      });
    if (path === "/rest/v1/app_settings") {
      return this.failDomainLookup
        ? json({ message: "private database error" }, 500)
        : json({ value: this.allowedDomains });
    }
    if (path.startsWith("/rest/v1/") || path.startsWith("/auth/v1/admin/")) {
      assert(
        req.headers.get("apikey") === "service-test-key",
        "Privileged calls must use the service key",
      );
      assert(
        req.headers.get("authorization") === "Bearer service-test-key",
        "Caller JWT must never replace service authorization",
      );
    }
    if (path === "/auth/v1/user" && method === "GET") {
      const token = req.headers.get("authorization")?.replace("Bearer ", "");
      const recoveredRole = (["admin", "staff", "registrar"] as const).find(
        (role) => token === recoveryToken(role) || token === recoveryToken(role, "invite"),
      );
      const actor = recoveredRole ?? token as keyof typeof ids;
      const profile = this.profiles.find((p) => p.id === ids[actor]);
      return profile
        ? json({ id: profile.id, email: profile.email })
        : json({ message: "Invalid token" }, 401);
    }
    if (path === "/auth/v1/admin/users" && method === "POST") {
      this.operations.push("create-auth");
      this.createdPassword = body.password;
      return json({ id: ids.created, email: body.email });
    }
    if (path.startsWith("/auth/v1/admin/users/") && method === "GET") {
      const profile = this.profiles.find((p) => p.id === path.split("/").pop());
      return profile
        ? json({ id: profile.id, email: `auth-${profile.email}` })
        : json({ message: "missing" }, 404);
    }
    if (path === "/auth/v1/recover") {
      assert(req.headers.get("apikey") === "service-test-key");
      assert(!body.code_challenge, "Admin email must not depend on an Admin device PKCE verifier");
      this.operations.push("send-recovery-email");
      this.sentEmail = body.email;
      this.sentRedirect = url.searchParams.get("redirect_to") ?? "";
      return this.failEmail ? json({ message: "private SMTP failure" }, 500) : json({});
    }
    if (path.startsWith("/auth/v1/admin/users/") && method === "DELETE") {
      this.operations.push("delete-auth");
      return this.failDelete ? json({ message: "failed" }, 500) : json({});
    }
    if (path.startsWith("/auth/v1/admin/users/") && method === "PUT") {
      if (typeof body.password === "string") {
        this.operations.push("recover-password");
        if (this.failPassword) return json({ message: "password failed" }, 422);
        this.currentPassword = body.password;
        return json({ id: path.split("/").pop() });
      }
      this.operations.push(body.ban_duration === "none" ? "unban" : "ban");
      return this.failBan ? json({ message: "failed" }, 500) : json({ id: path.split("/").pop() });
    }
    if (path === "/auth/v1/token") {
      this.operations.push("verify-password");
      const user = this.profiles.find((p) => p.email === body.email);
      if (!user || body.password !== this.currentPassword) {
        return json({ message: "Invalid credentials" }, 400);
      }
      return json({
        access_token: "verified-password-session",
        refresh_token: "test-refresh",
        token_type: "bearer",
        expires_in: 3600,
        user: { id: user.id, email: user.email },
      });
    }
    if (path === "/auth/v1/user" && method === "PUT") {
      this.operations.push("change-password");
      if (this.failPassword) return json({ message: "weak password" }, 422);
      this.currentPassword = body.password;
      return json({ id: ids.staff, email: "staff@example.invalid" });
    }
    if (path === "/auth/v1/logout") {
      this.operations.push("logout-verifier");
      return json({});
    }
    const matches = (row: Row) =>
      Array.from(url.searchParams.entries()).every(([key, value]) => {
        if (value.startsWith("eq.")) return String(row[key]) === value.slice(3);
        if (value.startsWith("in.(")) {
          return value.slice(4, -1).split(",").includes(String(row[key]));
        }
        return true;
      });
    const selected = (rows: Row[]) =>
      req.headers.get("accept")?.includes("vnd.pgrst.object") ? json(rows[0] ?? null) : json(rows);
    if (path === "/rest/v1/profiles") {
      if (method === "GET") return selected(this.profiles.filter(matches));
      if (method === "POST") {
        this.operations.push("insert-profile");
        if (this.failInsert) return json({ message: "insert failed" }, 400);
        this.profiles.push(body);
        return json(null, 201);
      }
      if (method === "PATCH") {
        this.operations.push(
          "must_change_password" in body
            ? "clear-password-flag"
            : body.is_active
            ? "activate-profile"
            : "deactivate-profile",
        );
        if (this.failProfileUpdate) return json({ message: "update failed" }, 400);
        const rows = this.profiles.filter(matches);
        rows.forEach((p) => Object.assign(p, body));
        return selected(rows);
      }
    }
    if (path === "/rest/v1/positions") {
      return selected([
        {
          id: ids.position,
          is_active: this.positionActive,
          is_department_scoped: this.departmentScoped,
        },
      ].filter(matches));
    }
    if (path === "/rest/v1/departments") {
      return selected([
        { id: ids.department, is_active: true },
      ].filter(matches));
    }
    throw new Error(`Unexpected test HTTP call: ${method} ${path}`);
  }
}

function call(fake: FakePlatform, action: typeof createStaff, body: Row, token = "admin") {
  return endpoint(action, () => fake.clients())(
    new Request("https://function.test", {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: JSON.stringify(body),
    }),
  );
}
const staffInput = {
  full_name: "Test Signatory",
  email: " TEST@example.invalid ",
  role: "staff",
  position_id: ids.position,
  department_id: null,
};
const passwordInput = { current_password: "Temporary123!", new_password: "MyNewPassword123!" };

Deno.test("Disallowed staff domains are rejected before Auth creation, including subdomain tricks", async () => {
  for (const email of ["a@other.invalid", "a@sub.example.invalid", "a@example.invalid.other"]) {
    const fake = new FakePlatform();
    const response = await call(fake, createStaff, { ...staffInput, email });
    assert(response.status === 400 && fake.operations.length === 0);
  }
});

Deno.test("Missing or unreadable staff domain policy fails closed without creating an account", async () => {
  for (const fail of [false, true]) {
    const fake = new FakePlatform();
    fake.allowedDomains = null;
    fake.failDomainLookup = fail;
    const response = await call(fake, createStaff, staffInput);
    assert(response.status === 503 && fake.operations.length === 0);
    assert(!(await response.text()).includes("private database"));
  }
});

Deno.test("missing/invalid tokens never create accounts", async () => {
  let factoryCalled = false;
  const response = await endpoint(createStaff, () => {
    factoryCalled = true;
    return new FakePlatform().clients();
  })(
    new Request("https://function.test", { method: "POST", body: "{}" }),
  );
  assert(response.status === 401 && !factoryCalled);
  const fake = new FakePlatform();
  assert((await call(fake, createStaff, staffInput, "forged-token")).status === 401);
  assert(fake.operations.length === 0);
});

Deno.test("staff, Registrar, inactive Admin and first-login Admin cannot create accounts", async () => {
  for (const token of ["staff", "registrar"]) {
    const fake = new FakePlatform();
    assert((await call(fake, createStaff, staffInput, token)).status === 403);
    assert(fake.operations.length === 0);
  }
  for (const field of ["is_active", "must_change_password"]) {
    const fake = new FakePlatform();
    fake.profiles[0][field] = field !== "is_active";
    assert((await call(fake, createStaff, staffInput)).status === 403);
    assert(fake.operations.length === 0);
  }
});

Deno.test("Admin creates a staff account with a random temporary password and mandatory setup", async () => {
  const fake = new FakePlatform();
  const response = await call(fake, createStaff, staffInput);
  const result = await response.json();
  assert(response.status === 200 && response.headers.get("Cache-Control") === "no-store");
  assert(
    result.temporary_password === fake.createdPassword && result.temporary_password.length >= 24,
  );
  const profile = fake.profiles.find((p) => p.id === ids.created)!;
  assert(
    profile.email === "test@example.invalid" && profile.role === "staff" &&
      profile.must_change_password === true,
  );
  assert(!("password" in profile) && !("temporary_password" in profile));
  const second = new FakePlatform();
  await call(second, createStaff, staffInput);
  assert(second.createdPassword !== fake.createdPassword);
});

Deno.test("Admin may create a Registrar but cannot create an Admin through the function", async () => {
  const fake = new FakePlatform();
  assert(
    (await call(fake, createStaff, { ...staffInput, role: "registrar", position_id: null }))
      .status === 200,
  );
  const denied = new FakePlatform();
  assert((await call(denied, createStaff, { ...staffInput, role: "admin" })).status === 400);
  assert(denied.operations.length === 0);
});

Deno.test("Department Head requires an active department; inactive positions are rejected", async () => {
  const fake = new FakePlatform();
  fake.departmentScoped = true;
  assert((await call(fake, createStaff, staffInput)).status === 400);
  assert(fake.operations.length === 0);
  assert(
    (await call(fake, createStaff, { ...staffInput, department_id: ids.department })).status ===
      200,
  );
  const inactive = new FakePlatform();
  inactive.positionActive = false;
  assert((await call(inactive, createStaff, staffInput)).status === 400);
});

Deno.test("profile insertion failure removes the new Auth account and never returns its password", async () => {
  const fake = new FakePlatform();
  fake.failInsert = true;
  const response = await call(fake, createStaff, staffInput);
  assert(response.status === 500);
  assert(fake.operations.join(",") === "create-auth,insert-profile,delete-auth");
  assert(!(await response.text()).includes(fake.createdPassword));
});

Deno.test("failed cleanup attempts to ban the incomplete Auth account", async () => {
  const fake = new FakePlatform();
  fake.failInsert = true;
  fake.failDelete = true;
  assert((await call(fake, createStaff, staffInput)).status === 500);
  assert(fake.operations.at(-1) === "ban");
});

Deno.test("deactivation disables data first; reactivation restores Auth before data", async () => {
  const fake = new FakePlatform();
  assert(
    (await call(fake, setStaffActive, { profile_id: ids.staff, is_active: false })).status === 200,
  );
  assert(fake.operations.join(",") === "deactivate-profile,ban");
  assert(fake.profiles[1].is_active === false);
  fake.operations = [];
  assert(
    (await call(fake, setStaffActive, { profile_id: ids.staff, is_active: true })).status === 200,
  );
  assert(fake.operations.join(",") === "unban,activate-profile");
  assert(Boolean(fake.profiles[1].is_active) && fake.profiles[1].must_change_password === true);
});

Deno.test("failed Auth ban keeps data access disabled, and repeated deactivation finishes safely", async () => {
  const fake = new FakePlatform();
  fake.failBan = true;
  assert(
    (await call(fake, setStaffActive, { profile_id: ids.staff, is_active: false })).status === 503,
  );
  assert(fake.profiles[1].is_active === false);
  fake.failBan = false;
  assert(
    (await call(fake, setStaffActive, { profile_id: ids.staff, is_active: false })).status === 200,
  );
});

Deno.test("failed unban never enables data access", async () => {
  const fake = new FakePlatform();
  fake.failBan = true;
  fake.profiles[1].is_active = false;
  assert(
    (await call(fake, setStaffActive, { profile_id: ids.staff, is_active: true })).status === 503,
  );
  assert(fake.profiles[1].is_active === false && !fake.operations.includes("activate-profile"));
});

Deno.test("non-Admins cannot toggle staff; no caller can toggle an Admin account", async () => {
  for (const token of ["staff", "registrar"]) {
    const fake = new FakePlatform();
    assert(
      (await call(fake, setStaffActive, { profile_id: ids.staff, is_active: false }, token))
        .status === 403,
    );
    assert(fake.operations.length === 0);
  }
  const fake = new FakePlatform();
  assert(
    (await call(fake, setStaffActive, { profile_id: ids.admin, is_active: false })).status === 403,
  );
});

Deno.test("password setup verifies current credentials before updating password and clearing the gate", async () => {
  const fake = new FakePlatform();
  const response = await call(fake, completePasswordChange, {
    ...passwordInput,
    profile_id: ids.admin,
  }, "staff");
  assert(response.status === 200);
  assert(
    fake.operations.join(",") ===
      "verify-password,change-password,clear-password-flag,logout-verifier",
    fake.operations.join(","),
  );
  assert(
    fake.profiles[1].must_change_password === false &&
      fake.currentPassword === passwordInput.new_password,
  );
});

Deno.test("wrong current password, same password and weak password cannot clear the gate", async () => {
  for (
    const input of [
      { ...passwordInput, current_password: "wrong" },
      { ...passwordInput, new_password: passwordInput.current_password },
      { ...passwordInput, new_password: "weak" },
    ]
  ) {
    const fake = new FakePlatform();
    assert((await call(fake, completePasswordChange, input, "staff")).status === 400);
    assert(
      fake.profiles[1].must_change_password === true &&
        !fake.operations.includes("clear-password-flag"),
    );
  }
});

Deno.test("Auth password failure leaves mandatory setup enabled", async () => {
  const fake = new FakePlatform();
  fake.failPassword = true;
  assert((await call(fake, completePasswordChange, passwordInput, "staff")).status === 400);
  assert(
    fake.profiles[1].must_change_password === true &&
      !fake.operations.includes("clear-password-flag"),
  );
});

Deno.test("profile update failure after password change gives recovery instructions and stays gated", async () => {
  const fake = new FakePlatform();
  fake.failProfileUpdate = true;
  const response = await call(fake, completePasswordChange, passwordInput, "staff");
  assert(
    response.status === 503 && (await response.text()).includes("Sign in with the new password"),
  );
  assert(
    fake.currentPassword === passwordInput.new_password &&
      fake.profiles[1].must_change_password === true,
  );
});

Deno.test("inactive accounts cannot change password; completed setup is not repeated", async () => {
  const fake = new FakePlatform();
  fake.profiles[1].is_active = false;
  assert((await call(fake, completePasswordChange, passwordInput, "staff")).status === 403);
  fake.profiles[1].is_active = true;
  fake.profiles[1].must_change_password = false;
  assert((await call(fake, completePasswordChange, passwordInput, "staff")).status === 409);
  assert(fake.operations.length === 0);
});

Deno.test("Admin reset sends only to the Auth address and fixed redirect, preserving existing password and flag", async () => {
  for (const id of [ids.staff, ids.registrar]) {
    const fake = new FakePlatform();
    const before = JSON.stringify(fake.profiles);
    const response = await call(fake, resetStaffPassword, {
      profile_id: id,
      email: "attacker@example.invalid",
      redirect_to: "https://evil.invalid",
    });
    assert(response.status === 200 && (await response.json()).sent === true);
    assert(
      fake.sentEmail ===
        (id === ids.staff ? "auth-staff@example.invalid" : "auth-registrar@example.invalid"),
    );
    assert(fake.sentRedirect === passwordResetRedirect);
    assert(fake.operations.join(",") === "send-recovery-email");
    assert(JSON.stringify(fake.profiles) === before && fake.currentPassword === "Temporary123!");
  }
});

Deno.test("Staff, Registrar, recovery Admin, inactive Admin and first-login Admin cannot send setup emails", async () => {
  for (
    const token of ["staff", "registrar", recoveryToken("admin"), recoveryToken("admin", "invite")]
  ) {
    const fake = new FakePlatform();
    assert((await call(fake, resetStaffPassword, { profile_id: ids.staff }, token)).status === 403);
    assert(fake.operations.length === 0);
  }
  for (const field of ["is_active", "must_change_password"]) {
    const fake = new FakePlatform();
    fake.profiles[0][field] = field !== "is_active";
    assert((await call(fake, resetStaffPassword, { profile_id: ids.staff })).status === 403);
    assert(fake.operations.length === 0);
  }
});

Deno.test("Inactive staff and Admin targets cannot receive an Admin-triggered reset", async () => {
  const fake = new FakePlatform();
  fake.profiles[1].is_active = false;
  for (const id of [ids.staff, ids.admin, ids.created]) {
    assert((await call(fake, resetStaffPassword, { profile_id: id })).status === 403);
  }
  assert(fake.operations.length === 0);
});

Deno.test("SMTP failures are reported without leaking the upstream error", async () => {
  const fake = new FakePlatform();
  fake.failEmail = true;
  const response = await call(fake, resetStaffPassword, { profile_id: ids.staff });
  assert(response.status === 503 && !(await response.text()).includes("private SMTP failure"));
});

Deno.test("Recovery changes the verified account before clearing setup; caller IDs are ignored", async () => {
  for (const role of ["staff", "registrar", "admin"] as const) {
    for (const method of ["recovery", "invite"]) {
      const fake = new FakePlatform();
      const response = await call(fake, completePasswordRecovery, {
        new_password: passwordInput.new_password,
        profile_id: ids.created,
      }, recoveryToken(role, method));
      assert(response.status === 200 && (await response.json()).changed === true);
      assert(fake.operations.join(",") === "recover-password,clear-password-flag");
      assert(fake.profiles.find((p) => p.id === ids[role])!.must_change_password === false);
    }
  }
});

Deno.test("Ordinary sign-in, forged recovery claims and inactive users cannot recover through the privileged function", async () => {
  for (const token of ["staff", "admin", recoveryToken("staff") + "forged"]) {
    const fake = new FakePlatform();
    const response = await call(fake, completePasswordRecovery, {
      new_password: passwordInput.new_password,
      type: "recovery",
      is_recovery: true,
    }, token);
    assert(response.status === (token.endsWith("forged") ? 401 : 403));
    assert(fake.operations.length === 0);
  }
  const fake = new FakePlatform();
  fake.profiles[1].is_active = false;
  assert(
    (await call(fake, completePasswordRecovery, passwordInput, recoveryToken("staff"))).status ===
      403,
  );
  assert(fake.operations.length === 0);
});

Deno.test("Invalid or rejected recovery passwords never clear first-login setup", async () => {
  const fake = new FakePlatform();
  assert(
    (await call(fake, completePasswordRecovery, { new_password: "weak" }, recoveryToken("staff")))
      .status === 400,
  );
  assert(fake.operations.length === 0);
  fake.failPassword = true;
  assert(
    (await call(fake, completePasswordRecovery, passwordInput, recoveryToken("staff"))).status ===
      400,
  );
  assert(
    fake.profiles[1].must_change_password === true &&
      !fake.operations.includes("clear-password-flag"),
  );
});

Deno.test("Failed profile completion after recovery leaves the first-login gate intact", async () => {
  const fake = new FakePlatform();
  fake.failProfileUpdate = true;
  const response = await call(
    fake,
    completePasswordRecovery,
    passwordInput,
    recoveryToken("staff"),
  );
  assert(
    response.status === 503 && (await response.text()).includes("Sign in with the new password"),
  );
  assert(fake.profiles[1].must_change_password === true);
});
