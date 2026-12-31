import { EmailError, sendEmail } from "./email.ts";
import { type Clients, createClients } from "./platform.ts";
import { renderStudentEmail, type StudentEmailEvent } from "./student_email.ts";
import { staffFailure } from "./staff_diagnostics.ts";

export interface Delivery {
  id: string;
  lease_id: string;
  channel: "email" | "push";
  notification_type: string;
  recipient: string;
  profile_id: string | null;
  request_id: string | null;
  title: string;
  body: string;
  deduplication_key?: string;
  in_app_notification_id?: string;
  student_email?: StudentEmailEvent | null;
}

// Error codes only: provider responses can contain addresses or device tokens.
export class DeliveryError extends Error {
  constructor(message: string, public permanent = false, public invalidToken = false) {
    super(message);
  }
}
const env = (name: string) => {
  const value = Deno.env.get(name);
  if (!value) throw new DeliveryError(`missing_${name}`);
  return value;
};
const base64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
const encode = (value: unknown) => base64url(new TextEncoder().encode(JSON.stringify(value)));
let cachedGoogleToken: { token: string; expires: number; project: string } | undefined;

// FCM HTTP v1 uses a short-lived OAuth token, never a legacy FCM server key.
async function googleToken(fetcher: typeof fetch) {
  if (cachedGoogleToken && cachedGoogleToken.expires > Date.now() + 60000) return cachedGoogleToken;
  const account = JSON.parse(env("FIREBASE_SERVICE_ACCOUNT_JSON"));
  const now = Math.floor(Date.now() / 1000);
  const unsigned = encode({ alg: "RS256", typ: "JWT" }) + "." + encode({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  });
  const pem = account.private_key.replace(/-----[^-]+-----|\s/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  const response = await fetcher("https://oauth2.googleapis.com/token", {
    method: "POST",
    signal: AbortSignal.timeout(10000),
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: unsigned + "." + base64url(new Uint8Array(signature)),
    }),
  });
  if (!response.ok) throw new DeliveryError(`google_oauth_${response.status}`);
  const data = await response.json();
  if (!data.access_token) throw new DeliveryError("google_oauth_invalid_response");
  cachedGoogleToken = {
    token: data.access_token,
    project: account.project_id,
    expires: Date.now() + Number(data.expires_in ?? 3600) * 1000,
  };
  return cachedGoogleToken;
}

export async function sendDelivery(row: Delivery, fetcher: typeof fetch = fetch) {
  if (row.channel === "email") {
    // Student mail uses only the safe event snapshot, never generic queue copy.
    const student = !row.profile_id && row.request_id;
    if (student && !row.student_email) throw new DeliveryError("student_email_event_missing", true);
    const content = student
      ? renderStudentEmail(row.student_email!)
      : { subject: row.title, text: row.body + "\n\nEVSU Ormoc Student Clearance" };
    try {
      await sendEmail({ to: row.recipient, ...content, idempotencyKey: `clearance/${row.id}` }, { fetcher });
    } catch (error) {
      if (error instanceof EmailError) throw new DeliveryError(error.message, error.permanent);
      throw new DeliveryError("email_delivery_unavailable");
    }
    return;
  }
  const credentials = await googleToken(fetcher);
  const response = await fetcher(
    `https://fcm.googleapis.com/v1/projects/${
      encodeURIComponent(credentials.project)
    }/messages:send`,
    {
      method: "POST",
      signal: AbortSignal.timeout(10000),
      headers: { Authorization: `Bearer ${credentials.token}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token: row.recipient,
          notification: { title: row.title, body: row.body },
          data: { notification_id: row.id, kind: row.notification_type,
            ...(row.in_app_notification_id ? { in_app_notification_id: row.in_app_notification_id } : {}) },
          android: { priority: "high", ttl: "3600s", notification: { tag: row.id } },
          apns: {
            headers: {
              "apns-collapse-id": row.id,
              "apns-expiration": String(Math.floor(Date.now() / 1000) + 3600),
            },
            payload: { aps: { sound: "default" } },
          },
        },
      }),
    },
  );
  if (!response.ok) {
    if (response.status === 401) cachedGoogleToken = undefined;
    const data = await response.json().catch(() => ({}));
    const invalid = data.error?.details?.some((detail: { errorCode?: string }) =>
      detail.errorCode === "UNREGISTERED"
    ) === true;
    throw new DeliveryError(
      invalid ? "push_unregistered" : `push_http_${response.status}`,
      invalid,
      invalid,
    );
  }
  await response.body?.cancel();
}

async function eligible(row: Delivery, clients: Clients): Promise<boolean> {
  const db = clients.admin;
  // This security notice deliberately targets the previous address, including
  // inactive accounts. Only the database's atomic email-change trigger queues it.
  if (row.notification_type === "staff_email_changed") {
    return row.channel === "email" && row.profile_id !== null;
  }
  if (row.profile_id) {
    if (row.notification_type === "pending_reminder") {
      // Reassignment or approval can happen between the daily job and delivery.
      const pending = await db.rpc("has_pending_clearance", { p_profile_id: row.profile_id });
      if (pending.error) throw new DeliveryError("pending_lookup_failed");
      if (pending.data !== true) return false;
    }
    const { data, error } = await db.from("profiles").select("is_active,email").eq(
      "id",
      row.profile_id,
    ).maybeSingle();
    if (error) throw new DeliveryError("profile_lookup_failed");
    if (!data?.is_active) return false;
    if (row.channel === "email") return data.email === row.recipient;
    const token = await db.from("staff_push_tokens").select("token").eq(
      "profile_id",
      row.profile_id,
    ).eq("token", row.recipient).maybeSingle();
    if (token.error) throw new DeliveryError("device_lookup_failed");
    return token.data !== null;
  }
  const { data, error } = await db.from("clearance_requests").select("email,device_push_token").eq(
    "id",
    row.request_id!,
  ).maybeSingle();
  if (error) throw new DeliveryError("request_lookup_failed");
  return !!data &&
    (row.channel === "email" ? data.email : data.device_push_token) === row.recipient;
}

// Both cron endpoints require a separate random secret, never an anon key.
// Clients cannot supply recipients, message text, user IDs, or queue row IDs.
export function notificationWorker(
  loginOnly: boolean,
  factory = createClients,
  sender = sendDelivery,
  getSecret = () => Deno.env.get("NOTIFICATION_WORKER_SECRET"),
) {
  return async (request: Request): Promise<Response> => {
    const reply = (body: unknown, status = 200) => Response.json(body, { status });
    if (request.method !== "POST") return reply({ message: "Use POST." }, 405);
    const secret = getSecret();
    if (!secret || request.headers.get("Authorization") !== `Bearer ${secret}`) {
      return reply({ message: "Unauthorized." }, 401);
    }
    try {
      const clients = factory();
      const { data, error } = await clients.admin.rpc("claim_notifications", {
        p_login_only: loginOnly,
      });
      if (error) return reply({ message: "Queue unavailable." }, 503);
      const rows = (data ?? []) as Delivery[];
      let sent = 0;
      // Small, sequential batches bound work; provider rate limits use retries.
      for (const row of rows) {
        let outcome = "sent";
        let code: string | null = null;
        try {
          if (!await eligible(row, clients)) {
            throw new DeliveryError("recipient_no_longer_registered", true);
          }
          // Resolve only a recipient's matching inbox event; never put private
          // request data or a destination URL supplied by a client in the push.
          if (row.profile_id && row.deduplication_key) {
            const separator = ':' + row.profile_id + ':';
            const offset = row.deduplication_key.lastIndexOf(separator);
            if (offset > 0) {
              const inbox = await clients.admin.from('in_app_notifications')
                .select('id').eq('recipient_profile_id', row.profile_id)
                .eq('event_key', row.deduplication_key.slice(0, offset)).maybeSingle();
              if (inbox.error) throw new DeliveryError('inbox_lookup_failed');
              if (inbox.data) row.in_app_notification_id = inbox.data.id;
            }
          }
          await sender(row);
          sent++;
        } catch (error) {
          const failure = error instanceof DeliveryError
            ? error
            : new DeliveryError("delivery_unavailable");
          outcome = failure.permanent ? "failed" : "retry";
          code = failure.message;
          if (row.notification_type === "staff_email_changed") {
            await staffFailure(clients, "change_email", "notify_old_address", { code });
          }
          if (failure.invalidToken) {
            if (row.profile_id) {
              await clients.admin.from("staff_push_tokens").delete().eq("token", row.recipient).eq(
                "profile_id",
                row.profile_id,
              );
            } else {
              await clients.admin.from("clearance_requests").update({ device_push_token: null })
                .eq("id", row.request_id!).eq("device_push_token", row.recipient);
            }
          }
        }
        const result = await clients.admin.rpc("finish_notification", {
          p_id: row.id,
          p_lease: row.lease_id,
          p_outcome: outcome,
          p_error: code,
        });
        if (result.error) {
          return reply({ message: "Could not record delivery; lease will expire." }, 503);
        }
      }
      return reply({ processed: rows.length, sent });
    } catch {
      return reply({ message: "Notification service unavailable." }, 503);
    }
  };
}
