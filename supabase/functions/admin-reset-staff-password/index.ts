import { endpoint } from "../_shared/platform.ts";
import { resetStaffPassword } from "../_shared/recovery.ts";

Deno.serve(endpoint(resetStaffPassword));
