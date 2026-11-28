//! Activities, the feed, hype reactions and comments.

use axum::extract::{Path, Query, State};
use axum::Json;
use serde::{Deserialize, Serialize};

use crate::auth::{AuthUser, MaybeUser};
use crate::users::{user_id, UserSummary};
use crate::{check_exercise, now_ms, ApiError, ApiResult, AppState};

/// Reactions people can leave on a workout.
pub const HYPE_EMOJIS: &[&str] = &["🔥", "💪", "👏", "🚀", "🏆", "😤"];

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Activity {
    pub id: i64,
    pub user: UserSummary,
    pub exercise: String,
    pub title: String,
    pub caption: String,
    pub reps: i64,
    pub hold_ms: i64,
    pub duration_ms: i64,
    pub average_quality: f64,
    pub calories: f64,
    pub average_bpm: Option<f64>,
    pub max_bpm: Option<i64>,
    pub badges: Vec<String>,
    pub records: Vec<String>,
    pub rep_qualities: Vec<u8>,
    pub hype_count: i64,
    pub comment_count: i64,
    pub hyped_by_me: bool,
    /// Up to three distinct reactions, most recent first.
    pub reactions: Vec<String>,
    pub created_at: i64,
}

#[derive(sqlx::FromRow)]
struct ActivityRow {
    id: i64,
    username: String,
    display_name: String,
    avatar_color: i64,
    exercise: String,
    title: String,
    caption: String,
    reps: i64,
    hold_ms: i64,
    duration_ms: i64,
    average_quality: f64,
    calories: f64,
    average_bpm: Option<f64>,
    max_bpm: Option<i64>,
    badges: String,
    records: String,
    rep_qualities: String,
    hype_count: i64,
    comment_count: i64,
    hyped_by_me: bool,
    reactions: Option<String>,
    created_at: i64,
}

impl From<ActivityRow> for Activity {
    fn from(r: ActivityRow) -> Self {
        Activity {
            id: r.id,
            user: UserSummary {
                username: r.username,
                display_name: r.display_name,
                avatar_color: r.avatar_color,
            },
            exercise: r.exercise,
            title: r.title,
            caption: r.caption,
            reps: r.reps,
            hold_ms: r.hold_ms,
            duration_ms: r.duration_ms,
            average_quality: r.average_quality,
            calories: r.calories,
            average_bpm: r.average_bpm,
            max_bpm: r.max_bpm,
            badges: serde_json::from_str(&r.badges).unwrap_or_default(),
            records: serde_json::from_str(&r.records).unwrap_or_default(),
            rep_qualities: serde_json::from_str(&r.rep_qualities).unwrap_or_default(),
            hype_count: r.hype_count,
            comment_count: r.comment_count,
            hyped_by_me: r.hyped_by_me,
            reactions: r
                .reactions
                .unwrap_or_default()
                .split('\u{1F}')
                .filter(|s| !s.is_empty())
                .map(String::from)
                .collect(),
            created_at: r.created_at,
        }
    }
}

/// Shared SELECT for activities. The first bind is the viewer id (or -1).
const ACTIVITY_SELECT: &str = "
SELECT a.id, u.username, u.display_name, u.avatar_color, a.exercise, a.title, a.caption,
       a.reps, a.hold_ms, a.duration_ms, a.average_quality, a.calories, a.average_bpm, a.max_bpm,
       a.badges, a.records, a.rep_qualities,
       (SELECT COUNT(*) FROM hypes h WHERE h.activity_id = a.id) AS hype_count,
       (SELECT COUNT(*) FROM comments c WHERE c.activity_id = a.id) AS comment_count,
       EXISTS(SELECT 1 FROM hypes h WHERE h.activity_id = a.id AND h.user_id = ?1) AS hyped_by_me,
       (SELECT group_concat(emoji, char(31)) FROM (
            SELECT emoji, MAX(created_at) AS last FROM hypes h
            WHERE h.activity_id = a.id GROUP BY emoji ORDER BY last DESC LIMIT 3)) AS reactions,
       a.created_at
FROM activities a JOIN users u ON u.id = a.user_id";

#[derive(Deserialize)]
pub struct Page {
    pub before: Option<i64>,
    pub limit: Option<i64>,
}

impl Page {
    fn before(&self) -> i64 {
        self.before.unwrap_or(i64::MAX)
    }
    fn limit(&self) -> i64 {
        self.limit.unwrap_or(20).clamp(1, 50)
    }
}

pub async fn load_activity(state: &AppState, id: i64, viewer: Option<i64>) -> ApiResult<Activity> {
    let sql = format!("{ACTIVITY_SELECT} WHERE a.id = ?2");
    let row = sqlx::query_as::<_, ActivityRow>(&sql)
        .bind(viewer.unwrap_or(-1))
        .bind(id)
        .fetch_optional(&state.db)
        .await?
        .ok_or(ApiError::NotFound("activity"))?;
    Ok(row.into())
}

#[derive(Deserialize)]
pub struct NewActivity {
    pub exercise: String,
    pub title: Option<String>,
    #[serde(default)]
    pub caption: String,
    #[serde(default)]
    pub reps: i64,
    #[serde(default)]
    pub hold_ms: i64,
    #[serde(default)]
    pub duration_ms: i64,
    #[serde(default)]
    pub average_quality: f64,
    #[serde(default)]
    pub calories: f64,
    pub average_bpm: Option<f64>,
    pub max_bpm: Option<i64>,
    #[serde(default)]
    pub badges: Vec<String>,
    #[serde(default)]
    pub records: Vec<String>,
    #[serde(default)]
    pub rep_qualities: Vec<u8>,
}

fn short_list(items: Vec<String>, max_items: usize, max_len: usize) -> Vec<String> {
    items
        .into_iter()
        .map(|s| s.trim().chars().take(max_len).collect::<String>())
        .filter(|s| !s.is_empty())
        .take(max_items)
        .collect()
}

pub async fn create_activity(
    State(state): State<AppState>,
    user: AuthUser,
    Json(b): Json<NewActivity>,
) -> ApiResult<Json<Activity>> {
    check_exercise(&b.exercise)?;
    if b.reps < 0 || b.reps > 10_000 || b.hold_ms < 0 || b.hold_ms > 24 * 3_600_000 {
        return Err(ApiError::BadRequest(
            "reps or hold time out of range".into(),
        ));
    }
    if b.reps == 0 && b.hold_ms == 0 {
        return Err(ApiError::BadRequest(
            "nothing to share: no reps or hold time".into(),
        ));
    }
    let caption = b.caption.trim();
    if caption.chars().count() > 280 {
        return Err(ApiError::BadRequest(
            "caption must be at most 280 characters".into(),
        ));
    }
    let title = b
        .title
        .as_deref()
        .map(str::trim)
        .filter(|t| !t.is_empty())
        .unwrap_or("Workout")
        .chars()
        .take(80)
        .collect::<String>();
    let quality = b.average_quality.clamp(0.0, 100.0);
    let badges =
        serde_json::to_string(&short_list(b.badges, 10, 40)).unwrap_or_else(|_| "[]".into());
    let records =
        serde_json::to_string(&short_list(b.records, 10, 60)).unwrap_or_else(|_| "[]".into());
    let qualities: Vec<u8> = b
        .rep_qualities
        .into_iter()
        .take(500)
        .map(|q| q.min(100))
        .collect();
    let qualities = serde_json::to_string(&qualities).unwrap_or_else(|_| "[]".into());
    let id = sqlx::query(
        "INSERT INTO activities (user_id, exercise, title, caption, reps, hold_ms, duration_ms,
            average_quality, calories, average_bpm, max_bpm, badges, records, rep_qualities, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
    )
    .bind(user.id)
    .bind(&b.exercise)
    .bind(&title)
    .bind(caption)
    .bind(b.reps)
    .bind(b.hold_ms)
    .bind(b.duration_ms.max(0))
    .bind(quality)
    .bind(b.calories.max(0.0))
    .bind(b.average_bpm.filter(|v| *v > 0.0 && *v < 260.0))
    .bind(b.max_bpm.filter(|v| *v > 0 && *v < 260))
    .bind(badges)
    .bind(records)
    .bind(qualities)
    .bind(now_ms())
    .execute(&state.db)
    .await?
    .last_insert_rowid();
    Ok(Json(load_activity(&state, id, Some(user.id)).await?))
}

pub async fn get_activity(
    State(state): State<AppState>,
    MaybeUser(viewer): MaybeUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Activity>> {
    Ok(Json(load_activity(&state, id, viewer).await?))
}

pub async fn delete_activity(
    State(state): State<AppState>,
    user: AuthUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<serde_json::Value>> {
    let res = sqlx::query("DELETE FROM activities WHERE id = ? AND user_id = ?")
        .bind(id)
        .bind(user.id)
        .execute(&state.db)
        .await?;
    if res.rows_affected() == 0 {
        return Err(ApiError::NotFound("activity"));
    }
    Ok(Json(serde_json::json!({ "ok": true })))
}

/// Your own workouts plus everyone you follow, newest first.
pub async fn feed(
    State(state): State<AppState>,
    user: AuthUser,
    Query(page): Query<Page>,
) -> ApiResult<Json<Vec<Activity>>> {
    let sql = format!(
        "{ACTIVITY_SELECT}
         WHERE (a.user_id = ?1 OR a.user_id IN (SELECT followee_id FROM follows WHERE follower_id = ?1))
           AND a.id < ?2
         ORDER BY a.id DESC LIMIT ?3"
    );
    let rows = sqlx::query_as::<_, ActivityRow>(&sql)
        .bind(user.id)
        .bind(page.before())
        .bind(page.limit())
        .fetch_all(&state.db)
        .await?;
    Ok(Json(rows.into_iter().map(Activity::from).collect()))
}

pub async fn user_activities(
    State(state): State<AppState>,
    MaybeUser(viewer): MaybeUser,
    Path(username): Path<String>,
    Query(page): Query<Page>,
) -> ApiResult<Json<Vec<Activity>>> {
    let owner = user_id(&state, &username).await?;
    let sql =
        format!("{ACTIVITY_SELECT} WHERE a.user_id = ?2 AND a.id < ?3 ORDER BY a.id DESC LIMIT ?4");
    let rows = sqlx::query_as::<_, ActivityRow>(&sql)
        .bind(viewer.unwrap_or(-1))
        .bind(owner)
        .bind(page.before())
        .bind(page.limit())
        .fetch_all(&state.db)
        .await?;
    Ok(Json(rows.into_iter().map(Activity::from).collect()))
}

#[derive(Deserialize, Default)]
pub struct HypeBody {
    pub emoji: Option<String>,
}

pub async fn hype(
    State(state): State<AppState>,
    user: AuthUser,
    Path(id): Path<i64>,
    body: Option<Json<HypeBody>>,
) -> ApiResult<Json<Activity>> {
    let emoji = body
        .and_then(|Json(b)| b.emoji)
        .unwrap_or_else(|| HYPE_EMOJIS[0].to_string());
    if !HYPE_EMOJIS.contains(&emoji.as_str()) {
        return Err(ApiError::BadRequest(format!(
            "reaction must be one of {}",
            HYPE_EMOJIS.join(" ")
        )));
    }
    load_activity(&state, id, Some(user.id)).await?;
    sqlx::query(
        "INSERT INTO hypes (activity_id, user_id, emoji, created_at) VALUES (?, ?, ?, ?)
         ON CONFLICT(activity_id, user_id) DO UPDATE SET emoji = excluded.emoji, created_at = excluded.created_at",
    )
    .bind(id)
    .bind(user.id)
    .bind(&emoji)
    .bind(now_ms())
    .execute(&state.db)
    .await?;
    Ok(Json(load_activity(&state, id, Some(user.id)).await?))
}

pub async fn unhype(
    State(state): State<AppState>,
    user: AuthUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Activity>> {
    sqlx::query("DELETE FROM hypes WHERE activity_id = ? AND user_id = ?")
        .bind(id)
        .bind(user.id)
        .execute(&state.db)
        .await?;
    Ok(Json(load_activity(&state, id, Some(user.id)).await?))
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Comment {
    pub id: i64,
    pub user: UserSummary,
    pub body: String,
    pub created_at: i64,
    pub mine: bool,
}

pub async fn comments(
    State(state): State<AppState>,
    MaybeUser(viewer): MaybeUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<Vec<Comment>>> {
    load_activity(&state, id, viewer).await?;
    let rows: Vec<(i64, String, String, i64, String, i64, i64)> = sqlx::query_as(
        "SELECT c.id, u.username, u.display_name, u.avatar_color, c.body, c.created_at, c.user_id
         FROM comments c JOIN users u ON u.id = c.user_id
         WHERE c.activity_id = ? ORDER BY c.created_at, c.id LIMIT 200",
    )
    .bind(id)
    .fetch_all(&state.db)
    .await?;
    Ok(Json(
        rows.into_iter()
            .map(
                |(id, username, display_name, avatar_color, body, created_at, uid)| Comment {
                    id,
                    user: UserSummary {
                        username,
                        display_name,
                        avatar_color,
                    },
                    body,
                    created_at,
                    mine: viewer == Some(uid),
                },
            )
            .collect(),
    ))
}

#[derive(Deserialize)]
pub struct NewComment {
    pub body: String,
}

pub async fn add_comment(
    State(state): State<AppState>,
    user: AuthUser,
    Path(id): Path<i64>,
    Json(b): Json<NewComment>,
) -> ApiResult<Json<Vec<Comment>>> {
    let body = b.body.trim();
    if body.is_empty() || body.chars().count() > 500 {
        return Err(ApiError::BadRequest(
            "comment must be 1-500 characters".into(),
        ));
    }
    load_activity(&state, id, Some(user.id)).await?;
    sqlx::query(
        "INSERT INTO comments (activity_id, user_id, body, created_at) VALUES (?, ?, ?, ?)",
    )
    .bind(id)
    .bind(user.id)
    .bind(body)
    .bind(now_ms())
    .execute(&state.db)
    .await?;
    comments(State(state), MaybeUser(Some(user.id)), Path(id)).await
}

/// Comment authors can delete their comments; activity owners can moderate
/// comments on their own workouts.
pub async fn delete_comment(
    State(state): State<AppState>,
    user: AuthUser,
    Path(id): Path<i64>,
) -> ApiResult<Json<serde_json::Value>> {
    let res = sqlx::query(
        "DELETE FROM comments WHERE id = ?1 AND (user_id = ?2 OR activity_id IN
            (SELECT id FROM activities WHERE user_id = ?2))",
    )
    .bind(id)
    .bind(user.id)
    .execute(&state.db)
    .await?;
    if res.rows_affected() == 0 {
        return Err(ApiError::NotFound("comment"));
    }
    Ok(Json(serde_json::json!({ "ok": true })))
}
