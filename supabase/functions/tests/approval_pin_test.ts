import { approvalPinAction } from "../_shared/approval_pins.ts";
import type { Clients } from "../_shared/platform.ts";
import { HttpError } from "../_shared/platform.ts";
import { EmailError } from "../_shared/email.ts";

function assert(value: unknown) {
  if (!value) throw new Error("Assertion failed");
}

function scenario(action: string, result: Record<string, unknown> = {
  data: { id: "pin-event", email: "registrar@example.invalid" },
  error: null,
}) {
  const user = "f775ce02-dbc6-4f6a-b32a-7110cdf54916";
  const jwt = "header." + btoa(JSON.stringify({ sub: user, session_id: "verified-session" })) +
    ".signature";
  const diagnostics: Record<string, unknown>[] = [];
  const issued: Record<string, unknown>[] = [];
  const clients = {
    admin: {
      auth: {
        getUser: async () => ({
          data: { user: { id: user, email: "registrar@example.invalid" } },
          error: null,
        }),
      },
      from: (table: string) =>
        table === "profiles"
          ? {
            select: () => ({
              eq: () => ({
                maybeSingle: async () => ({
                  data: {
                    id: user,
                    role: "registrar",
                    is_active: true,
                    must_change_password: false,
                  },
                  error: null,
                }),
              }),
            }),
          }
          : {
            insert: async (row: Record<string, unknown>) => {
              diagnostics.push(row);
              return { error: null };
            },
          },
      rpc: async (_name: string, args: Record<string, unknown>) => {
        issued.push(args);
        return result;
      },
    },
  } as unknown as Clients;
  const req = new Request("https://test.invalid", {
    method: "POST",
    headers: { Authorization: `Bearer ${jwt}` },
    body: JSON.stringify({ request_id: user, action }),
  });
  return { clients, req, diagnostics, issued };
}

for (const action of ["verify", "approve", "confirm", "release"]) {
  Deno.test(`${action} sends through the same PIN path after server authorization`, async () => {
    const test = scenario(action);
    let sent = 0;
    const result = await approvalPinAction(test.req, test.clients, async (message) => {
      sent++;
      assert(message.to === "registrar@example.invalid");
      assert(message.text.includes(`for ${action}`));
    });
    assert(sent === 1 && result.sent && test.issued[0].p_action === action);
    assert(test.diagnostics.length === 0 && !("pin" in result));
  });
}

Deno.test("Release cooldown and state denial never send mail and retain diagnostic reason", async () => {
  for (
    const [result, reason, status] of [
      [{ data: { error: "Wait 60 seconds" }, error: null }, "pin_cooldown", 429],
      [
        { data: null, error: { code: "P0001", details: "release_not_completed" } },
        "release_not_completed",
        503,
      ],
      [
        { data: null, error: { code: "P0001", details: "release_registrar_required" } },
        "release_registrar_required",
        503,
      ],
    ] as const
  ) {
    const test = scenario("release", result);
    let sent = 0;
    try {
      await approvalPinAction(test.req, test.clients, async () => {
        sent++;
      });
      throw new Error("Expected failure");
    } catch (error) {
      assert(error instanceof HttpError && error.status === status);
    }
    assert(sent === 0 && test.diagnostics.length === 1);
    assert(test.diagnostics[0].reason === reason && test.diagnostics[0].action === "release");
  }
});

Deno.test("Release provider failures are visible generically and logged safely", async () => {
  for (
    const reason of [
      "missing_SMTP_PASSWORD",
      "smtp_authentication_failed",
      "resend_test_sender_restricted",
      "email_http_429",
    ]
  ) {
    const test = scenario("release");
    try {
      await approvalPinAction(test.req, test.clients, async () => {
        throw new EmailError(reason);
      });
      throw new Error("Expected failure");
    } catch (error) {
      assert(error instanceof HttpError && error.status === 503);
      assert((error as Error).message === "We couldn't send the PIN. Try again.");
    }
    assert(test.diagnostics[0].reason === reason && test.diagnostics[0].stage === "email");
    const logged = JSON.stringify(test.diagnostics);
    assert(
      !logged.includes("registrar@example.invalid") &&
        !logged.includes(String(test.issued[0].p_code)),
    );
  }
});

Deno.test("A malformed PIN issue response cannot pretend that mail was sent", async () => {
  const test = scenario("release", { data: {}, error: null });
  let sent = false;
  try {
    await approvalPinAction(test.req, test.clients, async () => {
      sent = true;
    });
    throw new Error("Expected failure");
  } catch (error) {
    assert(error instanceof HttpError && error.status === 503);
  }
  assert(!sent && test.diagnostics[0].reason === "invalid_pin_issue_response");
});

Deno.test("Database diagnostic details cannot leak PIN-like text", async () => {
  const test = scenario("release", { data: null, error: { code: "P0001", details: "123456" } });
  try {
    await approvalPinAction(test.req, test.clients);
    throw new Error("Expected failure");
  } catch (error) {
    assert(error instanceof HttpError);
  }
  assert(test.diagnostics[0].reason === "P0001");
  assert(!JSON.stringify(test.diagnostics).includes("123456"));
});
Deno.test("Approval PIN uses verified user and server recipient, and never returns the code", async () => {
  const user = "f775ce02-dbc6-4f6a-b32a-7110cdf54916";
  const jwt = "header." + btoa(JSON.stringify({ sub: user, session_id: "verified-session" })) +
    ".signature";
  let reserved: Record<string, unknown> = {};
  let recipient = "";
  const clients = {
    admin: {
      auth: {
        getUser: () =>
          Promise.resolve({
            data: { user: { id: user, email: "staff@example.invalid" } },
            error: null,
          }),
      },
      from: () => ({
        select: () => ({
          eq: () => ({
            maybeSingle: () =>
              Promise.resolve({
                data: { id: user, role: "registrar", is_active: true, must_change_password: false },
                error: null,
              }),
          }),
        }),
      }),
      rpc: (_name: string, args: Record<string, unknown>) => {
        reserved = args;
        return Promise.resolve({
          data: { id: "event", email: "staff@example.invalid" },
          error: null,
        });
      },
    },
  } as unknown as Clients;
  const result = await approvalPinAction(
    new Request("https://test.invalid", {
      method: "POST",
      headers: { Authorization: `Bearer ${jwt}` },
      body: JSON.stringify({
        request_id: user,
        action: "verify",
        email: "attacker@example.invalid",
        profile_id: "attacker",
      }),
    }),
    clients,
    async (message) => {
      recipient = message.to;
    },
  );
  assert(reserved.p_profile === user && reserved.p_session === "verified-session");
  assert(/^[0-9]{6}$/.test(String(reserved.p_code)));
  assert(recipient === "staff@example.invalid");
  assert(!JSON.stringify(result).includes(String(reserved.p_code)));
});
