/**
 * Live sync backend.
 *
 * Both values below are meant to be public — the publishable key identifies
 * the project, it does not grant access. Everything is gated by row-level
 * security in the database: a device must sign in anonymously and then know a
 * game's join code before it can read or write anything at all. Checking this
 * file into a public repository is the intended setup.
 *
 * Set ENABLED to false to run the app purely local, with no backend calls.
 */
window.CHIP_LEDGER_CONFIG = {
  ENABLED: true,
  SUPABASE_URL: "https://myhuwlnjitadbekszple.supabase.co",
  SUPABASE_KEY: "sb_publishable_0grPB6kek70VgIDIn2YLDg_IPUDFS2b"
};
