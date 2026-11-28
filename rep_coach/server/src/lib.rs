//! Rep Coach social server.
//!
//! A small, self-hostable JSON API (axum + SQLite) that powers the social
//! side of the app: profiles, follows, an activity feed with "hype" reactions
//! and comments, leaderboards, community challenges and head-to-head duels.

pub mod auth;
pub mod competitions;
pub mod db;
pub mod social;
pub mod users;

use std::time::{SystemTime, UNIX_EPOCH};

use axum::{
    extract::DefaultBodyLimit,
    http::StatusCode,
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use serde_json::json;
use sqlx::SqlitePool;
use tower_http::{cors::CorsLayer, trace::TraceLayer};

#[derive(Clone)]
pub struct AppState {
    pub db: SqlitePool,
}

/// API error, rendered as `{"error": "..."}`.
#[derive(Debug, thiserror::Error)]
pub enum ApiError {
    #[error("{0}")]
    BadRequest(String),
    #[error("authentication required")]
    Unauthorized,
    #[error("{0}")]
    Forbidden(String),
    #[error("{0} not found")]
    NotFound(&'static str),
    #[error("{0}")]
    Conflict(String),
    #[error("internal error")]
    Internal(String),
}

impl From<sqlx::Error> for ApiError {
    fn from(e: sqlx::Error) -> Self {
        match e {
            sqlx::Error::RowNotFound => ApiError::NotFound("resource"),
            other => ApiError::Internal(other.to_string()),
        }
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let status = match &self {
            ApiError::BadRequest(_) => StatusCode::BAD_REQUEST,
            ApiError::Unauthorized => StatusCode::UNAUTHORIZED,
            ApiError::Forbidden(_) => StatusCode::FORBIDDEN,
            ApiError::NotFound(_) => StatusCode::NOT_FOUND,
            ApiError::Conflict(_) => StatusCode::CONFLICT,
            ApiError::Internal(detail) => {
                tracing::error!("internal error: {detail}");
                StatusCode::INTERNAL_SERVER_ERROR
            }
        };
        (status, Json(json!({ "error": self.to_string() }))).into_response()
    }
}

pub type ApiResult<T> = Result<T, ApiError>;

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

/// Exercise identifiers accepted by the API (the app's `ExerciseKind` names).
pub const EXERCISES: &[&str] = &[
    "squat",
    "pushUp",
    "bicepCurl",
    "shoulderPress",
    "lunge",
    "jumpingJack",
    "sitUp",
    "lateralRaise",
    "plank",
    "pullUp",
    "tricepDip",
    "gluteBridge",
    "highKnees",
    "burpee",
    "mountainClimber",
    "wallSit",
];

pub fn check_exercise(name: &str) -> ApiResult<()> {
    if EXERCISES.contains(&name) {
        Ok(())
    } else {
        Err(ApiError::BadRequest(format!("unknown exercise '{name}'")))
    }
}

pub fn app(state: AppState) -> Router {
    use axum::routing::delete;
    let api = Router::new()
        .route("/auth/register", post(auth::register))
        .route("/auth/login", post(auth::login))
        .route("/auth/logout", post(auth::logout))
        .route("/me", get(users::me).patch(users::update_me))
        .route("/users/search", get(users::search))
        .route("/users/{username}", get(users::profile))
        .route("/users/{username}/activities", get(social::user_activities))
        .route(
            "/users/{username}/follow",
            post(users::follow).delete(users::unfollow),
        )
        .route("/feed", get(social::feed))
        .route("/activities", post(social::create_activity))
        .route(
            "/activities/{id}",
            get(social::get_activity).delete(social::delete_activity),
        )
        .route(
            "/activities/{id}/hype",
            post(social::hype).delete(social::unhype),
        )
        .route(
            "/activities/{id}/comments",
            get(social::comments).post(social::add_comment),
        )
        .route("/comments/{id}", delete(social::delete_comment))
        .route("/leaderboard", get(competitions::leaderboard))
        .route(
            "/challenges",
            get(competitions::list_challenges).post(competitions::create_challenge),
        )
        .route("/challenges/{id}/join", post(competitions::join_challenge))
        .route(
            "/challenges/{id}/leaderboard",
            get(competitions::challenge_leaderboard),
        )
        .route(
            "/duels",
            get(competitions::list_duels).post(competitions::create_duel),
        )
        .route("/duels/{id}/accept", post(competitions::accept_duel))
        .route("/duels/{id}/decline", post(competitions::decline_duel));

    Router::new()
        .route("/health", get(|| async { Json(json!({ "ok": true })) }))
        .nest("/api/v1", api)
        .layer(DefaultBodyLimit::max(256 * 1024))
        .layer(CorsLayer::permissive())
        .layer(TraceLayer::new_for_http())
        .with_state(state)
}
