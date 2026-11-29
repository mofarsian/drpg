-- Optional: run the housekeeping every hour. First enable the extension: Database > Extensions > pg_cron.
select cron.schedule('drpg-cleanup', '23 * * * *', 'select drpg_cleanup()');
-- To remove it later:  select cron.unschedule('drpg-cleanup');
