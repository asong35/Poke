# Chip Ledger

A buy-in tracker for a home no-limit hold'em cash game. Add players, tap to log
buy-ins, enter final chip counts, and get the shortest list of who-pays-who at
the end of the night.

No accounts, no server, no cost. It's one HTML file that runs entirely in the
browser and saves to that device's local storage.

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
- **Copy summary** puts a plain-text rundown on the clipboard for the group
  chat.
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

Past games are listed on the **Games** tab.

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
- Data lives on the one device that opens the app — treat whoever's tracking as
  the host. There's no sync between phones.
- Clearing your browser's site data for this page erases saved games.

## Files

| File | Purpose |
| --- | --- |
| `index.html` | The whole app — markup, styles, and logic |
| `manifest.webmanifest` | Add-to-home-screen metadata |
| `sw.js` | Service worker for offline use |
| `icon.svg`, `icon-maskable.svg` | App icons |
