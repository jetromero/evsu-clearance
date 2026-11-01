import { notificationWorker } from "../_shared/notifications.ts";

// Sends durable alerts captured from real Supabase Auth session creation.
Deno.serve(notificationWorker(true));
