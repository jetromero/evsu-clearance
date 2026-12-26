import type { Clients } from "./platform.ts";

// Fixed stage/reason codes only. Never store request bodies, addresses, OTPs,
// tokens, headers, provider response bodies or arbitrary exception messages.
export async function studentFailure(clients: Clients, action: string, stage: string, reason: string) {
  try {
    const { error } = await clients.admin.rpc("record_student_service_failure", {
      p_action: action, p_stage: stage, p_reason: reason,
    });
    if (error) console.error("student_diagnostic_write_failed", action, stage);
  } catch {
    console.error("student_diagnostic_write_failed", action, stage);
  }
}

export function databaseReason(error: { code?: string }): string {
  return /^[A-Z0-9]{5,12}$/.test(error.code ?? "") ? error.code! : "database_error";
}
