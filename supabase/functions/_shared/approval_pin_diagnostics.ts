import { EmailError, emailProviderName } from "./email.ts";
import type { Clients } from "./platform.ts";

export async function approvalPinFailure(
  clients: Clients,
  context: {
    actor_id: string | null;
    request_id: string | null;
    action: string | null;
    stage: string;
  },
  error: unknown,
) {
  const item = error && typeof error === "object" ? error as Record<string, unknown> : {};
  const safeCode = (value: unknown) =>
    typeof value === "string" && /^[a-zA-Z0-9_]{1,100}$/.test(value) ? value : null;
  const sqlstate = typeof item.code === "string" && /^[0-9A-Z]{5}$/.test(item.code)
    ? item.code
    : null;
  const knownDetail = [
    "release_registrar_required",
    "release_not_completed",
    "release_already_recorded",
    "release_completion_invalid",
    "open_holds",
  ];
  const knownCode = ["pin_cooldown", "invalid_pin_issue_response"];
  const row = {
    ...context,
    provider: emailProviderName(),
    // SQL supplies fixed detail codes. EmailError messages are also fixed codes.
    // Never store raw provider messages, recipients, JWTs, PINs or request bodies.
    reason: error instanceof EmailError
      ? safeCode(error.message) ?? "email_error"
      : knownDetail.includes(String(item.details))
      ? String(item.details)
      : knownCode.includes(String(item.code))
      ? String(item.code)
      : sqlstate ?? (typeof item.status === "number" ? `http_${item.status}` : "unexpected_error"),
    sqlstate,
    http_status: typeof item.status === "number" ? item.status : null,
  };
  console.error("approval_pin_failed", JSON.stringify(row));
  try {
    const result = await clients.admin.from("approval_pin_diagnostics").insert(row);
    if (result.error) console.error("approval_pin_diagnostic_write_failed");
  } catch {
    console.error("approval_pin_diagnostic_write_failed");
  }
}
