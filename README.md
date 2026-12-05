# DRPG

A turn-based dice RPG for 2 to 10 players, as an installable web app (PWA). Local hot-seat play works offline; online play uses Supabase.

## What is in this folder

| Folder / file | What it is |
|---|---|
| `app/` | **The game. Upload the contents of this folder to your web host.** |
| `app/config.js` | Your Supabase URL and key. Yours alone: updates never overwrite it. |
| `supabase/schema.sql` | Complete database setup for a new project. |
| `supabase/upgrade-v3.sql` | Upgrade for a project built with the earlier versions of the game. |
| `supabase/functions/verify-match/` | The function that checks finished matches and records stats. |
| `supabase/cleanup-schedule.sql` | Optional hourly cleanup of old rooms. |
| `verify/` | Tests for the verification logic (`node verify/test-core.mjs` and the others). |
| `build.py` | Run after editing anything in `app/` (see "Changing the game"). |

## Setting it up (in this order)

1. **Database.** In the Supabase SQL Editor run `supabase/schema.sql` (new project) or `supabase/upgrade-v3.sql` (you already used an earlier version). The upgrade replaces the seat table's open policies, so run it while nobody is mid-match.
2. **Keys.** In `app/config.js` paste the Project URL and the *publishable* (anon) key from Project Settings > API. Never the secret key.
3. **Verification function** (recommended). With the Supabase CLI: `supabase login`, `supabase link --project-ref <your-ref>`, `supabase functions deploy verify-match`. It reads its own keys from the platform; nothing to configure. Without it the game still works, but online results are only counted on the player's own device and are labelled as not verified.
4. **Host the `app/` folder over HTTPS** (needed for install and offline): Netlify (drag the folder onto the dashboard), Cloudflare Pages, GitHub Pages or Vercel all work. Put your `Redaction35-Regular.woff2` and `.otf` font files next to `index.html`; they are not included here.
5. **Optional cleanup.** Enable the `pg_cron` extension (Database > Extensions) and run `supabase/cleanup-schedule.sql`, or run `select drpg_cleanup();` now and then.

Installing: Chrome and Edge offer an install button in the address bar; on iPhone use Share > Add to Home Screen.

## How versions stay in sync

Every build stamps a hash of the rules (`engine.js`) and a protocol number. Players announce them when joining a room. A player on a different version is told to reload and is not let into the match, and the host cannot start while someone is out of date. The service worker always fetches the newest files when online, and shows an "update available" bar that waits until a match is over.

## How stats are verified

When a match ends, each player's browser calls `verify-match`. The function reads the room's message log and replays the whole match with the same rules the browsers use. It only counts a match if:

- the log is a complete, finished match that was started by the room's owner;
- every move was made by the account that controlled that hero (the database records who sent each message, not the sender);
- at least two different accounts played, never one account on both teams, and the match lasted at least 8 turns.

Stats are written only by the function, once per match, and players cannot write them. Illegal moves, forged senders, instant turn skips and enemy takeovers are ignored by both the players' games and the replay.

**What this does not stop:** two friends who agree to play a real, legal match to farm results. Credit goes to the account that sat in each hero's seat when the match began, even if a teammate took over later.

## Changing the game

Edit files in `app/`, then run `python3 build.py`. It refreshes the version stamp, the service worker's version, the server copy of the rules (`supabase/functions/verify-match/engine.mjs`) and the setup SQL shown in the app. **If you change `engine.js`, redeploy the function** (step 3), otherwise the server would check matches with old rules.

Tests: `node verify/test-core.mjs`, `node verify/test-replay.mjs`, `node verify/test-edge-cases.mjs` (Node 18 or newer).

## Known limits

- The SQL and the Edge Function were written and reviewed but not run against a live Supabase project; everything else was tested. Try one online match end to end after deploying.
- Online play needs a connection; a dropped player's seat is held for about 35 seconds, then teammates can take over.
- The installable app was tested in Chromium. Safari on iPhone installs through "Add to Home Screen" and may behave differently.

## GitHub

`cd` into this folder, then either `gh repo create drpg --private --source=. --push` (GitHub CLI), or create an empty repo on github.com and run `git init -b main && git add . && git commit -m "DRPG" && git remote add origin <repo-url> && git push -u origin main`.

The workflows in `.github/workflows/`:
- `ci.yml` runs the verification tests on every push and fails if you forgot `python3 build.py`.
- `pages.yml` publishes `app/` to GitHub Pages on every push to `main`. Set Settings > Pages > Source to "GitHub Actions", and add the repository variables `SUPABASE_URL` and `SUPABASE_ANON_KEY`. The workflow writes `config.js` from them, so the repo keeps an empty `config.js`. (Pages on a private repo needs a paid GitHub plan.)
- `function.yml` (optional) redeploys `verify-match` when it changes. Needs the secret `SUPABASE_ACCESS_TOKEN` and the variable `SUPABASE_PROJECT_REF`.

Never commit your Supabase *secret* key. The URL and publishable key are public by design (every visitor's browser downloads them), so they are safe in `config.js` if you would rather commit them.

## Loading states

Everything that waits has visible feedback, built from a few helpers in `app/ui.js` (the `Load` object), so new features can reuse them:

- `Load.run('Message', {sub:'detail', skel:'stage'}, asyncFn)`: shows a full-screen overlay only if the wait lasts longer than 180 ms (quick actions never flash it).
- `Load.busy(button, true, 'Label…')` / `Load.busy(button, false)`: turns a button into a disabled "spinner + label" while its action runs.
- `Load.sk.tiles(n)`, `Load.sk.form()`, `Load.sk.stage()`: shimmering placeholder blocks to drop into a panel while its data loads.
- The startup screen lives in `index.html` and is removed by `Load.ready()`. It says "still loading" after 4 seconds and offers a Reload button if a game file fails to load.

All animation stops when the device asks for reduced motion.

## Film grain

A fine black-and-white grain sits over the whole app (the `#grain` layer in `index.html`, styled at the end of `styles.css`). Players choose Off, Subtle (default) or Strong in Settings, and the choice is remembered. It never receives clicks, stands still when "Reduced motion" is on or the device asks for less motion, and is hidden when printing or when the device asks for higher contrast. To change the look, edit the opacity values or the noise settings in the `#grain::before` rule.
