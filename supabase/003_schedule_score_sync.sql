-- Run after deploying the sync-scores function. Checks scores every 5 minutes.
-- First save two secrets (SQL editor), with your own values:
--   select vault.create_secret('https://YOUR-PROJECT.supabase.co', 'project_url');
--   select vault.create_secret('the same long random text you set as SYNC_SECRET', 'sync_secret');
create extension if not exists pg_cron; create extension if not exists pg_net;
select cron.schedule('seed-pool-scores', '*/5 * * * *', $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/sync-scores',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-sync-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'sync_secret')),
    body := '{}'::jsonb)
  where now() between '2027-03-16' and '2027-04-07' $$);
