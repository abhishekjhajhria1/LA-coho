//! SQLite schema and connection setup.

use std::str::FromStr;

use sqlx::sqlite::{SqliteConnectOptions, SqliteJournalMode, SqlitePoolOptions};
use sqlx::SqlitePool;

use crate::now_ms;

const SCHEMA: &str = r#"
CREATE TABLE IF NOT EXISTS users (
    id            INTEGER PRIMARY KEY,
    username      TEXT NOT NULL UNIQUE COLLATE NOCASE,
    display_name  TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    bio           TEXT NOT NULL DEFAULT '',
    avatar_color  INTEGER NOT NULL DEFAULT 0,
    created_at    INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS sessions (
    token_hash TEXT PRIMARY KEY,
    user_id    INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS follows (
    follower_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    followee_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at  INTEGER NOT NULL,
    PRIMARY KEY (follower_id, followee_id)
);

CREATE TABLE IF NOT EXISTS activities (
    id              INTEGER PRIMARY KEY,
    user_id         INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    exercise        TEXT NOT NULL,
    title           TEXT NOT NULL,
    caption         TEXT NOT NULL DEFAULT '',
    reps            INTEGER NOT NULL DEFAULT 0,
    hold_ms         INTEGER NOT NULL DEFAULT 0,
    duration_ms     INTEGER NOT NULL DEFAULT 0,
    average_quality REAL NOT NULL DEFAULT 0,
    calories        REAL NOT NULL DEFAULT 0,
    average_bpm     REAL,
    max_bpm         INTEGER,
    badges          TEXT NOT NULL DEFAULT '[]',
    records         TEXT NOT NULL DEFAULT '[]',
    rep_qualities   TEXT NOT NULL DEFAULT '[]',
    created_at      INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS activities_user_created ON activities(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS activities_exercise_created ON activities(exercise, created_at DESC);

CREATE TABLE IF NOT EXISTS hypes (
    activity_id INTEGER NOT NULL REFERENCES activities(id) ON DELETE CASCADE,
    user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    emoji       TEXT NOT NULL,
    created_at  INTEGER NOT NULL,
    PRIMARY KEY (activity_id, user_id)
);

CREATE TABLE IF NOT EXISTS comments (
    id          INTEGER PRIMARY KEY,
    activity_id INTEGER NOT NULL REFERENCES activities(id) ON DELETE CASCADE,
    user_id     INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    body        TEXT NOT NULL,
    created_at  INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS comments_activity ON comments(activity_id, created_at);

CREATE TABLE IF NOT EXISTS challenges (
    id          INTEGER PRIMARY KEY,
    title       TEXT NOT NULL,
    description TEXT NOT NULL,
    exercise    TEXT,
    metric      TEXT NOT NULL,
    goal        INTEGER NOT NULL,
    starts_at   INTEGER NOT NULL,
    ends_at     INTEGER NOT NULL,
    created_by  INTEGER REFERENCES users(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS challenge_members (
    challenge_id INTEGER NOT NULL REFERENCES challenges(id) ON DELETE CASCADE,
    user_id      INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    joined_at    INTEGER NOT NULL,
    PRIMARY KEY (challenge_id, user_id)
);

CREATE TABLE IF NOT EXISTS duels (
    id            INTEGER PRIMARY KEY,
    challenger_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    opponent_id   INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    exercise      TEXT NOT NULL,
    status        TEXT NOT NULL,
    created_at    INTEGER NOT NULL,
    ends_at       INTEGER NOT NULL
);
"#;

/// Opens (creating if needed) the database and applies the schema.
pub async fn connect(url: &str) -> Result<SqlitePool, sqlx::Error> {
    let in_memory = url.contains(":memory:");
    let opts = SqliteConnectOptions::from_str(url)?
        .create_if_missing(true)
        .foreign_keys(true)
        .journal_mode(if in_memory {
            SqliteJournalMode::Memory
        } else {
            SqliteJournalMode::Wal
        });
    let pool = SqlitePoolOptions::new()
        // An in-memory database only lives as long as its single connection.
        .max_connections(if in_memory { 1 } else { 8 })
        .connect_with(opts)
        .await?;
    sqlx::raw_sql(SCHEMA).execute(&pool).await?;
    seed_weekly_challenges(&pool).await?;
    Ok(pool)
}

const WEEK_MS: i64 = 7 * 24 * 60 * 60 * 1000;

/// Keeps a fresh set of community challenges running every week.
pub async fn seed_weekly_challenges(pool: &SqlitePool) -> Result<(), sqlx::Error> {
    let now = now_ms();
    let active: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM challenges WHERE created_by IS NULL AND ends_at > ?",
    )
    .bind(now)
    .fetch_one(pool)
    .await?;
    if active > 0 {
        return Ok(());
    }
    let start = now - now.rem_euclid(WEEK_MS);
    let end = start + WEEK_MS;
    let seeds: [(&str, &str, Option<&str>, &str, i64); 4] = [
        (
            "500 Squat Week",
            "Squat 500 times before Sunday night.",
            Some("squat"),
            "reps",
            500,
        ),
        (
            "Push-up 300",
            "Bang out 300 push-ups this week.",
            Some("pushUp"),
            "reps",
            300,
        ),
        (
            "Plank Marathon",
            "Hold plank for 10 minutes in total this week.",
            Some("plank"),
            "hold_ms",
            600_000,
        ),
        (
            "Daily Grind",
            "Finish 5 workouts of anything this week.",
            None,
            "workouts",
            5,
        ),
    ];
    for (title, description, exercise, metric, goal) in seeds {
        sqlx::query(
            "INSERT INTO challenges (title, description, exercise, metric, goal, starts_at, ends_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
        )
        .bind(title)
        .bind(description)
        .bind(exercise)
        .bind(metric)
        .bind(goal)
        .bind(start)
        .bind(end)
        .execute(pool)
        .await?;
    }
    Ok(())
}
