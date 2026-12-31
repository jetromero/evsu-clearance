import { HttpError } from "./platform.ts";

export function staffPasswordResetRedirect(
  configured = Deno.env.get("PUBLIC_SITE_URL"),
): string {
  try {
    const url = new URL(configured ?? "");
    const local = ["localhost", "127.0.0.1", "[::1]"].includes(url.hostname);
    if (
      (url.protocol === "https:" || (url.protocol === "http:" && local)) &&
      url.pathname === "/" && !url.username && !url.password && !url.search &&
      !url.hash
    ) {
      return new URL("/auth/reset-password", url).href;
    }
  } catch {
    /* Fail closed: never fall back to a stale host or native scheme. */
  }
  throw new HttpError(
    503,
    "Password reset is not configured. Contact your Admin.",
  );
}
