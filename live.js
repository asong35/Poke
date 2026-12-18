/*
 * Chip Ledger live sync — a thin wrapper over Supabase.
 *
 * Knows nothing about the UI. Every device signs in anonymously; knowing a
 * game's join code is what lets a device in (join_game on the server). All
 * writes go straight to the tables, and every change fans out to the other
 * devices through one realtime feed: inserts into `events`, which the
 * database writes itself from triggers. On hearing one, a client refetches.
 */
(function () {
  "use strict";

  var cfg = window.CHIP_LEDGER_CONFIG || {};
  var sb = null, authP = null;

  function available() {
    return !!(cfg.ENABLED && cfg.SUPABASE_URL && cfg.SUPABASE_KEY &&
              window.supabase && window.supabase.createClient);
  }

  function client() {
    if (!sb) {
      sb = window.supabase.createClient(cfg.SUPABASE_URL, cfg.SUPABASE_KEY, {
        auth: { persistSession: true, autoRefreshToken: true, storageKey: "chipledger.auth" }
      });
    }
    return sb;
  }

  function must(res) {
    if (res.error) throw res.error;
    return res.data;
  }

  function ensureAuth() {
    if (authP) return authP;
    authP = client().auth.getSession().then(function (r) {
      var sess = r.data && r.data.session;
      if (sess && sess.user) return sess.user.id;
      return client().auth.signInAnonymously().then(function (res) {
        return must(res).user.id;
      });
    });
    authP.catch(function () { authP = null; });   // let the next call retry
    return authP;
  }

  function randomInts(n) {
    var a = new Uint32Array(n);
    if (window.crypto && crypto.getRandomValues) crypto.getRandomValues(a);
    else for (var i = 0; i < n; i++) a[i] = Math.floor(Math.random() * 4294967296);
    return a;
  }

  // Codes are four digits picked by the server (older games may still have
  // an 8-character one, shown as XXXX-XXXX).
  function cleanCode(c) { return String(c || "").toUpperCase().replace(/[^A-Z0-9]/g, ""); }
  function formatCode(c) { c = cleanCode(c); return c.length === 8 ? c.slice(0, 4) + "-" + c.slice(4) : c; }

  function uuid() {
    if (window.crypto && crypto.randomUUID) return crypto.randomUUID();
    var r = randomInts(4), h = "";
    for (var i = 0; i < 4; i++) h += ("00000000" + r[i].toString(16)).slice(-8);
    return h.slice(0, 8) + "-" + h.slice(8, 12) + "-4" + h.slice(13, 16) + "-" +
      ((parseInt(h[16], 16) & 3) | 8).toString(16) + h.slice(17, 20) + "-" + h.slice(20, 32);
  }

  function iso(ms) { return new Date(ms || Date.now()).toISOString(); }
  function intPresets(p) {
    return (p || []).map(function (v) { var n = Math.round(Number(v)); return isFinite(n) && n > 0 ? n : 0; });
  }

  /** Uploads a local game and makes this device its host. */
  function createGame(session, device) {
    return ensureAuth().then(function () {
      var gameId = uuid();
      var attempt = function (tries) {
        return client().from("games").insert({
          id: gameId, name: session.name, status: session.status || "active",
          presets: intPresets(session.presets), played_at: iso(session.createdAt)
        }).select("join_code").single().then(function (res) {
          // Two games grabbing the same free code at the same instant: try again.
          if (res.error && res.error.code === "23505" && tries > 0 &&
              /join_code/.test(res.error.message || "")) return attempt(tries - 1);
          return must(res).join_code;
        });
      };
      return attempt(3).then(function (code) {
        return client().rpc("join_game", { p_code: code, p_device: device || null }).then(must).then(function () {
          // The caller hands over uuids for every player and buy-in, so its
          // local copy already matches the rows created here.
          var players = [], buyins = [];
          session.players.forEach(function (p, i) {
            var pid = p.id;
            players.push({
              id: pid, game_id: gameId, name: p.name, seat: i,
              cashout_cents: (p.cashout === null || p.cashout === undefined) ? null : p.cashout
            });
            p.buyins.forEach(function (b) {
              if (!(b.amount > 0)) return;
              buyins.push({ id: b.id, game_id: gameId, player_id: pid, amount_cents: b.amount, created_at: iso(b.at) });
            });
          });
          var step = players.length ? client().from("players").insert(players).then(must) : Promise.resolve();
          return step.then(function () {
            return buyins.length ? client().from("buyins").insert(buyins).then(must) : null;
          }).then(function () { return { gameId: gameId, code: code }; });
        });
      });
    });
  }

  /** Resolves to the game id, or null when no game has that code. */
  function join(code, device) {
    return ensureAuth().then(function () {
      return client().rpc("join_game", { p_code: cleanCode(code), p_device: device || null });
    }).then(function (res) {
      if (res.error) {
        if (/too many attempts/i.test(res.error.message || "")) {
          var e = new Error("too many attempts"); e.tooMany = true; throw e;
        }
        throw res.error;
      }
      return res.data || null;   // null: no game has that code
    });
  }

  function fetchGame(gameId) {
    return ensureAuth().then(function (me) {
      var c = client();
      return Promise.all([
        c.from("games").select("*").eq("id", gameId).maybeSingle(),
        c.from("players").select("*").eq("game_id", gameId).order("seat").order("created_at"),
        c.from("buyins").select("*").eq("game_id", gameId).order("created_at"),
        c.from("events").select("*").eq("game_id", gameId).order("id", { ascending: false }).limit(40),
        c.from("members").select("user_id,device_name").eq("game_id", gameId)
      ]).then(function (r) {
        return {
          me: me, game: must(r[0]), players: must(r[1]), buyins: must(r[2]),
          events: must(r[3]), members: must(r[4])
        };
      });
    });
  }

  /** Calls onChange whenever anything in the game changes. Returns unwatch(). */
  function watch(gameId, onChange, onStatus) {
    var ch = client().channel("game:" + gameId + ":" + uuid().slice(0, 8))
      .on("postgres_changes",
        { event: "INSERT", schema: "public", table: "events", filter: "game_id=eq." + gameId },
        function (payload) { onChange(payload && payload.new); })
      .subscribe(function (status) { if (onStatus) onStatus(status); });
    return function () { try { client().removeChannel(ch); } catch (e) {} };
  }

  var ops = {
    addPlayer: function (gameId, p, seat) {
      return client().from("players").insert({ id: p.id, game_id: gameId, name: p.name, seat: seat || 0 }).then(must);
    },
    renamePlayer: function (pid, name) {
      return client().from("players").update({ name: name }).eq("id", pid).then(must);
    },
    removePlayer: function (pid) {
      return client().from("players").delete().eq("id", pid).then(must);
    },
    setCashout: function (pid, cents) {
      return client().from("players").update({ cashout_cents: cents }).eq("id", pid).then(must);
    },
    addBuyin: function (gameId, pid, b) {
      return client().from("buyins").insert({ id: b.id, game_id: gameId, player_id: pid, amount_cents: b.amount }).then(must);
    },
    updateBuyin: function (bid, cents) {
      return client().from("buyins").update({ amount_cents: cents }).eq("id", bid).then(must);
    },
    removeBuyin: function (bid) {
      return client().from("buyins").delete().eq("id", bid).then(must);
    },
    updateGame: function (gameId, fields) {
      var f = {};
      Object.keys(fields).forEach(function (k) { f[k] = k === "presets" ? intPresets(fields[k]) : fields[k]; });
      return client().from("games").update(f).eq("id", gameId).then(must);
    }
  };

  /** The game's code, issuing a fresh one if the old code was released. */
  function reissueCode(gameId) {
    return ensureAuth().then(function () {
      return client().rpc("reissue_join_code", { p_game: gameId }).then(must);
    });
  }

  function leave(gameId) {
    return ensureAuth().then(function (me) {
      return client().from("members").delete().eq("game_id", gameId).eq("user_id", me).then(must);
    });
  }

  function setDeviceName(gameId, name) {
    return ensureAuth().then(function (me) {
      return client().from("members").update({ device_name: name }).eq("game_id", gameId).eq("user_id", me).then(must);
    });
  }

  window.ChipLive = {
    available: available, ensureAuth: ensureAuth, cleanCode: cleanCode, reissueCode: reissueCode,
    formatCode: formatCode, uuid: uuid, createGame: createGame, join: join, fetchGame: fetchGame,
    watch: watch, ops: ops, leave: leave, setDeviceName: setDeviceName
  };
})();
