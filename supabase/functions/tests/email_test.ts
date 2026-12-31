import { createClient } from "npm:@supabase/supabase-js@2.118.0";
import nodemailer from "npm:nodemailer@10.6.8";
import { EmailError, type EmailMessage, sendEmail, type SmtpOptions } from "../_shared/email.ts";
import { type Clients, endpoint } from "../_shared/platform.ts";
import { sendTestEmail } from "../_shared/test_email.ts";

function assert(value: unknown): asserts value {
  if (!value) throw new Error("Assertion failed");
}
const message: EmailMessage = {
  to: " Any.Recipient@outside.example ",
  subject: "Test subject",
  text: "Private text",
  html: "<p>Private text</p>",
  idempotencyKey: "clearance/event-123",
};
const settings: Record<string, string> = {
  EMAIL_PROVIDER: "smtp",
  SMTP_HOST: "smtp.gmail.com",
  SMTP_PORT: "465",
  SMTP_USER: "sender@gmail.com",
  SMTP_PASSWORD: "private-password",
  NOTIFICATION_FROM_EMAIL: "EVSU <sender@gmail.com>",
  RESEND_API_KEY: "private-api-key",
};
const env = (extra: Record<string, string> = {}) => (key: string) =>
  ({ ...settings, ...extra })[key];

Deno.test("Actual Nodemailer builds a MIME message under Deno without network delivery", async () => {
  let mime = "";
  await sendEmail(message, {
    env: env(),
    smtpFactory: () => {
      const transport = nodemailer.createTransport({
        streamTransport: true,
        buffer: true,
        newline: "windows",
      });
      return {
        sendMail: async (mail) => {
          const result = await transport.sendMail(mail);
          mime = result.message.toString();
          return { accepted: ["any.recipient@outside.example"] };
        },
        close: () => transport.close(),
      };
    },
  });
  assert(mime.includes("To: any.recipient@outside.example"));
  assert(mime.includes("multipart/alternative"));
  assert(mime.includes("Message-ID: <clearance-event-123@gmail.com>"));
  assert(!mime.includes(settings.SMTP_PASSWORD));
});
async function fails(action: () => Promise<unknown>, code: string, permanent = false) {
  try {
    await action();
  } catch (error) {
    assert(error instanceof EmailError && error.message === code && error.permanent === permanent);
    assert(!String(error).includes("private-password"));
    return;
  }
  throw new Error("Expected failure");
}

Deno.test("SMTP sends to external recipients with TLS, safe logging and stable Message-ID", async () => {
  const sent: Record<string, unknown>[] = [];
  let closed = 0;
  for (const port of ["465", "2525"]) {
    await sendEmail(message, {
      env: env({ SMTP_PORT: port }),
      smtpFactory: (options: SmtpOptions) => {
        assert(options.secure === (port === "465"));
        assert(options.requireTLS === (port !== "465"));
        assert(options.tls.rejectUnauthorized && options.tls.minVersion === "TLSv1.2");
        assert(options.logger === false && options.debug === false);
        assert(
          options.auth.user === settings.SMTP_USER && options.auth.pass === settings.SMTP_PASSWORD,
        );
        return {
          sendMail: async (mail) => {
            sent.push(mail);
            return { accepted: ["any.recipient@outside.example"] };
          },
          close: () => {
            closed++;
          },
        };
      },
      fetcher: () => {
        throw new Error("Must not call Resend");
      },
    });
  }
  assert(closed === 2 && sent.length === 2);
  assert(JSON.stringify(sent[0].to) === '[{"address":"any.recipient@outside.example"}]');
  assert(sent[0].from === settings.NOTIFICATION_FROM_EMAIL);
  assert(sent[0].text === message.text && sent[0].html === message.html);
  assert(sent[0].messageId === sent[1].messageId);
});

Deno.test("Resend uses the same sender/content, any domain, and queue idempotency key", async () => {
  await sendEmail(message, {
    env: env({ EMAIL_PROVIDER: "resend" }),
    smtpFactory: () => {
      throw new Error("Must not call SMTP");
    },
    fetcher: (_url, init) => {
      const headers = new Headers(init?.headers);
      const body = JSON.parse(String(init?.body));
      assert(headers.get("Idempotency-Key") === message.idempotencyKey);
      assert(headers.get("Authorization") === "Bearer private-api-key");
      assert(
        body.to[0] === "any.recipient@outside.example" &&
          body.from === settings.NOTIFICATION_FROM_EMAIL,
      );
      assert(body.html === message.html && body.text === message.text);
      return Promise.resolve(Response.json({ id: "accepted" }));
    },
  });
});

Deno.test("Bad addresses, header injection, provider and port configuration fail safely", async () => {
  for (
    const to of [
      "one@example.com,two@example.com",
      "x@example.com\r\nBcc: y@example.com",
      "invalid",
    ]
  ) {
    await fails(
      () => sendEmail({ ...message, to }, { env: env() }),
      "email_invalid_recipient",
      true,
    );
  }
  await fails(
    () => sendEmail({ ...message, subject: "x\nBcc: y" }, { env: env() }),
    "email_invalid_message",
    true,
  );
  await fails(
    () => sendEmail(message, { env: env({ EMAIL_PROVIDER: "unknown" }) }),
    "email_invalid_provider",
  );
  for (const port of ["25", "587"]) {
    await fails(() => sendEmail(message, { env: env({ SMTP_PORT: port }) }), "smtp_port_blocked");
  }
  await fails(
    () => sendEmail(message, { env: env({ SMTP_PORT: "invalid" }) }),
    "smtp_invalid_configuration",
  );
  await fails(
    () => sendEmail(message, { env: env({ SMTP_PASSWORD: "" }) }),
    "missing_SMTP_PASSWORD",
  );
});

Deno.test("SMTP errors are redacted, classified and connections always closed", async () => {
  for (
    const [code, responseCode, expected, permanent] of [
      ["EAUTH", 535, "smtp_authentication_failed", false],
      ["ETIMEDOUT", 0, "smtp_timeout", false],
      ["EDNS", 0, "smtp_dns_failed", false],
      ["ETLS", 0, "smtp_tls_failed", false],
      ["ESOCKET", 0, "smtp_connection_failed", false],
      ["EENVELOPE", 450, "smtp_delivery_unavailable", false],
      ["EENVELOPE", 550, "smtp_recipient_rejected", true],
    ] as const
  ) {
    let closed = false;
    await fails(
      () =>
        sendEmail(message, {
          env: env(),
          smtpFactory: () => ({
            sendMail: () =>
              Promise.reject(
                Object.assign(new Error("private-password Private text"), { code, responseCode }),
              ),
            close: () => {
              closed = true;
            },
          }),
        }),
      expected,
      permanent,
    );
    assert(closed);
  }
});

Deno.test("Resend network errors and provider responses never expose content", async () => {
  await fails(
    () =>
      sendEmail(message, {
        env: env({
          EMAIL_PROVIDER: "resend",
          NOTIFICATION_FROM_EMAIL: "EVSU <onboarding@resend.dev>",
        }),
        fetcher: () =>
          Promise.resolve(new Response("private recipient restriction", { status: 403 })),
      }),
    "resend_test_sender_restricted",
    true,
  );
  for (const status of [400, 422, 429, 500]) {
    await fails(
      () =>
        sendEmail(message, {
          env: env({ EMAIL_PROVIDER: "resend" }),
          fetcher: () => Promise.resolve(new Response("private-password Private text", { status })),
        }),
      `email_http_${status}`,
      [400, 422].includes(status),
    );
  }
  await fails(() =>
    sendEmail(message, {
      env: env({ EMAIL_PROVIDER: "resend" }),
      fetcher: () => {
        throw new Error("private-password Private text");
      },
    }), "email_transport_unavailable");
});

function clients(role: string, active = true, mustChange = false, valid = true): Clients {
  const client = createClient("https://test.invalid", "test-key", {
    auth: { persistSession: false, autoRefreshToken: false },
    global: {
      fetch: (input) => {
        if (String(input).includes("/auth/v1/user")) {
          return Promise.resolve(
            valid
              ? Response.json({ id: "admin-id", email: "admin@example.com" })
              : Response.json({ message: "invalid" }, { status: 401 }),
          );
        }
        return Promise.resolve(
          Response.json({
            id: "admin-id",
            role,
            is_active: active,
            must_change_password: mustChange,
          }),
        );
      },
    },
  });
  return { admin: client, passwordClient: () => client };
}
function request(
  token = "valid",
  body: unknown = { to: " Person@other.example ", subject: "ignored", text: "ignored" },
) {
  return new Request("https://test.invalid", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify(body),
  });
}

Deno.test("Test endpoint permits only an active fully set-up Admin", async () => {
  for (
    const [role, active, mustChange, valid, token] of [
      ["staff", true, false, true, "valid"],
      ["registrar", true, false, true, "valid"],
      ["admin", false, false, true, "valid"],
      ["admin", true, true, true, "valid"],
      ["admin", true, false, false, "forged"],
      [
        "admin",
        true,
        false,
        true,
        `x.${btoa(JSON.stringify({ sub: "admin-id", amr: [{ method: "recovery" }] }))}.x`,
      ],
    ] as const
  ) {
    let sends = 0;
    const handler = endpoint((req, db) =>
      sendTestEmail(req, db, async () => {
        sends++;
      }), () => clients(role, active, mustChange, valid));
    assert([401, 403].includes((await handler(request(token))).status));
    assert(sends === 0);
  }
});

Deno.test("Admin test sends fixed content once to the typed address and redacts failures", async () => {
  const sent: EmailMessage[] = [];
  const handler = endpoint((req, db) =>
    sendTestEmail(req, db, async (mail) => {
      sent.push(mail);
    }), () => clients("admin"));
  assert((await handler(request())).status === 200);
  assert(sent.length === 1 && sent[0].to === "person@other.example");
  assert(sent[0].subject === "EVSU Clearance test email" && !sent[0].text.includes("ignored"));
  assert((await handler(request("valid", { to: "bad" }))).status === 400);
  assert(sent.length === 1);
  const broken = endpoint((req, db) =>
    sendTestEmail(req, db, () => {
      throw new Error("private-password Private text");
    }), () => clients("admin"));
  const result = await broken(request());
  assert(result.status === 503 && !(await result.text()).includes("private-password"));
});
