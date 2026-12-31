import { endpoint } from "../_shared/platform.ts";
import { changeStaffEmail } from "../_shared/staff_email_change.ts";
Deno.serve(endpoint(changeStaffEmail));
