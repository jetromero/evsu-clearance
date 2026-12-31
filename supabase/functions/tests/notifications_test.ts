import { createClient } from "npm:@supabase/supabase-js@2.118.0";
import {
  type Delivery,
  DeliveryError,
  notificationWorker,
  sendDelivery,
} from "../_shared/notifications.ts";
import type { Clients } from "../_shared/platform.ts";

function assert(value: unknown, message = "Assertion failed"): asserts value {
  if (!value) throw new Error(message);
}
const sample: Delivery = {
  id: "00000000-0000-4000-8000-000000000001",
  lease_id: "lease",
  channel: "email",
  notification_type: "login_alert",
  recipient: "staff@example.invalid",
  profile_id: "staff-id",
  request_id: null,
  title: "New sign-in",
  body: "Test notification",
};
const request = (secret = "test-worker-secret") =>
  new Request("https://worker.invalid", {
    method: "POST",
    headers: { Authorization: `Bearer ${secret}` },
    body: JSON.stringify({ recipient: "attacker@example.invalid", profile_id: "other" }),
  });

class FakeQueue {
  rows: Delivery[] = [{ ...sample }];
  active = true;
  pending = true;
  registered = true;
  finishes: Record<string, unknown>[] = [];
  deletedTokens = 0;
  claims: unknown[] = [];
  clients(): Clients {
    const client = createClient("https://test.invalid", "test-key", {
      auth: { persistSession: false, autoRefreshToken: false },
      global: {
        fetch: async (input, init) => {
          const url = new URL(String(input));
          const body = init?.body ? JSON.parse(String(init.body)) : {};
          let data: unknown = null;
          if (url.pathname.endsWith("/rpc/claim_notifications")) {
            this.claims.push(body);
            data = this.rows;
          } else if (url.pathname.endsWith("/rpc/has_pending_clearance")) {
            data = this.pending;
          } else if (url.pathname.endsWith("/rpc/finish_notification")) {
            this.finishes.push(body);
          } else if (url.pathname.endsWith("/profiles")) {
            data = { is_active: this.active, email: sample.recipient };
          } else if (url.pathname.endsWith("/staff_push_tokens")) {
            if (init?.method === "DELETE") this.deletedTokens++;
            data = this.registered ? { token: "token" } : null;
          } else if (url.pathname.endsWith("/clearance_requests")) {
            data = { email: "student@example.invalid", device_push_token: "student-token" };
          } else if (url.pathname.endsWith("/in_app_notifications")) {
            assert(url.searchParams.get('recipient_profile_id') === 'eq.staff-id');
            assert(url.searchParams.get('event_key') === 'eq.staff-audit:event-id');
            data = { id: 'inbox-id' };
          } else throw new Error("Unexpected fake request");
          return Response.json(data);
        },
      },
    });
    return { admin: client, passwordClient: () => client };
  }
  worker(sender: (row: Delivery) => Promise<void>, login = true) {
    return notificationWorker(login, () => this.clients(), sender, () => "test-worker-secret");
  }
}

Deno.test("Workers reject missing/wrong secrets before creating privileged clients", async () => {
  const handler = notificationWorker(
    true,
    () => {
      throw new Error("Must not create clients");
    },
    async () => {},
    () => "test-worker-secret",
  );
  assert((await handler(request("anon-key"))).status === 401);
  assert((await handler(new Request("https://worker.invalid"))).status === 405);
});

Deno.test("Only queued recipient is sent; body cannot redirect a login alert", async () => {
  const queue = new FakeQueue();
  const sent: Delivery[] = [];
  const response = await queue.worker(async (row) => {
    sent.push(row);
  })(request());
  assert(response.status === 200 && sent.length === 1);
  assert(sent[0].recipient === sample.recipient);
  assert(queue.finishes[0].p_outcome === "sent" && queue.finishes[0].p_lease === "lease");
  assert(JSON.stringify(queue.claims) === '[{"p_login_only":true}]');
});

Deno.test('Staff delivery carries its own inbox ID for shared tap navigation', async () => {
  const queue = new FakeQueue();
  queue.rows[0].deduplication_key = 'staff-audit:event-id:staff-id:push:device-hash';
  queue.rows[0].notification_type = 'request_status';
  const sent: Delivery[] = [];
  const response = await queue.worker(async row => { sent.push(row); }, false)(request());
  assert(response.status === 200);
  assert(sent[0].in_app_notification_id === 'inbox-id');
});

Deno.test("Inactive staff and unregistered devices are never sent notifications", async () => {
  for (const channel of ["email", "push"] as const) {
    const queue = new FakeQueue();
    queue.rows[0].channel = channel;
    if (channel === "email") queue.active = false;
    else queue.registered = false;
    let sends = 0;
    await queue.worker(async () => {
      sends++;
    })(request());
    assert(sends === 0 && queue.finishes[0].p_outcome === "failed");
  }
});

Deno.test("Email-change notice reaches the OLD address even for an inactive staff account", async () => {
  const queue = new FakeQueue();
  queue.active = false;
  queue.rows[0].notification_type = "staff_email_changed";
  queue.rows[0].recipient = "old@example.invalid";
  const sent: Delivery[] = [];
  await queue.worker(async (row) => { sent.push(row); }, false)(request());
  assert(sent.length === 1 && sent[0].recipient === "old@example.invalid");
  assert(queue.finishes[0].p_outcome === "sent");
});

Deno.test("Email failure retries independently while push succeeds", async () => {
  const queue = new FakeQueue();
  queue.rows.push({ ...sample, id: "push-id", channel: "push", recipient: "token" });
  await queue.worker(async (row) => {
    if (row.channel === "email") throw new DeliveryError("email_http_429");
  })(request());
  assert(queue.finishes[0].p_outcome === "retry");
  assert(queue.finishes[1].p_outcome === "sent");
});

Deno.test("Reminder is suppressed if requests were resolved or the position reassigned", async () => {
  const queue = new FakeQueue();
  queue.rows[0].notification_type = "pending_reminder";
  queue.pending = false;
  let sent = false;
  await queue.worker(async () => {
    sent = true;
  }, false)(request());
  assert(!sent && queue.finishes[0].p_outcome === "failed");
});

Deno.test("Unregistered FCM token is removed without retrying permanently", async () => {
  const queue = new FakeQueue();
  queue.rows[0] = { ...sample, channel: "push", recipient: "old-token" };
  await queue.worker(async () => {
    throw new DeliveryError("push_unregistered", true, true);
  })(request());
  assert(queue.deletedTokens === 1 && queue.finishes[0].p_outcome === "failed");
});

Deno.test("Unexpected exceptions are redacted before storing an error", async () => {
  const queue = new FakeQueue();
  await queue.worker(async () => {
    throw new Error("secret: private-token");
  })(request());
  assert(queue.finishes[0].p_error === "delivery_unavailable");
});

Deno.test("Student worker uses saved contact details; outdated token is skipped", async () => {
  const queue = new FakeQueue();
  queue.rows = [{
    ...sample,
    profile_id: null,
    request_id: "request",
    channel: "push",
    recipient: "old-token",
  }];
  let sent = false;
  await queue.worker(async () => {
    sent = true;
  }, false)(request());
  assert(!sent && queue.finishes[0].p_outcome === "failed");
  assert(JSON.stringify(queue.claims) === '[{"p_login_only":false}]');
});

Deno.test("Resend uses stable idempotency key and plain text; HTTP 429 retries", async () => {
  Deno.env.set("RESEND_API_KEY", "test-api-key");
  Deno.env.set("NOTIFICATION_FROM_EMAIL", "EVSU <test@example.invalid>");
  try {
    await sendDelivery(sample, async (url, init) => {
      assert(url === "https://api.resend.com/emails");
      const headers = new Headers(init?.headers);
      assert(headers.get("Idempotency-Key") === `clearance/${sample.id}`);
      const body = JSON.parse(String(init?.body));
      assert(body.to[0] === sample.recipient && body.text.includes(sample.body) && !body.html);
      return Response.json({ id: "sent" });
    });
    try {
      await sendDelivery(sample, async () => Response.json({ secret: "hidden" }, { status: 429 }));
      throw new Error("Expected failure");
    } catch (error) {
      assert(
        error instanceof DeliveryError && !error.permanent && error.message === "email_http_429",
      );
    }
  } finally {
    Deno.env.delete("RESEND_API_KEY");
    Deno.env.delete("NOTIFICATION_FROM_EMAIL");
  }
});

Deno.test("FCM HTTP v1 signs OAuth assertion, sends notification payload, detects UNREGISTERED", async () => {
  const key = await crypto.subtle.generateKey(
    {
      name: "RSASSA-PKCS1-v1_5",
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: "SHA-256",
    },
    true,
    ["sign", "verify"],
  );
  const pem = btoa(
    String.fromCharCode(...new Uint8Array(await crypto.subtle.exportKey("pkcs8", key.privateKey))),
  );
  Deno.env.set(
    "FIREBASE_SERVICE_ACCOUNT_JSON",
    JSON.stringify({
      project_id: "test-project",
      client_email: "test@example.invalid",
      private_key: `-----BEGIN PRIVATE KEY-----\n${pem}\n-----END PRIVATE KEY-----`,
    }),
  );
  let oauth = 0;
  let invalid = false;
  const transport: typeof fetch = async (url, init) => {
    if (url === "https://oauth2.googleapis.com/token") {
      oauth++;
      const jwt = new URLSearchParams(String(init?.body)).get("assertion")!;
      const parts = jwt.split(".");
      const signature = Uint8Array.from(
        atob(parts[2].replaceAll("-", "+").replaceAll("_", "/")),
        (c) => c.charCodeAt(0),
      );
      assert(
        await crypto.subtle.verify(
          "RSASSA-PKCS1-v1_5",
          key.publicKey,
          signature,
          new TextEncoder().encode(parts[0] + "." + parts[1]),
        ),
      );
      return Response.json({ access_token: "google-token", expires_in: 3600 });
    }
    assert(String(url).includes("/v1/projects/test-project/messages:send"));
    const body = JSON.parse(String(init?.body));
    assert(
      body.message.token === "device-token" && body.message.notification.title === sample.title,
    );
    assert(body.message.data.notification_id === sample.id);
    return invalid
      ? Response.json({ error: { details: [{ errorCode: "UNREGISTERED" }] } }, { status: 404 })
      : Response.json({ name: "sent" });
  };
  try {
    await sendDelivery({ ...sample, channel: "push", recipient: "device-token" }, transport);
    invalid = true;
    try {
      await sendDelivery({ ...sample, channel: "push", recipient: "device-token" }, transport);
      throw new Error("Expected failure");
    } catch (error) {
      assert(error instanceof DeliveryError && error.permanent && error.invalidToken);
    }
    assert(oauth === 1, "OAuth tokens are reused until shortly before expiry");
  } finally {
    Deno.env.delete("FIREBASE_SERVICE_ACCOUNT_JSON");
  }
});
