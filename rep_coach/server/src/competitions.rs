//! Leaderboards, community challenges and head-to-head duels.

use axum::extract::{Path, Query, State};
use axum::Json;
use serde::{Deserialize, Serialize};

use crate::auth::{AuthUser, MaybeUser};
use crate::users::{user_id, UserSummary};
use crate::{check_exercise, now_ms, ApiError, ApiResult, AppState};

const DAY_MS: i64 = 24 * 60 * 60 * 1000;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct LeaderboardEntry {
    pub rank: i64,
    pub user: UserSummary,
    pub value: f64,
    pub is_me: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Leaderboard {
    pub exercise: Option<String>,
    pub period: String,
    pub metric: String,
    pub entries: Vec<LeaderboardEntry>,
    /// Your position when you're outside the top entries.
    pub me: Option<LeaderboardEntry>,
}

#[derive(Deserialize)]
pub struct LeaderboardQuery {
    pub exercise: Option<String>,
    /// `week` (default), `month` or `all`.
    pub period: Option<String>,
    /// `total` (default: sum of reps or hold time), `best` (single workout)
    /// or `form` (average form score, workouts with 5+ reps).
    pub metric: Option<String>,
    /// `global` (default) or `following`.
    pub scope: Option<String>,
}

fn rank_rows(
    rows: Vec<(String, String, i64, i64, f64)>,
    me: Option<i64>,
    top: usize,
) -> (Vec<LeaderboardEntry>, Option<LeaderboardEntry>) {
    let mut entries = Vec::new();
    let mut mine = None;
    let mut rank = 0;
    let mut prev: Option<f64> = None;
    for (i, (username, display_name, avatar_color, uid, value)) in rows.into_iter().enumerate() {
        // Ties share a rank.
        if prev != Some(value) {
            rank = i as i64 + 1;
            prev = Some(value);
        }
        let entry = LeaderboardEntry {
            rank,
            user: UserSummary {
                username,
                display_name,
                avatar_color,
            },
            value,
            is_me: me == Some(uid),
        };
        if entry.is_me {
            mine = Some(entry.clone());
        }
        if i < top {
            entries.push(entry);
        }
    }
    let me_outside = mine.filter(|m| m.rank as usize > top || !entries.iter().any(|e| e.is_me));
    (entries, me_outside)
}

pub async fn leaderboard(
    State(state): State<AppState>,
    MaybeUser(viewer): MaybeUser,
    Query(q): Query<LeaderboardQuery>,
) -> ApiResult<Json<Leaderboard>> {
    if let Some(e) = &q.exercise {
        check_exercise(e)?;
    }
    let period = q.period.unwrap_or_else(|| "week".into());
    let since = match period.as_str() {
        "week" => now_ms() - 7 * DAY_MS,
        "month" => now_ms() - 30 * DAY_MS,
        "all" => 0,
        _ => {
            return Err(ApiError::BadRequest(
                "period must be week, month or all".into(),
            ))
        }
    };
    let metric = q.metric.unwrap_or_else(|| "total".into());
    let value = match metric.as_str() {
        "total" => "SUM(a.reps + a.hold_ms / 1000.0)",
        "best" => "MAX(a.reps + a.hold_ms / 1000.0)",
        "form" => "AVG(a.average_quality)",
        _ => {
            return Err(ApiError::BadRequest(
                "metric must be total, best or form".into(),
            ))
        }
    };
    let form_filter = if metric == "form" {
        "AND a.reps >= 5"
    } else {
        ""
    };
    let scope_filter = match q.scope.as_deref().unwrap_or("global") {
        "global" => "",
        "following" => {
            if viewer.is_none() {
                return Err(ApiError::Unauthorized);
            }
            "AND (a.user_id = ?3 OR a.user_id IN (SELECT followee_id FROM follows WHERE follower_id = ?3))"
        }
        _ => {
            return Err(ApiError::BadRequest(
                "scope must be global or following".into(),
            ))
        }
    };
    let sql = format!(
        "SELECT u.username, u.display_name, u.avatar_color, u.id, CAST({value} AS REAL) AS v
         FROM activities a JOIN users u ON u.id = a.user_id
         WHERE a.created_at >= ?1 AND (?2 IS NULL OR a.exercise = ?2) {form_filter} {scope_filter}
         GROUP BY u.id ORDER BY v DESC, MIN(a.created_at) ASC LIMIT 500"
    );
    let rows: Vec<(String, String, i64, i64, f64)> = sqlx::query_as(&sql)
        .bind(since)
        .bind(q.exercise.as_deref())
        .bind(viewer.unwrap_or(-1))
        .fetch_all(&state.db)
        .await?;
    let (entries, me) = rank_rows(rows, viewer, 50);
    Ok(Json(Leaderboard {
        exercise: q.exercise,
        period,
        metric,
        entries,
        me,
    }))
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Challenge {
    pub id: i64,
    pub title: String,
    pub description: String,
    pub exercise: Option<String>,
    /// `reps`, `hold_ms` or `workouts`.
    pub metric: String,
    pub goal: i64,
    pub starts_at: i64,
    pub ends_at: i64,
    pub members: i64,
    pub joined: bool,
    pub my_progress: i64,
    /// Created by Rep Coach rather than a user.
    pub official: bool,
    pub creator: Option<String>,
}

fn metric_sql(metric: &str) -> ApiResult<&'static str> {
    match metric {
        "reps" => Ok("COALESCE(SUM(a.reps), 0)"),
        "hold_ms" => Ok("COALESCE(SUM(a.hold_ms), 0)"),
        "workouts" => Ok("COUNT(a.id)"),
        _ => Err(ApiError::BadRequest(
            "metric must be reps, hold_ms or workouts".into(),
        )),
    }
}

async fn challenge_progress(
    state: &AppState,
    user: i64,
    exercise: Option<&str>,
    metric: &str,
    start: i64,
    end: i64,
) -> ApiResult<i64> {
    let sql = format!(
        "SELECT {} FROM activities a WHERE a.user_id = ? AND a.created_at >= ? AND a.created_at < ?
           AND (? IS NULL OR a.exercise = ?)",
        metric_sql(metric)?
    );
    Ok(sqlx::query_scalar::<_, i64>(&sql)
        .bind(user)
        .bind(start)
        .bind(end)
        .bind(exercise)
        .bind(exercise)
        .fetch_one(&state.db)
        .await?)
}

type ChallengeRow = (
    i64,
    String,
    String,
    Option<String>,
    String,
    i64,
    i64,
    i64,
    Option<String>,
);

async fn load_challenge(
    state: &AppState,
    row: ChallengeRow,
    viewer: Option<i64>,
) -> ApiResult<Challenge> {
    let (id, title, description, exercise, metric, goal, starts_at, ends_at, creator) = row;
    let members: i64 =
        sqlx::query_scalar("SELECT COUNT(*) FROM challenge_members WHERE challenge_id = ?")
            .bind(id)
            .fetch_one(&state.db)
            .await?;
    let joined = match viewer {
        Some(v) => {
            sqlx::query_scalar::<_, i64>(
                "SELECT COUNT(*) FROM challenge_members WHERE challenge_id = ? AND user_id = ?",
            )
            .bind(id)
            .bind(v)
            .fetch_one(&state.db)
            .await?
                > 0
        }
        None => false,
    };
    let my_progress = match viewer {
        Some(v) => {
            challenge_progress(state, v, exercise.as_deref(), &metric, starts_at, ends_at).await?
        }
        None => 0,
    };
    Ok(Challenge {
        id,
        title,
        description,
        exercise,
        metric,
        goal,
        starts_at,
        ends_at,
        members,
        joined,
        my_progress,
        official: creator.is_none(),
        creator,
    })
}

const CHALLENGE_SELECT: &str = "SELECT c.id, c.title, c.description, c.exercise, c.metric, c.goal, c.starts_at, c.ends_at, u.username
     FROM challenges c LEFT JOIN users u ON u.id = c.created_by";

pub async fn list_challenges(
    State(state): State<AppState>,
    MaybeUser(viewer): MaybeUser,
) -> ApiResult<Json<Vec<Challenge>>> {
    crate::db::seed_weekly_challenges(&state.db).await?;
    let sql = format!("{CHALLENGE_SELECT} WHERE c.ends_at > ? ORDER BY c.created_by IS NOT NULL, c.ends_at LIMIT 50");
    let rows: Vec<ChallengeRow> = sqlx::query_as(&sql)
        .bind(now_ms())
        .fetch_all(&state.db)
        .await?;
    let mut out = Vec::with_capacity(rows.len());
    for row in rows {
        out.push(load_challenge(&state, row, viewer).await?);
    }
    Ok(Json(out))
}

#[derive(Deserialize)]
pub struct NewChallenge {
    pub title: String,
    #[serde(default)]
    pub description: String,
    pub exercise: Option<String>,
    pub metric: String,
    pub goal: i64,
    pub days: i64,
}

pub async fn create_challenge(
    State(state): State<AppState>,
    user: AuthUser,
    Json(b): Json<NewChallenge>,
) -> ApiResult<Json<Challenge>> {
    let title = b.title.trim();
    if title.is_empty() || title.chars().count() > 60 {
        return Err(ApiError::BadRequest("title must be 1-60 characters".into()));
    }
    if let Some(e) = &b.exercise {
        check_exercise(e)?;
    }
    metric_sql(&b.metric)?;
    if !(1..=31).contains(&b.days) || b.goal <= 0 || b.goal > 100_000_000 {
        return Err(ApiError::BadRequest(
            "challenges last 1-31 days and need a positive goal".into(),
        ));
    }
    let now = now_ms();
    let id = sqlx::query(
        "INSERT INTO challenges (title, description, exercise, metric, goal, starts_at, ends_at, created_by)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(title)
    .bind(b.description.trim().chars().take(200).collect::<String>())
    .bind(&b.exercise)
    .bind(&b.metric)
    .bind(b.goal)
    .bind(now)
    .bind(now + b.days * DAY_MS)
    .bind(user.id)
    .execute(&state.db)
    .await?
    .last_insert_rowid();
    sqlx::query(
        "INSERT INTO challenge_members (challenge_id, user_id, joined_at) VALUES (?, ?, ?)",
    )
    .bind(id)
    .bind(user.id)
    .bind(now)
    .execute(&state.db)
    .await?;
    let sql = format!("{CHALLENGE_SELECT} WHERE c.id = ?");
    let row: ChallengeRow = sqlx::query_as(&sql).bind(id).fetch_one(&state.db).await?;
    Ok(Json(load_challenge(&state, row, Some(user.id)).await?))
}

pub async fn join_challenge(
    State(state): State<AppState>,
    user: AuthUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Challenge>> {
    let sql = format!("{CHALLENGE_SELECT} WHERE c.id = ?");
    let row: ChallengeRow = sqlx::query_as(&sql)
        .bind(id)
        .fetch_optional(&state.db)
        .await?
        .ok_or(ApiError::NotFound("challenge"))?;
    if row.7 <= now_ms() {
        return Err(ApiError::BadRequest("this challenge has ended".into()));
    }
    sqlx::query("INSERT OR IGNORE INTO challenge_members (challenge_id, user_id, joined_at) VALUES (?, ?, ?)")
        .bind(id)
        .bind(user.id)
        .bind(now_ms())
        .execute(&state.db)
        .await?;
    Ok(Json(load_challenge(&state, row, Some(user.id)).await?))
}

pub async fn challenge_leaderboard(
    State(state): State<AppState>,
    MaybeUser(viewer): MaybeUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Vec<LeaderboardEntry>>> {
    let (exercise, metric, start, end): (Option<String>, String, i64, i64) =
        sqlx::query_as("SELECT exercise, metric, starts_at, ends_at FROM challenges WHERE id = ?")
            .bind(id)
            .fetch_optional(&state.db)
            .await?
            .ok_or(ApiError::NotFound("challenge"))?;
    let sql = format!(
        "SELECT u.username, u.display_name, u.avatar_color, u.id,
                CAST((SELECT {} FROM activities a WHERE a.user_id = u.id AND a.created_at >= ?2
                       AND a.created_at < ?3 AND (?4 IS NULL OR a.exercise = ?4)) AS REAL) AS v
         FROM challenge_members m JOIN users u ON u.id = m.user_id
         WHERE m.challenge_id = ?1 ORDER BY v DESC, m.joined_at ASC LIMIT 200",
        metric_sql(&metric)?
    );
    let rows: Vec<(String, String, i64, i64, f64)> = sqlx::query_as(&sql)
        .bind(id)
        .bind(start)
        .bind(end)
        .bind(exercise.as_deref())
        .fetch_all(&state.db)
        .await?;
    Ok(Json(rank_rows(rows, viewer, 200).0))
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Duel {
    pub id: i64,
    pub exercise: String,
    /// `pending`, `active`, `declined` or `finished`.
    pub status: String,
    pub challenger: UserSummary,
    pub opponent: UserSummary,
    /// Best single workout (reps, or seconds for holds) during the duel.
    pub challenger_score: i64,
    pub opponent_score: i64,
    pub ends_at: i64,
    pub winner: Option<String>,
    pub you_are_challenger: bool,
}

#[derive(Deserialize)]
pub struct NewDuel {
    pub opponent: String,
    pub exercise: String,
    /// How long the duel lasts once accepted (1-168 hours).
    pub hours: i64,
}

async fn best_effort(
    state: &AppState,
    user: i64,
    exercise: &str,
    start: i64,
    end: i64,
) -> ApiResult<i64> {
    Ok(sqlx::query_scalar::<_, i64>(
        "SELECT COALESCE(MAX(reps + hold_ms / 1000), 0) FROM activities
         WHERE user_id = ? AND exercise = ? AND created_at >= ? AND created_at < ?",
    )
    .bind(user)
    .bind(exercise)
    .bind(start)
    .bind(end)
    .fetch_one(&state.db)
    .await?)
}

type DuelRow = (
    i64,
    String,
    String,
    i64,
    i64,
    i64,
    i64,
    String,
    String,
    i64,
    String,
    String,
    i64,
);

async fn load_duel(state: &AppState, id: i64, viewer: i64) -> ApiResult<Duel> {
    let row: DuelRow = sqlx::query_as(
        "SELECT d.id, d.exercise, d.status, d.created_at, d.ends_at, d.challenger_id, d.opponent_id,
                c.username, c.display_name, c.avatar_color, o.username, o.display_name, o.avatar_color
         FROM duels d JOIN users c ON c.id = d.challenger_id JOIN users o ON o.id = d.opponent_id
         WHERE d.id = ?",
    )
    .bind(id)
    .fetch_optional(&state.db)
    .await?
    .ok_or(ApiError::NotFound("duel"))?;
    let (id, exercise, stored, started, ends_at, cid, oid, cu, cd, cc, ou, od, oc) = row;
    if viewer != cid && viewer != oid {
        return Err(ApiError::NotFound("duel"));
    }
    let now = now_ms();
    let (cs, os) = if stored == "accepted" {
        let end = ends_at.min(now + 1);
        (
            best_effort(state, cid, &exercise, started, end).await?,
            best_effort(state, oid, &exercise, started, end).await?,
        )
    } else {
        (0, 0)
    };
    let status = match stored.as_str() {
        "accepted" if now >= ends_at => "finished",
        "accepted" => "active",
        other => other,
    };
    let winner =
        (status == "finished" && cs != os).then(|| if cs > os { cu.clone() } else { ou.clone() });
    Ok(Duel {
        id,
        exercise,
        status: status.to_string(),
        challenger: UserSummary {
            username: cu,
            display_name: cd,
            avatar_color: cc,
        },
        opponent: UserSummary {
            username: ou,
            display_name: od,
            avatar_color: oc,
        },
        challenger_score: cs,
        opponent_score: os,
        ends_at,
        winner,
        you_are_challenger: viewer == cid,
    })
}

pub async fn create_duel(
    State(state): State<AppState>,
    user: AuthUser,
    Json(b): Json<NewDuel>,
) -> ApiResult<Json<Duel>> {
    check_exercise(&b.exercise)?;
    if !(1..=168).contains(&b.hours) {
        return Err(ApiError::BadRequest(
            "duels last between 1 and 168 hours".into(),
        ));
    }
    let opponent = user_id(&state, b.opponent.trim()).await?;
    if opponent == user.id {
        return Err(ApiError::BadRequest("you can't duel yourself".into()));
    }
    let now = now_ms();
    let id = sqlx::query(
        "INSERT INTO duels (challenger_id, opponent_id, exercise, status, created_at, ends_at)
         VALUES (?, ?, ?, 'pending', ?, ?)",
    )
    .bind(user.id)
    .bind(opponent)
    .bind(&b.exercise)
    .bind(now)
    .bind(now + b.hours * 3_600_000)
    .execute(&state.db)
    .await?
    .last_insert_rowid();
    Ok(Json(load_duel(&state, id, user.id).await?))
}

pub async fn list_duels(
    State(state): State<AppState>,
    user: AuthUser,
) -> ApiResult<Json<Vec<Duel>>> {
    let ids: Vec<i64> = sqlx::query_scalar(
        "SELECT id FROM duels WHERE challenger_id = ?1 OR opponent_id = ?1 ORDER BY id DESC LIMIT 50",
    )
    .bind(user.id)
    .fetch_all(&state.db)
    .await?;
    let mut out = Vec::with_capacity(ids.len());
    for id in ids {
        out.push(load_duel(&state, id, user.id).await?);
    }
    Ok(Json(out))
}

async fn respond(state: &AppState, user: i64, id: i64, accept: bool) -> ApiResult<Duel> {
    let (opponent, status, created, ends): (i64, String, i64, i64) =
        sqlx::query_as("SELECT opponent_id, status, created_at, ends_at FROM duels WHERE id = ?")
            .bind(id)
            .fetch_optional(&state.db)
            .await?
            .ok_or(ApiError::NotFound("duel"))?;
    if opponent != user {
        return Err(ApiError::Forbidden(
            "only the challenged person can respond".into(),
        ));
    }
    if status != "pending" {
        return Err(ApiError::Conflict("this duel was already answered".into()));
    }
    if accept {
        // The clock starts when the duel is accepted.
        let now = now_ms();
        sqlx::query(
            "UPDATE duels SET status = 'accepted', created_at = ?, ends_at = ? WHERE id = ?",
        )
        .bind(now)
        .bind(now + (ends - created))
        .bind(id)
        .execute(&state.db)
        .await?;
    } else {
        sqlx::query("UPDATE duels SET status = 'declined' WHERE id = ?")
            .bind(id)
            .execute(&state.db)
            .await?;
    }
    load_duel(state, id, user).await
}

pub async fn accept_duel(
    State(state): State<AppState>,
    user: AuthUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Duel>> {
    Ok(Json(respond(&state, user.id, id, true).await?))
}

pub async fn decline_duel(
    State(state): State<AppState>,
    user: AuthUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Duel>> {
    Ok(Json(respond(&state, user.id, id, false).await?))
}
