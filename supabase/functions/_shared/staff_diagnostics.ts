import type { Clients } from "./platform.ts";

// Store actual upstream error codes and status, never bodies, tokens, passwords,
// email addresses or provider messages (which can contain credentials).
export async function staffFailure(
  clients: Clients,
  operation: string,
  stage: string,
  error: unknown,
) {
  try {
    const item = error && typeof error === "object"
      ? error as Record<string, unknown>
      : {};
    const safe = (v: unknown, fallback: string) =>
      typeof v === "string" && /^[a-zA-Z0-9_:-]{1,100}$/.test(v) ? v : fallback;
    const { error: writeError } = await clients.admin.from(
      "staff_account_diagnostics",
    ).insert({
      operation,
      stage,
      error_code: safe(
        item.code,
        typeof item.status === "number"
          ? `http_${item.status}`
          : "unclassified_error",
      ),
      exception_type: safe(item.name, "ServiceError"),
      http_status: typeof item.status === "number" ? item.status : null,
    });
    if (writeError) {
      console.error("staff_diagnostic_write_failed", operation, stage);
    }
  } catch {
    console.error("staff_diagnostic_write_failed", operation, stage);
  }
}
