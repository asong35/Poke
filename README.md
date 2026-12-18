# Chip Ledger

A buy-in tracker for a home no-limit hold'em cash game. Add players, tap to log
buy-ins, enter final chip counts, and get the shortest list of who-pays-who at
the end of the night.

No accounts, no cost. It runs in the browser and saves to the device's local
storage. When you want the whole table logging buy-ins from their own phones,
hit **Go live**. That syncs the game through a free Supabase backend.

## Use it

Open `index.html` — from a web host, or by double-clicking the file.

> Browsers block local storage on `file://` pages, so a double-clicked copy
> works but forgets everything when you close the tab. Serve it over http(s)
> (see below) if you want games to stick around.

### Put it on your phone

Host it (GitHub Pages is free — see below), open the URL in Safari or Chrome,
then **Share → Add to Home Screen**. It launches full screen like a native app
and works offline after the first load.

## Publishing on GitHub Pages

1. Push this branch to GitHub.
2. Repo **Settings → Pages**.
3. Under **Source**, pick **Deploy from a branch**, choose the branch and the
   `/ (root)` folder, then **Save**.
4. A minute later it's live at `https://<user>.github.io/<repo>/`.

Nothing to build — the files are served as-is.

## How it works

**Buy-ins tab**

- Add everyone at the table by name.
- Each player has one-tap buttons for your quick amounts, plus `…` for an
  odd number.
- **Edit buy-ins & player** opens that player's individual buy-ins — change any
  amount, delete a mistaken one, rename the player, or remove them entirely.
- **Quick amounts** at the bottom sets the three one-tap buttons. New games
  inherit the amounts from your last one.

**Cash out & settle tab**

- Enter each player's final chip count. Net win/loss appears next to it.
- The **Difference** tile compares total cash-outs against total buy-ins. It
  should read `$0`; anything else means the chips are miscounted, and a banner
  says so before anyone pays out.
- **Who pays who** reduces everything to the fewest possible transfers — with
  N players you'll never get more than N−1 payments.
- **Share results** opens your phone's share sheet with a link to the final
  table — nets, who pays who, the lot. **Copy text** still gives you a
  plain-text rundown instead.
- **Mark game finished** archives the night; it stays readable and can be
  reopened.

**All-time tab** (home screen)

- Every player's cumulative net across all your games, ranked best to worst.
- Each player shows games played, a W–L record, and their running total.
- **Game by game** expands to lifetime bought-in vs cashed-out, their average
  night, best and worst results, and every individual game — tap any one to
  jump straight into it.
- A game counts toward someone's record only once their cash-out is entered;
  until then it's listed as **open** and the banner at the top says how many
  are still outstanding.

- **Share standings** sends the whole table's running totals the same way.

Past games are listed on the **Games** tab.

## Sharing

**Share results** (end of a game) and **Share standings** (All-time tab) each
produce a link. Send it to the group chat and anyone can open the numbers on
their own phone — no app, no account, nothing to install.

The entire snapshot is packed into the part of the URL after the `#`, which
browsers never transmit to the server. So the host never sees anyone's numbers;
the only people who can read a snapshot are the ones you send the link to.
Treat the link itself as the secret — anyone who gets hold of it can see the
names and amounts inside.

A snapshot is a photo, not a feed. It shows the game exactly as it stood when
you shared it and never updates; share again to send a newer one. Opening
someone else's link never touches your own saved games — dismiss it with
**Open my own ledger** and you're back in yours.

## Live games

Open a game and tap **Go live** on the Buy-ins tab. Enter your name, which is
shown in the activity feed. You'll get a 4-digit code and a **Share
invite** link. Friends open the link, or tap **Join a game** and type the code.
From then on, everyone on the game sees every buy-in, edit, removal, cash-out
and rename within a second or two.

- **Anyone with the code can edit**, so share it only with the table. The
  server picks every code, a phone that gets 8 wrong codes in 10 minutes is
  locked out for a while, and a code is released after its game has been idle
  for 2 days. Reopen an old game and tap the pill to get it a fresh code. The
  **Activity** feed under the game shows who logged what and when. Any buy-in
  can be fixed or removed by anyone, from its player's *Edit buy-ins* list.
- The pill in the header shows the connection. **Live · 3** means three phones
  are connected, **Connecting** means it's reconnecting, and **Offline** means
  changes can't reach the others. Tap the pill to bring up the invite again.
- A change you make while offline won't save to the shared game. The app tells
  you, and it snaps back to the shared copy once you reconnect.
- Every phone keeps its own copy of the game. A live game still counts in that
  phone's All-time standings, and the phone still shows the last copy it saw
  while offline.
- Tapping × on a live game removes it **from that phone only**; it stays live
  for everyone else, and you can rejoin with the same code.

How it's built: each phone signs in anonymously, and knowing a game's code is
the only way to become a member of that game. Row-level security keeps every
other game invisible. The database itself writes the activity feed, using
triggers, and that feed is the only thing pushed over the realtime connection.
Each phone refetches the game when it hears about a change. Schema and policies
are in `supabase/migrations/`.

**Free-tier caveat:** Supabase pauses a free project after about a week with no
activity. If a live game won't connect after a quiet stretch, resume the
`chip-ledger` project from the Supabase dashboard, which takes a minute or two.
Games you haven't put live never touch the backend, so they always work.

## Notes

- Money is stored internally in whole cents, so repeated buy-ins and splits
  don't drift by a penny.
- All-time standings match players **by name** across games (case and spacing
  are ignored, so `bea` and `Bea` are the same person). Spell everyone the same
  way each night.
- Typed the same person two ways — `kevin` early on, `Kevin M` once a second
  Kevin showed up? Open their breakdown on the All-time tab and hit
  **Rename / merge**. Renaming to a name that already exists folds the two
  records into one, across every game at once.
- A game that isn't live lives only on the device that created it. Go live to
  share it.
- Clearing your browser's site data for this page erases saved games.

## Files

| File | Purpose |
| --- | --- |
| `index.html` | The whole app — markup, styles, and logic |
| `live.js` | Live-sync layer: talks to Supabase, knows nothing about the UI |
| `config.js` | Supabase project URL and publishable key (public by design) |
| `vendor/supabase.js` | Pinned supabase-js 2.58.0, served locally |
| `supabase/migrations/` | Database schema, security policies and feed triggers |
| `manifest.webmanifest` | Add-to-home-screen metadata |
| `sw.js` | Service worker for offline use |
| `icon.svg`, `icon-maskable.svg` | App icons |
