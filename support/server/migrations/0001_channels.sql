-- 0001_channels: letters and the Supporter chat become two separate threads per player.
--
-- Upgrades a database made from the old schema.sql (one thread per player, keyed by player_id)
-- without losing rows:
--   * every message gets a channel: chat lines go to 'chat', letters to 'letter', and each developer
--     reply goes to the channel of the player message right before it;
--   * every old thread becomes a 'letter' thread, and a player who already had chat lines also gets
--     a 'chat' thread (a player who only chatted gets just the chat thread);
--   * unread counters are split by where the unread messages actually are.
--
-- Run it ONCE on a database that still has the old layout (README.md, "Обновление: письма и чат
-- раздельно"). A fresh database needs only schema.sql. No BEGIN/COMMIT here: D1 does not accept them.

ALTER TABLE messages ADD COLUMN channel TEXT NOT NULL DEFAULT 'letter';

UPDATE messages SET channel = 'chat' WHERE kind = 'chat';

UPDATE messages SET channel = COALESCE((
	SELECT p.channel FROM messages p
	WHERE p.player_id = messages.player_id AND p.sender = 'player' AND p.id < messages.id
	ORDER BY p.id DESC LIMIT 1), 'letter')
WHERE sender = 'dev';

CREATE TABLE threads_v2 (
	player_id     TEXT NOT NULL,
	channel       TEXT NOT NULL DEFAULT 'letter',
	key_hash      TEXT NOT NULL,
	name          TEXT NOT NULL DEFAULT '',
	supporter     INTEGER NOT NULL DEFAULT 0,
	steam_id      TEXT NOT NULL DEFAULT '',
	status        TEXT NOT NULL DEFAULT 'open',
	meta          TEXT NOT NULL DEFAULT '',
	created       INTEGER NOT NULL,
	updated       INTEGER NOT NULL,
	unread_dev    INTEGER NOT NULL DEFAULT 0,
	unread_player INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (player_id, channel)
);

-- the old counters counted the last N player messages (unread_dev) and the last N developer replies
-- (unread_player) of the whole thread: each new thread gets the ones that are in its channel
INSERT INTO threads_v2 (player_id, channel, key_hash, name, supporter, steam_id, status, meta, created, updated, unread_dev, unread_player)
SELECT t.player_id, 'letter', t.key_hash, t.name, t.supporter, t.steam_id, t.status, t.meta,
	COALESCE((SELECT MIN(m.ts) FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'letter'), t.created),
	COALESCE((SELECT MAX(m.ts) FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'letter'), t.updated),
	(SELECT COUNT(*) FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'letter' AND m.sender = 'player'
		AND (SELECT COUNT(*) FROM messages m2 WHERE m2.player_id = m.player_id AND m2.sender = 'player' AND m2.id >= m.id) <= t.unread_dev),
	(SELECT COUNT(*) FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'letter' AND m.sender = 'dev'
		AND (SELECT COUNT(*) FROM messages m2 WHERE m2.player_id = m.player_id AND m2.sender = 'dev' AND m2.id >= m.id) <= t.unread_player)
FROM threads t
WHERE EXISTS (SELECT 1 FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'letter')
	OR NOT EXISTS (SELECT 1 FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'chat');

INSERT INTO threads_v2 (player_id, channel, key_hash, name, supporter, steam_id, status, meta, created, updated, unread_dev, unread_player)
SELECT t.player_id, 'chat', t.key_hash, t.name, t.supporter, t.steam_id, t.status, t.meta,
	COALESCE((SELECT MIN(m.ts) FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'chat'), t.created),
	COALESCE((SELECT MAX(m.ts) FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'chat'), t.updated),
	(SELECT COUNT(*) FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'chat' AND m.sender = 'player'
		AND (SELECT COUNT(*) FROM messages m2 WHERE m2.player_id = m.player_id AND m2.sender = 'player' AND m2.id >= m.id) <= t.unread_dev),
	(SELECT COUNT(*) FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'chat' AND m.sender = 'dev'
		AND (SELECT COUNT(*) FROM messages m2 WHERE m2.player_id = m.player_id AND m2.sender = 'dev' AND m2.id >= m.id) <= t.unread_player)
FROM threads t
WHERE EXISTS (SELECT 1 FROM messages m WHERE m.player_id = t.player_id AND m.channel = 'chat');

DROP TABLE threads;
ALTER TABLE threads_v2 RENAME TO threads;

DROP INDEX IF EXISTS messages_by_player;
CREATE INDEX IF NOT EXISTS messages_by_thread ON messages(player_id, channel, id);
CREATE INDEX IF NOT EXISTS threads_by_update ON threads(updated);
