import {
  type Clients,
  corsForOrigin,
  createClients,
  HttpError,
  readBody,
} from "./platform.ts";
import { clientIp, identityHash } from "./student_identity.ts";
import { staffPasswordResetRedirect } from "./public_site.ts";
import { staffFailure } from "./staff_diagnostics.ts";

export const expiredLink = "This link has expired. Request a new one.";

export async function staffRecovery(req: Request, clients: Clients) {
  let stage = "configuration";
  try {
    const redirectTo = staffPasswordResetRedirect();
    const secret = Deno.env.get("STUDENT_VERIFICATION_SECRET") ?? "";
    if (secret.length < 32) throw { code: "missing_rate_limit_secret" };
    stage = "rate_limit";
    const ipHash = await identityHash(
      secret,
      "staff-recovery-ip",
      clientIp(req),
    );
    const budget = await clients.admin.rpc("staff_recovery_rate_limit", {
      p_kind: "ip",
      p_key: ipHash,
    });
    if (budget.error) throw budget.error;
    if (budget.data !== true) {
      throw new HttpError(
        429,
        "Too many attempts. Wait 15 minutes and try again.",
      );
    }
    stage = "input";
    const body = await readBody(req);
    const type = body.type === "invite" ? "invite" : "recovery";
    if (
      body.type !== undefined &&
      !["recovery", "invite"].includes(String(body.type))
    ) {
      throw new HttpError(400, expiredLink);
    }
    const email = typeof body.email === "string"
      ? body.email.trim().toLowerCase()
      : "";
    if (body.action === "send" || !body.token_hash) {
      if (
        email.length > 254 ||
        !/^[^\s<>@,;]+@[^\s<>@,;]+\.[^\s<>@,;]+$/.test(email)
      ) {
        throw new HttpError(400, "Enter your staff email address.");
      }
      const limit = await clients.admin.rpc("staff_recovery_rate_limit", {
        p_kind: body.action === "send" ? "send" : "code",
        p_key: await identityHash(secret, "staff-recovery-email", email),
      });
      if (limit.error) throw limit.error;
      if (limit.data !== true) {
        throw new HttpError(
          429,
          "Too many attempts. Wait 15 minutes and try again.",
        );
      }
    }
    // A fresh client per request has no browser-local verifier or persistent session.
    const auth = clients.passwordClient().auth;
    if (body.action === "send") {
      stage = "send_email";
      const { error } = await auth.resetPasswordForEmail(email, { redirectTo });
      if (error) throw error;
      return { sent: true };
    }
    if (body.action !== "verify") {
      throw new HttpError(400, "Choose a valid operation.");
    }
    stage = "verify_otp";
    const hash = body.token_hash;
    const code = body.code;
    if (
      hash !== undefined &&
      (typeof hash !== "string" || !/^[a-zA-Z0-9_-]{20,256}$/.test(hash))
    ) {
      throw new HttpError(400, expiredLink);
    }
    if (!hash && (typeof code !== "string" || !/^\d{6}$/.test(code))) {
      throw new HttpError(400, "Enter the 6-digit code from your email.");
    }
    const { data, error } = await auth.verifyOtp(
      hash
        ? { token_hash: hash as string, type }
        : { email, token: code as string, type },
    );
    if (error || !data.session) {
      await staffFailure(clients, "recovery", stage, error);
      if (error?.status === 429) {
        throw new HttpError(
          429,
          "Too many attempts. Please wait before trying again.",
        );
      }
      if (error && error.status && error.status >= 500) {
        throw new HttpError(
          503,
          "Could not verify the email. Check your connection and try again.",
        );
      }
      throw new HttpError(
        400,
        hash
          ? expiredLink
          : "This code is invalid or has expired. Check it or request a new email.",
      );
    }
    // Sent only over HTTPS, no-store. Flutter installs this session; it remains
    // restricted to password setup by the existing AMR checks and database RLS.
    return { refresh_token: data.session.refresh_token };
  } catch (error) {
    if (error instanceof HttpError && stage === "configuration") {
      await staffFailure(clients, "recovery", stage, {
        code: "invalid_public_site_url", status: error.status,
      });
    }
    if (error instanceof HttpError && stage === "rate_limit" && error.status === 503) {
      await staffFailure(clients, "recovery", "ingress", {
        code: "missing_or_invalid_managed_ip", status: error.status,
      });
      throw new HttpError(503, "Password recovery is temporarily unavailable. Contact your Admin.");
    }
    if (!(error instanceof HttpError)) {
      await staffFailure(clients, "recovery", stage, error);
      throw new HttpError(
        503,
        "Could not complete password recovery. Wait a minute and try again, or contact your Admin.",
      );
    }
    throw error;
  }
}

export function staffRecoveryEndpoint(factory = createClients) {
  return async (req: Request): Promise<Response> => {
    const headers = corsForOrigin(req.headers.get("Origin"));
    if (!headers) {
      return new Response(null, { status: 403, headers: corsForOrigin(null)! });
    }
    if (req.method === "OPTIONS") {
      return new Response(null, { status: 204, headers });
    }
    let status = 200;
    let result: Record<string, unknown>;
    try {
      if (req.method !== "POST") {
        throw new HttpError(405, "Use POST for this operation.");
      }
      result = await staffRecovery(req, factory());
    } catch (error) {
      status = error instanceof HttpError ? error.status : 503;
      result = {
        message: error instanceof HttpError
          ? error.message
          : "Password recovery is temporarily unavailable.",
      };
    }
    return new Response(JSON.stringify(result), {
      status,
      headers: { ...headers, "Content-Type": "application/json" },
    });
  };
}
