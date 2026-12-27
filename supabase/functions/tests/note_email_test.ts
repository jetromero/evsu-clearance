import { renderStudentEmail } from "../_shared/student_email.ts";

Deno.test("Note email uses only fixed text, even when snapshot fields contain private details", () => {
  const mail = renderStudentEmail({ action: "note_added", reference: "PRIVATE REFERENCE",
    role: "PRIVATE HOLD", step: null, total: 0, next_role: "PRIVATE NOTE" });
  if (JSON.stringify(mail).includes("PRIVATE")) throw new Error("Private content leaked");
  if (!mail.text.includes("A signatory added a note. Open the system to view it")) {
    throw new Error("Missing fixed note notification");
  }
});
