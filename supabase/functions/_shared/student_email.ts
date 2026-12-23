export interface StudentEmailEvent {
  action: string;
  reference: string;
  role: string | null;
  step: number | null;
  total: number;
  next_role: string | null;
}

export const studentEmailFooter =
  "You received this because a clearance request was submitted with this email address. If this isn't you, contact the Registrar.";
const instructions =
  "Open the EVSU Clearance website or app and check your status with your reference number.";
const escapeHtml = (value: string) =>
  value.replace(/[&<>"']/g, (c) => ({
    "&": "&amp;",
    "<": "&lt;",
    ">": "&gt;",
    '"': "&quot;",
    "'": "&#39;",
  }[c]!));

// Email-safe fallback fonts; colors match DESIGN.md (no remote assets or links).
const colors = {
  maroon: "#800000",
  cream: "#FAF9F5",
  ink: "#141413",
  muted: "#6C6A64",
  border: "#E6DFD8",
};

export function renderStudentEmail(event: StudentEmailEvent) {
  let status: string;
  let next: string;
  const review = event.next_role
    ? `Your request is waiting for ${event.next_role} review.`
    : "Your request is waiting for Registrar final confirmation.";
  switch (event.action) {
    case "note_added":
      return {
        subject: "EVSU Clearance: Request note",
        text: "A signatory added a note. Open the system to view it\n\n" + studentEmailFooter,
        html: "<p>A signatory added a note. Open the system to view it</p><p>" + studentEmailFooter + "</p>",
      };
    case "submitted":
      status = "Request submitted";
      next = "The Registrar will verify your request before signatory review.";
      break;
    case "verified":
      status = "Registrar verified";
      next = review;
      break;
    case "approved":
      if (
        !event.role || !Number.isInteger(event.step) || !Number.isInteger(event.total) ||
        event.step! < 1 || event.step! > event.total
      ) throw new Error("Invalid approval snapshot");
      status = `${event.role} approved - step ${event.step} of ${event.total}`;
      if (event.step === event.total) status += ". All signatories approved";
      next = review;
      break;
    case "rejected":
      status = "Request rejected";
      next = "Open the app to see the reason and resubmit.";
      break;
    case "confirmed":
      status = "Clearance completed";
      next = "View your completed clearance, completion date, and QR code in Check status.";
      break;
    case "resubmitted":
      status = "Request resubmitted";
      next = "Your request resumes at the step that rejected it. Earlier approvals are kept.";
      break;
    default:
      throw new Error("Unsupported student email event");
  }
  if (!event.reference) throw new Error("Missing reference");
  const subject = `EVSU Clearance: ${status} (${event.reference})`;
  const paragraphs = [
    `Reference code: ${event.reference}`,
    `Status: ${status}.`,
    `Next step: ${next}`,
    instructions,
  ];
  const text = ["EVSU Ormoc Student Clearance", ...paragraphs, studentEmailFooter].join("\n\n");
  const html = `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"></head>
<body style="margin:0;background:${colors.cream};color:${colors.ink};font-family:Arial,sans-serif;line-height:1.5">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="${colors.cream}"><tr><td style="padding:24px 16px">
<div style="max-width:560px;margin:0 auto;border-top:4px solid ${colors.maroon};padding-top:16px">
<h1 style="font-family:Georgia,serif;font-size:24px;font-weight:400;color:${colors.maroon}">EVSU Ormoc Student Clearance</h1>
${
    paragraphs.map((p) => `<p style="font-size:15px;margin:0 0 16px">${escapeHtml(p)}</p>`).join(
      "\n",
    )
  }
<p style="border-top:1px solid ${colors.border};padding-top:16px;font-size:13px;color:${colors.muted}">${
    escapeHtml(studentEmailFooter)
  }</p>
</div></td></tr></table></body></html>`;
  return { subject, text, html };
}
