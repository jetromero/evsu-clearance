import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.118.0";

export class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

export interface Clients {
  admin: SupabaseClient;
  passwordClient: () => SupabaseClient;
}

export function createClients(): Clients {
  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !serviceKey || !anonKey) {
    throw new HttpError(
      500,
      "Server configuration is incomplete. Contact the project administrator.",
    );
  }
  const auth = { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false };
  return {
    // Never forward the caller's Authorization header to the service client.
    admin: createClient(url, serviceKey, { auth }),
    passwordClient: () => createClient(url, anonKey, { auth }),
  };
}

export interface Actor {
  id: string;
  email: string;
  role: "staff" | "registrar" | "admin";
  must_change_password: boolean;
  is_recovery: boolean;
}

// Call only AFTER Auth has validated the exact bearer token. Decoding by itself
// does not verify a signature. AMR is issued by Auth, not editable user metadata.
function recoveryMethod(token: string, userId: string): boolean {
  try {
    const encoded = token.split(".")[1].replaceAll("-", "+").replaceAll("_", "/");
    const claims = JSON.parse(atob(encoded.padEnd(Math.ceil(encoded.length / 4) * 4, "=")));
    return claims.sub === userId && Array.isArray(claims.amr) && claims.amr.some(
      (entry: unknown) => {
        const method = typeof entry === "string"
          ? entry
          : entry && typeof entry === "object" && "method" in entry
          ? entry.method
          : null;
        return method === "recovery" || method === "invite";
      },
    );
  } catch {
    return false;
  }
}

export async function requireActor(
  req: Request,
  clients: Clients,
  adminOnly = false,
): Promise<Actor> {
  const header = req.headers.get("Authorization") ?? "";
  const match = /^Bearer\s+(\S+)$/i.exec(header);
  if (!match) throw new HttpError(401, "Please sign in again.");
  // A decoded JWT or user_metadata role is NOT an authorization decision.
  const { data: userData, error: userError } = await clients.admin.auth.getUser(match[1]);
  if (userError || !userData.user?.email) throw new HttpError(401, "Please sign in again.");
  const { data: profile, error } = await clients.admin.from("profiles")
    .select("id,role,is_active,must_change_password,sessions_revoked_at").eq("id", userData.user.id).maybeSingle();
  if (error) throw new HttpError(503, "Could not verify account access. Please try again.");
  if (!profile?.is_active || !["staff", "registrar", "admin"].includes(profile.role)) {
    throw new HttpError(
      403,
      "Your account is inactive or has not been set up. Contact your Admin.",
    );
  }
  if (profile.sessions_revoked_at) {
    let session: string | null = null;
    try {
      const encoded = match[1].split('.')[1].replaceAll('-', '+').replaceAll('_', '/');
      session = JSON.parse(atob(encoded.padEnd(Math.ceil(encoded.length / 4) * 4, '='))).session_id;
    } catch { /* The token was authenticated above; missing session fails closed. */ }
    const check = await clients.admin.rpc("staff_session_is_current", {
      p_user: userData.user.id, p_session: session,
    });
    if (check.error || check.data !== true) throw new HttpError(401, "Your account changed. Please sign in again.");
  }
  const isRecovery = recoveryMethod(match[1], userData.user.id);
  if (adminOnly && (profile.role !== "admin" || profile.must_change_password || isRecovery)) {
    throw new HttpError(403, "An active Admin with a completed password setup is required.");
  }
  return { ...profile, email: userData.user.email, is_recovery: isRecovery } as Actor;
}

export async function readBody(req: Request): Promise<Record<string, unknown>> {
  // Enforce the byte limit WHILE reading, including chunked/multibyte bodies.
  // req.text() would allocate the entire attacker-controlled body first.
  const limit = 16384;
  if (Number(req.headers.get("Content-Length")) > limit) {
    await req.body?.cancel();
    throw new HttpError(413, "Request is too large.");
  }
  const reader = req.body?.getReader();
  const chunks: Uint8Array[] = [];
  let length = 0;
  if (reader) {
    try {
      while (true) {
        const chunk = await reader.read();
        if (chunk.done) break;
        length += chunk.value.byteLength;
        if (length > limit) {
          await reader.cancel();
          throw new HttpError(413, "Request is too large.");
        }
        chunks.push(chunk.value);
      }
    } finally {
      reader.releaseLock();
    }
  }
  const bytes = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  try {
    const body = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
    if (!body || typeof body !== "object" || Array.isArray(body)) throw new Error();
    return body;
  } catch {
    throw new HttpError(400, "Send a valid JSON request.");
  }
}

export function requiredText(body: Record<string, unknown>, key: string, max: number): string {
  const value = body[key];
  if (typeof value !== "string" || !value.trim() || value.trim().length > max) {
    throw new HttpError(400, `Enter a valid ${key.replaceAll("_", " ")}.`);
  }
  return value.trim();
}

export function optionalUuid(value: unknown, label: string): string | null {
  if (value === null || value === undefined || value === "") return null;
  if (
    typeof value !== "string" ||
    !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)
  ) {
    throw new HttpError(400, `Choose a valid ${label}.`);
  }
  return value;
}

const cors = {
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Vary": "Origin",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
  "Cache-Control": "no-store",
};

// Native clients have no Origin header. Browser clients must match an exact
// configured origin, including the port; never reflect arbitrary origins.
export function corsForOrigin(
  origin: string | null,
  allowedOrigins = Deno.env.get("ALLOWED_WEB_ORIGINS") ?? "",
  developmentOrigins = Deno.env.get("DEVELOPMENT_WEB_ORIGINS") ?? "",
): Record<string, string> | null {
  if (origin === null) return { ...cors };
  // Separate opt-in development setting; never permit wildcard/LAN origins.
  const development = developmentOrigins.split(",").map((v) => v.trim()).filter((v) => {
    try {
      const url = new URL(v);
      return url.origin === v && url.protocol === "http:" &&
        ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);
    } catch { return false; }
  });
  const allowed = allowedOrigins.split(",").map((value) => value.trim()).filter((value) => {
    try {
      const url = new URL(value);
      return ["http:", "https:"].includes(url.protocol) && url.origin === value;
    } catch {
      return false;
    }
  });
  return [...allowed, ...development].includes(origin) ? { ...cors, "Access-Control-Allow-Origin": origin } : null;
}

export function endpoint(
  action: (req: Request, clients: Clients) => Promise<Record<string, unknown>>,
  factory: () => Clients = createClients,
): (req: Request) => Promise<Response> {
  return async (req) => {
    const headers = corsForOrigin(req.headers.get("Origin"));
    if (headers === null) {
      return new Response(JSON.stringify({ message: "This website is not allowed." }), {
        status: 403,
        headers: { ...cors, "Content-Type": "application/json", "Cache-Control": "no-store" },
      });
    }
    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers });
    let status = 200;
    let body: Record<string, unknown>;
    try {
      if (req.method !== "POST") throw new HttpError(405, "Use POST for this operation.");
      // Do not load privileged clients for an obviously unauthenticated request.
      if (!/^Bearer\s+\S+$/i.test(req.headers.get("Authorization") ?? "")) {
        throw new HttpError(401, "Please sign in again.");
      }
      body = await action(req, factory());
    } catch (error) {
      status = error instanceof HttpError ? error.status : 500;
      body = {
        message: error instanceof HttpError
          ? error.message
          : "The operation could not be completed. Please try again.",
      };
      // Never log request bodies, passwords, tokens, or raw Auth responses.
    }
    return new Response(JSON.stringify(body), {
      status,
      headers: { ...headers, "Content-Type": "application/json", "Cache-Control": "no-store" },
    });
  };
}
