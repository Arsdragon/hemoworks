-- HEMOWORKS support: every player has up to two threads, one per channel:
--   letter  letters anyone can send (bug reports, questions), answered by the developer
--   chat    the live chat of Supporter DLC owners
-- plus the messages of both, and daily quotas.
-- This file is for a fresh database. A database made before channels existed is upgraded with
-- migrations/0001_channels.sql (see README.md).
CREATE TABLE IF NOT EXISTS threads (
	player_id     TEXT NOT NULL,             -- 32 hex chars, made by the game on first contact
	channel       TEXT NOT NULL DEFAULT 'letter',  -- letter | chat
	key_hash      TEXT NOT NULL,             -- sha256 of the player's secret key (owner check, same in both threads)
	name          TEXT NOT NULL DEFAULT '',  -- optional name the player typed
	supporter     INTEGER NOT NULL DEFAULT 0,
	steam_id      TEXT NOT NULL DEFAULT '',
	status        TEXT NOT NULL DEFAULT 'open',   -- open | closed
	meta          TEXT NOT NULL DEFAULT '',  -- last system info the game attached (JSON)
	created       INTEGER NOT NULL,
	updated       INTEGER NOT NULL,
	unread_dev    INTEGER NOT NULL DEFAULT 0, -- player messages the developer has not read
	unread_player INTEGER NOT NULL DEFAULT 0, -- developer replies the player has not seen
	PRIMARY KEY (player_id, channel)
);
CREATE TABLE IF NOT EXISTS messages (
	id        INTEGER PRIMARY KEY AUTOINCREMENT,
	player_id TEXT NOT NULL,
	channel   TEXT NOT NULL DEFAULT 'letter',  -- the thread it belongs to: letter | chat
	sender    TEXT NOT NULL,                 -- player | dev
	kind      TEXT NOT NULL,                 -- letter | chat | reply
	topic     TEXT NOT NULL DEFAULT '',
	text      TEXT NOT NULL,
	ts        INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS messages_by_thread ON messages(player_id, channel, id);
CREATE INDEX IF NOT EXISTS threads_by_update ON threads(updated);
CREATE TABLE IF NOT EXISTS quota (
	bucket TEXT PRIMARY KEY,                 -- "<player>:letter:<day>", "<player>:chat:<day>" or "ip:<hash of the address>:<day>"
	n      INTEGER NOT NULL,
	day    INTEGER NOT NULL DEFAULT 0        -- rows older than yesterday are deleted
);
