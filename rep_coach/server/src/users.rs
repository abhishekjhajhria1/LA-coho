//! Profiles, search and follows.

use axum::extract::{Path, Query, State};
use axum::Json;
use serde::{Deserialize, Serialize};

use crate::auth::{clean_display_name, AuthUser, MaybeUser};
use crate::{now_ms, ApiError, ApiResult, AppState};

#[derive(Debug, Clone, Serialize, Deserialize, sqlx::FromRow, PartialEq)]
pub struct UserSummary {
    pub username: String,
    pub display_name: String,
    pub avatar_color: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct ProfileStats {
    pub workouts: i64,
    pub total_reps: i64,
    pub total_hold_ms: i64,
    pub total_calories: f64,
    pub week_reps: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Profile {
    pub username: String,
    pub display_name: String,
    pub bio: String,
    pub avatar_color: i64,
    pub created_at: i64,
    pub followers: i64,
    pub following: i64,
    pub is_following: bool,
    pub is_me: bool,
    pub stats: ProfileStats,
}

pub async fn user_id(state: &AppState, username: &str) -> ApiResult<i64> {
    sqlx::query_scalar::<_, i64>("SELECT id FROM users WHERE username = ?")
        .bind(username)
        .fetch_optional(&state.db)
        .await?
        .ok_or(ApiError::NotFound("user"))
}

pub async fn load_profile(state: &AppState, id: i64, viewer: Option<i64>) -> ApiResult<Profile> {
    let (username, display_name, bio, avatar_color, created_at): (
        String,
        String,
        String,
        i64,
        i64,
    ) = sqlx::query_as(
        "SELECT username, display_name, bio, avatar_color, created_at FROM users WHERE id = ?",
    )
    .bind(id)
    .fetch_optional(&state.db)
    .await?
    .ok_or(ApiError::NotFound("user"))?;
    let followers: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM follows WHERE followee_id = ?")
        .bind(id)
        .fetch_one(&state.db)
        .await?;
    let following: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM follows WHERE follower_id = ?")
        .bind(id)
        .fetch_one(&state.db)
        .await?;
    let is_following = match viewer {
        Some(v) if v != id => {
            sqlx::query_scalar::<_, i64>(
                "SELECT COUNT(*) FROM follows WHERE follower_id = ? AND followee_id = ?",
            )
            .bind(v)
            .bind(id)
            .fetch_one(&state.db)
            .await?
                > 0
        }
        _ => false,
    };
    let week_ago = now_ms() - 7 * 24 * 60 * 60 * 1000;
    let (workouts, total_reps, total_hold_ms, total_calories, week_reps): (i64, i64, i64, f64, i64) =
        sqlx::query_as(
            "SELECT COUNT(*), COALESCE(SUM(reps), 0), COALESCE(SUM(hold_ms), 0), COALESCE(SUM(calories), 0.0),
                    COALESCE(SUM(CASE WHEN created_at >= ? THEN reps ELSE 0 END), 0)
             FROM activities WHERE user_id = ?",
        )
        .bind(week_ago)
        .bind(id)
        .fetch_one(&state.db)
        .await?;
    Ok(Profile {
        username,
        display_name,
        bio,
        avatar_color,
        created_at,
        followers,
        following,
        is_following,
        is_me: viewer == Some(id),
        stats: ProfileStats {
            workouts,
            total_reps,
            total_hold_ms,
            total_calories,
            week_reps,
        },
    })
}

pub async fn me(State(state): State<AppState>, user: AuthUser) -> ApiResult<Json<Profile>> {
    Ok(Json(load_profile(&state, user.id, Some(user.id)).await?))
}

#[derive(Deserialize)]
pub struct UpdateMe {
    pub display_name: Option<String>,
    pub bio: Option<String>,
}

pub async fn update_me(
    State(state): State<AppState>,
    user: AuthUser,
    Json(body): Json<UpdateMe>,
) -> ApiResult<Json<Profile>> {
    if let Some(name) = body.display_name {
        let name = clean_display_name(&name)?;
        sqlx::query("UPDATE users SET display_name = ? WHERE id = ?")
            .bind(name)
            .bind(user.id)
            .execute(&state.db)
            .await?;
    }
    if let Some(bio) = body.bio {
        let bio = bio.trim();
        if bio.chars().count() > 160 {
            return Err(ApiError::BadRequest(
                "bio must be at most 160 characters".into(),
            ));
        }
        sqlx::query("UPDATE users SET bio = ? WHERE id = ?")
            .bind(bio)
            .bind(user.id)
            .execute(&state.db)
            .await?;
    }
    Ok(Json(load_profile(&state, user.id, Some(user.id)).await?))
}

pub async fn profile(
    State(state): State<AppState>,
    MaybeUser(viewer): MaybeUser,
    Path(username): Path<String>,
) -> ApiResult<Json<Profile>> {
    let id = user_id(&state, &username).await?;
    Ok(Json(load_profile(&state, id, viewer).await?))
}

#[derive(Deserialize)]
pub struct SearchQuery {
    pub q: String,
}

pub async fn search(
    State(state): State<AppState>,
    Query(query): Query<SearchQuery>,
) -> ApiResult<Json<Vec<UserSummary>>> {
    let q = query.q.trim();
    if q.is_empty() {
        return Ok(Json(vec![]));
    }
    // Escape LIKE wildcards so searches are literal.
    let escaped: String = q
        .chars()
        .flat_map(|c| match c {
            '%' | '_' | '\\' => vec!['\\', c],
            c => vec![c],
        })
        .collect();
    let pattern = format!("%{escaped}%");
    let users = sqlx::query_as::<_, UserSummary>(
        "SELECT username, display_name, avatar_color FROM users
         WHERE username LIKE ? ESCAPE '\\' OR display_name LIKE ? ESCAPE '\\'
         ORDER BY username LIMIT 20",
    )
    .bind(&pattern)
    .bind(&pattern)
    .fetch_all(&state.db)
    .await?;
    Ok(Json(users))
}

pub async fn follow(
    State(state): State<AppState>,
    user: AuthUser,
    Path(username): Path<String>,
) -> ApiResult<Json<Profile>> {
    let target = user_id(&state, &username).await?;
    if target == user.id {
        return Err(ApiError::BadRequest("you can't follow yourself".into()));
    }
    sqlx::query(
        "INSERT OR IGNORE INTO follows (follower_id, followee_id, created_at) VALUES (?, ?, ?)",
    )
    .bind(user.id)
    .bind(target)
    .bind(now_ms())
    .execute(&state.db)
    .await?;
    Ok(Json(load_profile(&state, target, Some(user.id)).await?))
}

pub async fn unfollow(
    State(state): State<AppState>,
    user: AuthUser,
    Path(username): Path<String>,
) -> ApiResult<Json<Profile>> {
    let target = user_id(&state, &username).await?;
    sqlx::query("DELETE FROM follows WHERE follower_id = ? AND followee_id = ?")
        .bind(user.id)
        .bind(target)
        .execute(&state.db)
        .await?;
    Ok(Json(load_profile(&state, target, Some(user.id)).await?))
}
