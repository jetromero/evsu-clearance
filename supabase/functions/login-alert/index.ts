import { notificationWorker } from "../_shared/notifications.ts";

// Sends durable alerts captured from real Supabase Auth session creation.
// notificationWorker sends all email through _shared/email.ts's provider switch.
Deno.serve(notificationWorker(true));
