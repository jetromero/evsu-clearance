import { corsForOrigin, endpoint } from "../_shared/platform.ts";
import { passwordResetRedirect, staffPasswordResetRedirect } from "../_shared/recovery.ts";
import { studentEndpoint } from "../_shared/student_identity.ts";
import { attachmentEndpoint } from "../_shared/attachments.ts";

function assert(value: unknown): asserts value {
  if (!value) throw new Error("Assertion failed");
}

Deno.test("Browser CORS allows exact configured origins and keeps native clients working", () => {
  const origins = "https://clearance.example.edu,http://localhost:7357";
  assert(corsForOrigin(null, origins) !== null);
  for (const origin of origins.split(",")) {
    const headers = corsForOrigin(origin, origins);
    assert(headers?.["Access-Control-Allow-Origin"] === origin);
    assert(headers?.Vary === "Origin");
  }
  for (
    const origin of [
      "null",
      "https://evil.invalid",
      "http://localhost:7358",
      "https://clearance.example.edu.evil.invalid",
    ]
  ) {
    assert(corsForOrigin(origin, origins) === null);
  }
  assert(corsForOrigin("https://evil.invalid", "*") === null);
});

Deno.test("Disallowed browser origin is rejected before privileged clients are loaded", async () => {
  const handler = endpoint(async () => ({}), () => {
    throw new Error("Must not create clients");
  });
  const response = await handler(
    new Request("https://api.example.edu", {
      method: "OPTIONS",
      headers: { Origin: "https://evil.invalid" },
    }),
  );
  assert(response.status === 403);
  assert(!response.headers.has("Access-Control-Allow-Origin"));
});

Deno.test("Admin reset mail supports a trusted website and preserves the native default", () => {
  assert(staffPasswordResetRedirect("") === passwordResetRedirect);
  const website = "https://clearance.example.edu/auth/reset-password";
  assert(staffPasswordResetRedirect(website) === website);
  assert(
    staffPasswordResetRedirect("http://localhost:7357/auth/reset-password") ===
      "http://localhost:7357/auth/reset-password",
  );
  for (
    const value of [
      "javascript:alert(1)",
      "http://evil.invalid/auth/reset-password",
      "https://evil.invalid/auth/login",
      `${website}?redirect=evil`,
    ]
  ) {
    let failed = false;
    try {
      staffPasswordResetRedirect(value);
    } catch {
      failed = true;
    }
    assert(failed);
  }
});

Deno.test("All browser handler families return CORS on preflight and errors, before auth", async () => {
  const previous = Deno.env.get("ALLOWED_WEB_ORIGINS");
  const origin = "https://clearance.example.edu";
  Deno.env.set("ALLOWED_WEB_ORIGINS", origin);
  const factory = () => {
    throw new Error("Private failure must not appear");
  };
  try {
    const handlers = [
      endpoint(async () => ({}), factory),
      attachmentEndpoint(factory),
      ...(["send", "verify", "submit", "lookup", "recover"] as const).map((a) =>
        studentEndpoint(a, factory)
      ),
    ];
    for (const handler of handlers) {
      for (const method of ["OPTIONS", "POST", "GET"]) {
        const response = await handler(
          new Request("https://api.example.edu?action=list", {
            method,
            headers: {
              Origin: origin,
              "Access-Control-Request-Method": "POST",
              "Access-Control-Request-Headers": "authorization,apikey,content-type,x-client-info",
            },
          }),
        );
        assert(response.status === (method === "OPTIONS" ? 204 : response.status));
        if (method !== "OPTIONS") assert(response.status >= 400);
        assert(response.headers.get("Access-Control-Allow-Origin") === origin);
        assert(response.headers.get("Vary") === "Origin");
        assert(response.headers.get("X-Content-Type-Options") === "nosniff");
        assert(!(await response.text()).includes("Private failure"));
      }
      const denied = await handler(
        new Request("https://api.example.edu", {
          method: "POST",
          headers: { Origin: "https://evil.invalid" },
        }),
      );
      assert(denied.status === 403 && !denied.headers.has("Access-Control-Allow-Origin"));
    }
  } finally {
    if (previous === undefined) Deno.env.delete("ALLOWED_WEB_ORIGINS");
    else Deno.env.set("ALLOWED_WEB_ORIGINS", previous);
  }
});
