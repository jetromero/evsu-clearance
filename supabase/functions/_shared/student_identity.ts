import { EmailError, emailAddress, sendEmail } from "./email.ts";
import { databaseReason, studentFailure } from "./student_diagnostics.ts";
import { type Clients, corsForOrigin, createClients, HttpError, readBody } from "./platform.ts";

export const lookupFailure =
  "Unable to find this request. Check your reference number or try again later.";
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
type Action = "send" | "verify" | "submit" | "lookup" | "recover";
type Dependencies = { secret?: string; sender?: typeof sendEmail };

function verificationCode(): string {
  // Web Crypto is built into Deno. Reject the incomplete upper range so every
  // six-digit code has the same chance, including codes with leading zeros.
  const sample = new Uint32Array(1);
  const limit = Math.floor(0x100000000 / 1000000) * 1000000;
  do {
    crypto.getRandomValues(sample);
  } while (sample[0] >= limit);
  return (sample[0] % 1000000).toString().padStart(6, "0");
}

// The pepper stays in Edge Function secrets. The database receives hashes only.
export async function identityHash(
  secret: string,
  purpose: string,
  value: string,
): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const bytes = new Uint8Array(
    await crypto.subtle.sign(
      "HMAC",
      key,
      new TextEncoder().encode(JSON.stringify([purpose, value])),
    ),
  );
  return Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
}

export function clientIp(req: Request): string {
  // Use the managed ingress header, never a client-supplied JSON IP or the first
  // X-Forwarded-For entry. Self-hosting must overwrite this header at its proxy.
  const ip = req.headers.get("cf-connecting-ip")?.trim() ?? "";
  if (
    /^(?:0|[1-9]\d{0,2})(?:\.(?:0|[1-9]\d{0,2})){3}$/.test(ip) &&
    ip.split(".").every((part) => Number(part) <= 255)
  ) return ip;
  // The URL parser validates and canonicalizes IPv6. Restrict input characters
  // first so a header cannot introduce a hostname, port, path or credentials.
  if (ip.includes(":") && /^[0-9a-f:.]+$/i.test(ip)) {
    try {
      return new URL(`http://[${ip}]/`).hostname;
    } catch { /* Invalid IPv6 fails closed below. */ }
  }
  throw new HttpError(503, "Student services are temporarily unavailable.");
}

export async function studentAction(
  action: Action,
  req: Request,
  clients: Clients,
  deps: Dependencies = {},
) {
  const secret = deps.secret ?? Deno.env.get("STUDENT_VERIFICATION_SECRET") ?? "";
  if (secret.length < 32) {
    await studentFailure(clients, action, "configuration", "missing_or_short_verification_secret");
    throw new HttpError(503, "Student services are temporarily unavailable.");
  }
  const hash = (kind: string, value: string) => identityHash(secret, kind, value);
  let ip: string;
  try { ip = clientIp(req); } catch (error) {
    await studentFailure(clients, action, "ingress", "missing_or_invalid_managed_ip");
    throw error;
  }
  const ipHash = await hash("ip", ip);
  const { data: allowed, error: limitError } = await clients.admin.rpc(
    "student_endpoint_rate_limit",
    { p_action: action, p_ip_hash: ipHash },
  );
  if (limitError) {
    await studentFailure(clients, action, "student_endpoint_rate_limit", databaseReason(limitError));
    throw new HttpError(503, "Student services are temporarily unavailable.");
  }
  if (allowed !== true) throw new HttpError(429, "Too many requests. Try again later.");
  const body = await readBody(req);
  if (body.website !== undefined && body.website !== "") {
    throw new HttpError(400, "The request could not be accepted.");
  }
  const rpc = async (name: string, args: Record<string, unknown>) => {
    const { data, error } = await clients.admin.rpc(name, args);
    if (error) {
      // Allow only known validation messages, never arbitrary database/provider errors.
      const safe = [
        "Enter a valid email address.",
        "Temporary email addresses are not accepted. Use your regular email address.",
        "Use an email address from an allowed EVSU domain. Contact the Registrar if you need help.",
        "Verify your email again before continuing.",
        "Privacy consent is required.",
        "Terms and privacy consent is required.",
        "Read and accept the current terms and privacy notice.",
        "Choose at least one active document type.",
        "Choose an active clearance purpose.",
        "Enter the other purpose (up to 2000 characters).",
        "Choose an active student type.",
        "Choose an active program and department.",
        "This academic term is not accepting requests.",
        "Request unavailable.",
        "Submission could not be accepted. Check your details or use Check Status.",
      ];
      if (!safe.includes(error.message)) {
        await studentFailure(clients, action, name, databaseReason(error));
      }
      throw new HttpError(
        400,
        safe.includes(error.message)
          ? error.message
          : "The request could not be accepted. Check your details or try again later.",
      );
    }
    if (!data || typeof data !== "object") {
      await studentFailure(clients, action, name, "invalid_rpc_response");
      throw new HttpError(503, "Student services are temporarily unavailable.");
    }
    return data;
  };
  const sender = deps.sender ?? sendEmail;
  if (action === "lookup") {
    const device = typeof body.device_id === "string" && uuid.test(body.device_id)
      ? body.device_id.toLowerCase()
      : "missing";
    const reference = typeof body.reference === "string" && body.reference.length <= 80
      ? body.reference.trim().toUpperCase()
      : "";
    const data = await rpc("student_lookup_reference", {
      p_reference: reference,
      p_ip_hash: ipHash,
      p_device_hash: await hash("device", device),
    });
    if (!Array.isArray(data.requests) || !data.requests.length) {
      throw new HttpError(400, lookupFailure);
    }
    return { requests: data.requests };
  }
  if (action === "send" || action === "verify") {
    let email: string;
    try {
      email = emailAddress(body.email);
    } catch {
      throw new HttpError(400, "Enter a valid email address.");
    }
    const purpose = body.purpose ?? "submit";
    if (purpose !== "submit" && purpose !== "recover") {
      throw new HttpError(400, "Choose a valid verification purpose.");
    }
    if (action === "send") {
      const id = crypto.randomUUID();
      const code = verificationCode();
      const data = await rpc("student_reserve_otp", {
        p_id: id,
        p_email: email,
        p_purpose: purpose,
        p_code_hash: await hash("code", JSON.stringify([id, email, purpose, code])),
        p_ip_hash: ipHash,
      });
      if (!data.accepted) throw new HttpError(429, data.error ?? "Try again later.");
      try {
        await sender({
          to: email,
          subject: "Your EVSU Clearance verification code",
          text:
            `Your verification code is ${code}. It expires in 10 minutes. Do not share this code. If you did not request it, ignore this email.`,
          idempotencyKey: `student-otp/${id}`,
        });
      } catch (error) {
        await studentFailure(clients, action, "email", error instanceof EmailError ? error.message : "email_transport_unavailable");
        throw new HttpError(503, "The code could not be sent. Wait 60 seconds and try again.");
      }
      return { verification_id: id, expires_in: 600, resend_after: 60 };
    }
    const id = typeof body.verification_id === "string" && uuid.test(body.verification_id)
      ? body.verification_id
      : "00000000-0000-0000-0000-000000000000";
    // Even malformed codes spend an attempt for an existing challenge.
    const code = typeof body.code === "string" && /^\d{6}$/.test(body.code) ? body.code : "invalid";
    const token = Array.from(
      crypto.getRandomValues(new Uint8Array(32)),
      (b) => b.toString(16).padStart(2, "0"),
    ).join("");
    const data = await rpc("student_verify_otp", {
      p_id: id,
      p_email: email,
      p_purpose: purpose,
      p_code_hash: await hash("code", JSON.stringify([id, email, purpose, code])),
      p_token_hash: await hash("token", token),
      p_ip_hash: ipHash,
    });
    if (!data.accepted) {
      throw new HttpError(400, "The code is invalid or expired. Request a new code if needed.");
    }
    return { verification_token: token, expires_in: 1800, email };
  }
  if (
    typeof body.verification_token !== "string" || !/^[0-9a-f]{64}$/.test(body.verification_token)
  ) {
    throw new HttpError(400, "Verify your email again before continuing.");
  }
  const tokenHash = await hash("token", body.verification_token);
  if (action === "recover") {
    const data = await rpc("student_recover_references", { p_verification_token_hash: tokenHash });
    const references = data.references as string[];
    try {
      await sender({
        to: data.email,
        subject: "Your EVSU Clearance reference numbers",
        text: references.length
          ? `Your clearance reference numbers:\n\n${
            references.join("\n")
          }\n\nOpen the EVSU Clearance website or app and check your status with your reference number. Keep these numbers private.`
          : "No clearance requests were found for this verified email address. Contact the Registrar if you need help.",
        idempotencyKey: `student-references/${tokenHash}`,
      });
    } catch (error) {
      await studentFailure(clients, action, "email", error instanceof EmailError ? error.message : "email_transport_unavailable");
      throw new HttpError(503, "The email could not be sent. Verify your email again to retry.");
    }
    return { accepted: true, message: "Check your inbox for your reference numbers." };
  }
  const details = body.details;
  if (!details || typeof details !== "object" || Array.isArray(details)) {
    throw new HttpError(400, "Check your request details.");
  }
  if (body.request_id !== undefined) {
    if (typeof body.request_id !== "string" || !uuid.test(body.request_id)) {
      throw new HttpError(400, "Request unavailable.");
    }
    return await rpc("resubmit_clearance_request", {
      p_verification_token_hash: tokenHash,
      p_request_id: body.request_id,
      p_details: details,
    });
  }
  return await rpc("submit_clearance_request", {
    p_verification_token_hash: tokenHash,
    p_details: details,
  });
}

export function studentEndpoint(action: Action, factory = createClients, deps: Dependencies = {}) {
  return async (req: Request): Promise<Response> => {
    const headers = corsForOrigin(req.headers.get("Origin"));
    if (headers === null) {
      console.warn("student_origin_denied", action);
      return new Response(null, { status: 403, headers: corsForOrigin(null)! });
    }
    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers });
    let status = 200;
    let body: Record<string, unknown>;
    let clients: Clients | undefined;
    try {
      if (req.method !== "POST") throw new HttpError(405, "Use POST for this operation.");
      clients = factory();
      body = await studentAction(action, req, clients, deps);
    } catch (error) {
      if (!clients) console.error("student_service_bootstrap_failed", action);
      else if (!(error instanceof HttpError)) {
        await studentFailure(clients, action, "handler", "unexpected_error");
      }
      status = action === "lookup" ? 400 : error instanceof HttpError ? error.status : 503;
      body = {
        message: action === "lookup"
          ? lookupFailure
          : error instanceof HttpError
          ? error.message
          : "Student services are temporarily unavailable.",
      };
    }
    return new Response(JSON.stringify(body), {
      status,
      headers: { ...headers, "Content-Type": "application/json", "Cache-Control": "no-store" },
    });
  };
}
