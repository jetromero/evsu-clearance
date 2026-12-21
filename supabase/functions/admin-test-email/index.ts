import { endpoint } from "../_shared/platform.ts";
import { sendTestEmail } from "../_shared/test_email.ts";

Deno.serve(endpoint(sendTestEmail));
