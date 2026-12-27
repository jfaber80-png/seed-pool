# Seed Pool

Private seed pools for family and friends. Pick one team from each seed; every win is worth 10 points plus the seed.

- Static web app: plain HTML, CSS and JavaScript, no build step. Host it on GitHub Pages or anywhere else.
- Supabase (Postgres) holds accounts, pools and picks, and enforces who can see what.
- A scheduled function reads finished games every five minutes during the tournament.

Until `config.js` has a Supabase address, the app runs in **preview mode**: everything is saved in one browser.

## Try it on your computer

    npm start        # then open http://localhost:8080
    npm install && npm test

## Go live

1. **Create a Supabase project.** In the SQL editor, paste all of `supabase/setup.sql` and run it once.
2. **Set the site password** in the SQL editor: `select set_site_password('at least ten characters');` Pass `null` to open the site.
3. **Connect the app.** Put the project URL and publishable key in `config.js`. Never put a secret key there. Fill in `operatorName`, `contactEmail` and `governingState`.
4. **Host it.** Push to `main`. In the repository, Settings > Pages > Source: GitHub Actions. The workflow runs the tests, then publishes only the website files. Set a custom address on the same page, not in a file here, so the address is not listed in the code.
5. **Allow sign-in.** In Supabase, Authentication > URL Configuration: set the site's exact address as Site URL and as a redirect URL. Then connect an email sender under Authentication > Emails > SMTP Settings; without one, sign-in emails reach only members of your Supabase team, two an hour. In the **Confirm sign up** and **Magic link** templates, use `docs/sign-in-email.html`, which sends a code and no link. Mail scanners and click tracking can break links.
6. **Make yourself site admin.** Sign in once on the site, then:
   `insert into site_admins select id from auth.users where email = 'you@example.com';`
7. **Load the test pool** (optional): run `supabase/test-pool.sql`.
8. **Turn on scores.** With the Supabase CLI linked to the project:

       npm run copy-engine
       supabase secrets set SYNC_SECRET=<long random text> SEASON_IDS=2027,2027w
       supabase functions deploy sync-scores --no-verify-jwt

   Then follow the notes in `supabase/003_schedule_score_sync.sql` and run it.

A database set up before December 26, 2026 also needs `supabase/migrations/003_contacts_and_alerts.sql`, run once in the SQL editor. `setup.sql` already includes it.

## Site-wide switches

| Switch | How |
| --- | --- |
| Site password | `select set_site_password('...')`, or `null` for none |
| Turn on a full pool by hand | Manage > Plan, as site admin |

The password screen and the page code can be downloaded by anyone, as on any GitHub Pages site. What the password protects is everything in the database: without it nobody can create or join a pool.

## Each season

Men's seasons have ids like `2027`, women's like `2027w`. The score sync relies on that `w`.

- On selection day, a site admin opens Your name > Tournaments and loads the men's and women's teams once each, for every pool. Paste region, seed and team, one per line. After the team you can add record, conference finish (3SEC is third in the SEC; tied teams share a place), NET rank, Q1, Q2, Q3 and Q4, in that order, any of them blank. An existing database needs `supabase/migrations/005_team_details.sql` for the 2026 details. Opening round pairings go on the same seed; the score feed replaces them with the winner.
- List regions so the first two meet in one national semifinal and the last two in the other.
- To add another season, insert a row in `seasons`, set `SEASON_IDS`, and change the dates in the schedule.

## Where things are

| Path | What it does |
| --- | --- |
| `js/engine.js` | Scoring, ranking, ties, best possible, forecasts, field lists. No page code. |
| `js/app.js` | Pages and actions |
| `js/store-local.js`, `js/store-supabase.js` | Preview and live storage, same methods |
| `js/legal.js` | About, terms, privacy notice, entertainment only page (drafts) |
| `supabase/` | Tables, access rules, season data, test pool, score sync. Edit `migrations/`, then run `node supabase/make-seed.mjs` to rebuild `setup.sql` |
| `tests/` | Scoring tests, and attempts to break the access rules in a real Postgres |

## Rules the database enforces

- Nobody in a pool, the manager included, can read another person's picks before the lock.
- After the lock, players cannot change picks, and the manager cannot change lock time or scoring.
- The database allows a manager to add entries for people without accounts, labeled if after the lock. The app has no screen for it.
- Only a pool's manager can see its players' emails. Only site admins can list who asked for new game alerts.
- Only site admins and the score feed can change results. An admin's fix is never overwritten by the feed.

## Known limits

- The score feed is ESPN's public scoreboard address. It is undocumented, can change without notice, and its terms should be checked before a public launch. The results editor in Manage is the backup.
- Forecasts use seed strength only.
- Paid upgrades are not connected to a payment company. Free pools are capped at 25 entries by the database; the other full-pool features are hidden in the app only.
- There are no email reminders yet. The Share tab writes updates for you to paste.

## No money
Pools are for entertainment only. The app and database have no fields for entry amounts, prizes or payments, and the terms prohibit real-money wagering. A database set up before December 27, 2026 needs `supabase/migrations/006_remove_money.sql`, run once. It deletes any money data saved earlier.

## Terms and enforcement
When the terms change in a way that matters, change `TERMS_VERSION` in `js/legal.js` and run `update public.site_settings set terms_version = '...'` with the same date. Everyone is asked to accept again. `docs/COMPLIANCE.md` has the launch gates and the takedown procedure. A live database at any point since update 1 needs only `supabase/update-6.sql`. The About page (`#about`) shows only after the site password, like every other page.
