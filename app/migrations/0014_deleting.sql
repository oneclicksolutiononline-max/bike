-- People delete their own records or their whole account. For some days it can be taken back.
ALTER TABLE users ADD COLUMN closed_at TEXT;
CREATE TABLE IF NOT EXISTS deletions (
  user_id TEXT NOT NULL, kind TEXT NOT NULL, asked_by TEXT NOT NULL, asked_at TEXT NOT NULL, erase_at TEXT NOT NULL,
  PRIMARY KEY (user_id, kind)
);
CREATE INDEX IF NOT EXISTS idx_deletions_due ON deletions (erase_at);
-- What stays of a deleted account: that its free trial was used, under a number that says nothing about the person.
CREATE TABLE IF NOT EXISTS trial_marks (mark TEXT PRIMARY KEY, started_at TEXT NOT NULL);
