import { corsForOrigin, endpoint } from "../_shared/platform.ts";
import { passwordResetRedirect, staffPasswordResetRedirect } from "../_shared/recovery.ts";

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
