import { endpoint } from "../_shared/platform.ts";
import { approvalPinAction } from "../_shared/approval_pins.ts";

Deno.serve(endpoint(approvalPinAction));
