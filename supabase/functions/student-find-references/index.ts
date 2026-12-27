import { studentEndpoint } from "../_shared/student_identity.ts";

Deno.serve(studentEndpoint("recover"));
