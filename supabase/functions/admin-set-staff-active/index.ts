import { setStaffActive } from "../_shared/handlers.ts";
import { endpoint } from "../_shared/platform.ts";

Deno.serve(endpoint(setStaffActive));
