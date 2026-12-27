import { approvalPinAction } from "../_shared/approval_pins.ts";
import type { Clients } from "../_shared/platform.ts";

function assert(value: unknown) {
  if (!value) throw new Error("Assertion failed");
}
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
