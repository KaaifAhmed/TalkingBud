CREATE TABLE IF NOT EXISTS daily_usage (
  user_id TEXT NOT NULL,
  usage_date TEXT NOT NULL,
  sessions_minted INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, usage_date)
);
