import nodemailer from "npm:nodemailer@10.6.8";

export interface EmailMessage {
  to: string;
  subject: string;
  text: string;
  html?: string;
  idempotencyKey: string;
}

// Only fixed codes leave this module. Provider exceptions may contain secrets,
// recipients or message contents; never log or propagate those exceptions.
export class EmailError extends Error {
  constructor(code: string, public permanent = false) {
    super(code);
  }
}

// Safe operational context only; never expose sender addresses or credentials.
export function emailProviderName(): string {
  const value = (Deno.env.get("EMAIL_PROVIDER") ?? "resend").trim().toLowerCase();
  return ["resend", "smtp"].includes(value) ? value : "invalid";
}

export function emailAddress(value: unknown): string {
  if (typeof value !== "string" || /[\r\n]/.test(value)) {
    throw new EmailError("email_invalid_recipient", true);
  }
  const address = value.trim().toLowerCase();
  if (address.length > 254 || !/^[^\s<>@,;]+@[^\s<>@,;]+\.[^\s<>@,;]+$/.test(address)) {
    throw new EmailError("email_invalid_recipient", true);
  }
  return address;
}

export interface SmtpOptions {
  host: string;
  port: number;
  secure: boolean;
  requireTLS: boolean;
  auth: { user: string; pass: string };
  tls: { rejectUnauthorized: boolean; minVersion: "TLSv1.2" };
  pool: true;
  maxConnections: number;
  maxMessages: number;
  connectionTimeout: number;
  greetingTimeout: number;
  socketTimeout: number;
  logger: false;
  debug: false;
  disableFileAccess: true;
  disableUrlAccess: true;
}
export interface SmtpTransport {
  sendMail(message: Record<string, unknown>): Promise<{ accepted?: unknown[] }>;
  close(): void;
}
export interface EmailDependencies {
  env?: (name: string) => string | undefined;
  fetcher?: typeof fetch;
  smtpFactory?: (options: SmtpOptions) => SmtpTransport;
}

export async function sendEmail(
  message: EmailMessage,
  dependencies: EmailDependencies = {},
): Promise<void> {
  const get = dependencies.env ?? ((name: string) => Deno.env.get(name));
  const required = (name: string) => {
    const value = get(name);
    if (!value) throw new EmailError(`missing_${name}`);
    return value;
  };
  const to = emailAddress(message.to);
  if (/[\r\n]/.test(message.subject) || !/^[A-Za-z0-9/_-]{1,200}$/.test(message.idempotencyKey)) {
    throw new EmailError("email_invalid_message", true);
  }
  const from = required("NOTIFICATION_FROM_EMAIL").trim();
  if (/[\r\n]/.test(from)) throw new EmailError("email_invalid_sender");
  const mailbox = from.match(/^[^<>]*<([^<>]+)>$/)?.[1] ?? from;
  let sender: string;
  try {
    sender = emailAddress(mailbox);
  } catch {
    throw new EmailError("email_invalid_sender");
  }
  // Preserve existing Resend deployments when the new switch is not set yet.
  const provider = (get("EMAIL_PROVIDER") ?? "resend").trim().toLowerCase();
  if (provider === "resend") {
    const key = required("RESEND_API_KEY");
    try {
      const response = await (dependencies.fetcher ?? fetch)("https://api.resend.com/emails", {
        method: "POST",
        signal: AbortSignal.timeout(10000),
        headers: {
          Authorization: `Bearer ${key}`,
          "Content-Type": "application/json",
          "Idempotency-Key": message.idempotencyKey,
        },
        body: JSON.stringify({
          from,
          to: [to],
          subject: message.subject,
          text: message.text,
          ...(message.html === undefined ? {} : { html: message.html }),
        }),
      });
      if (!response.ok) {
        // Classify the test-sender restriction without retaining the response
        // text, which can include the recipient address.
        if (response.status === 403 && sender.endsWith("@resend.dev")) {
          await response.body?.cancel();
          throw new EmailError("resend_test_sender_restricted", true);
        }
        await response.body?.cancel();
        throw new EmailError(`email_http_${response.status}`, [400, 422].includes(response.status));
      }
      await response.body?.cancel();
      return;
    } catch (error) {
      if (error instanceof EmailError) throw error;
      throw new EmailError("email_transport_unavailable");
    }
  }
  if (provider !== "smtp") throw new EmailError("email_invalid_provider");
  const host = required("SMTP_HOST").trim();
  const port = Number(required("SMTP_PORT"));
  if (!host || /[\s/:]/.test(host) || !Number.isInteger(port) || port < 1 || port > 65535) {
    throw new EmailError("smtp_invalid_configuration");
  }
  // Hosted Supabase blocks these ports. Use 465 for Gmail, or a provider's
  // alternative submission port (for example 2525 with mandatory STARTTLS).
  if (port === 25 || port === 587) throw new EmailError("smtp_port_blocked");
  const options: SmtpOptions = {
    host,
    port,
    secure: port === 465,
    requireTLS: port !== 465,
    auth: { user: required("SMTP_USER"), pass: required("SMTP_PASSWORD") },
    tls: { rejectUnauthorized: true, minVersion: "TLSv1.2" },
    pool: true,
    maxConnections: 1,
    maxMessages: 1,
    connectionTimeout: 5000,
    greetingTimeout: 5000,
    socketTimeout: 10000,
    logger: false,
    debug: false,
    disableFileAccess: true,
    disableUrlAccess: true,
  };
  let transport: SmtpTransport | undefined;
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    transport = (dependencies.smtpFactory ?? ((config) => nodemailer.createTransport(config)))(
      options,
    );
    const result = await Promise.race([
      transport.sendMail({
        from,
        to: [{ address: to }],
        subject: message.subject,
        text: message.text,
        ...(message.html === undefined ? {} : { html: message.html }),
        // Stable across queue retries. SMTP does not guarantee deduplication.
        messageId: `<${message.idempotencyKey.replaceAll("/", "-")}@${sender.split("@")[1]}>`,
      }),
      new Promise<never>((_, reject) => {
        timer = setTimeout(() => reject(new EmailError("smtp_timeout")), 10000);
      }),
    ]);
    if (!result.accepted?.length) throw new EmailError("smtp_recipient_rejected", true);
  } catch (error) {
    if (error instanceof EmailError) throw error;
    const failure = error as { code?: string; responseCode?: number } | null;
    // Auth, quotas, network and TLS failures remain retryable after configuration
    // is fixed. Only an explicit permanent recipient rejection is terminal.
    if (failure?.code === "EENVELOPE" && (failure.responseCode ?? 0) >= 500) {
      throw new EmailError("smtp_recipient_rejected", true);
    }
    if (failure?.code === "EAUTH") throw new EmailError("smtp_authentication_failed");
    if (failure?.responseCode === 421 || failure?.responseCode === 454) {
      throw new EmailError("smtp_provider_temporarily_unavailable");
    }
    if (failure?.code === "ETIMEDOUT") throw new EmailError("smtp_timeout");
    if (failure?.code === "EDNS") throw new EmailError("smtp_dns_failed");
    if (failure?.code === "ETLS") throw new EmailError("smtp_tls_failed");
    if (failure?.code === "ECONNECTION" || failure?.code === "ESOCKET") {
      throw new EmailError("smtp_connection_failed");
    }
    throw new EmailError("smtp_delivery_unavailable");
  } finally {
    if (timer !== undefined) clearTimeout(timer);
    try {
      transport?.close();
    } catch { /* No raw provider errors. */ }
  }
}
