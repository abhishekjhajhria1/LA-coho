//! Accounts and bearer-token sessions. Passwords are hashed with Argon2id;
//! session tokens are random and stored only as SHA-256 hashes.

use argon2::password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString};
use argon2::Argon2;
use axum::extract::{FromRequestParts, State};
use axum::http::request::Parts;
use axum::Json;
use rand::RngCore;
use serde::Deserialize;
use sha2::{Digest, Sha256};

use crate::users::{load_profile, Profile};
use crate::{now_ms, ApiError, ApiResult, AppState};

/// The authenticated user, extracted from `Authorization: Bearer <token>`.
pub struct AuthUser {
    pub id: i64,
}

/// Like [`AuthUser`] but optional (public endpoints that personalise).
pub struct MaybeUser(pub Option<i64>);

fn token_hash(token: &str) -> String {
    hex::encode(Sha256::digest(token.as_bytes()))
}

fn bearer(parts: &Parts) -> Option<&str> {
    parts
        .headers
        .get(axum::http::header::AUTHORIZATION)?
        .to_str()
        .ok()?
        .strip_prefix("Bearer ")
        .map(str::trim)
        .filter(|t| !t.is_empty())
}

async fn user_for_token(state: &AppState, token: &str) -> ApiResult<Option<i64>> {
    Ok(
        sqlx::query_scalar::<_, i64>("SELECT user_id FROM sessions WHERE token_hash = ?")
            .bind(token_hash(token))
            .fetch_optional(&state.db)
            .await?,
    )
}

impl FromRequestParts<AppState> for AuthUser {
    type Rejection = ApiError;

    async fn from_request_parts(
        parts: &mut Parts,
        state: &AppState,
    ) -> Result<Self, Self::Rejection> {
        let token = bearer(parts).ok_or(ApiError::Unauthorized)?;
        let id = user_for_token(state, token)
            .await?
            .ok_or(ApiError::Unauthorized)?;
        Ok(AuthUser { id })
    }
}

impl FromRequestParts<AppState> for MaybeUser {
    type Rejection = ApiError;

    async fn from_request_parts(
        parts: &mut Parts,
        state: &AppState,
    ) -> Result<Self, Self::Rejection> {
        match bearer(parts) {
            Some(token) => Ok(MaybeUser(user_for_token(state, token).await?)),
            None => Ok(MaybeUser(None)),
        }
    }
}

#[derive(Deserialize)]
pub struct RegisterBody {
    pub username: String,
    pub display_name: String,
    pub password: String,
}

#[derive(Deserialize)]
pub struct LoginBody {
    pub username: String,
    pub password: String,
}

#[derive(serde::Serialize)]
pub struct AuthResponse {
    pub token: String,
    pub user: Profile,
}

pub fn validate_username(name: &str) -> ApiResult<()> {
    let ok = (3..=20).contains(&name.len())
        && name.chars().all(|c| c.is_ascii_alphanumeric() || c == '_');
    if ok {
        Ok(())
    } else {
        Err(ApiError::BadRequest(
            "username must be 3-20 letters, numbers or underscores".into(),
        ))
    }
}

pub fn clean_display_name(name: &str) -> ApiResult<String> {
    let name = name.trim();
    if name.is_empty() || name.chars().count() > 40 {
        return Err(ApiError::BadRequest(
            "display name must be 1-40 characters".into(),
        ));
    }
    Ok(name.to_string())
}

async fn new_session(state: &AppState, user_id: i64) -> ApiResult<String> {
    let mut bytes = [0u8; 32];
    rand::rng().fill_bytes(&mut bytes);
    let token = hex::encode(bytes);
    sqlx::query("INSERT INTO sessions (token_hash, user_id, created_at) VALUES (?, ?, ?)")
        .bind(token_hash(&token))
        .bind(user_id)
        .bind(now_ms())
        .execute(&state.db)
        .await?;
    Ok(token)
}

pub async fn register(
    State(state): State<AppState>,
    Json(body): Json<RegisterBody>,
) -> ApiResult<Json<AuthResponse>> {
    let username = body.username.trim().to_string();
    validate_username(&username)?;
    let display_name = clean_display_name(&body.display_name)?;
    if body.password.chars().count() < 8 {
        return Err(ApiError::BadRequest(
            "password must be at least 8 characters".into(),
        ));
    }
    let mut salt_bytes = [0u8; 16];
    rand::rng().fill_bytes(&mut salt_bytes);
    let salt =
        SaltString::encode_b64(&salt_bytes).map_err(|e| ApiError::Internal(e.to_string()))?;
    let hash = Argon2::default()
        .hash_password(body.password.as_bytes(), &salt)
        .map_err(|e| ApiError::Internal(e.to_string()))?
        .to_string();
    // A stable, pleasant avatar colour derived from the username.
    let color = Sha256::digest(username.to_lowercase().as_bytes())[0] as i64 % 12;
    let res = sqlx::query(
        "INSERT INTO users (username, display_name, password_hash, avatar_color, created_at) VALUES (?, ?, ?, ?, ?)",
    )
    .bind(&username)
    .bind(&display_name)
    .bind(&hash)
    .bind(color)
    .bind(now_ms())
    .execute(&state.db)
    .await;
    let id = match res {
        Ok(r) => r.last_insert_rowid(),
        Err(sqlx::Error::Database(e)) if e.is_unique_violation() => {
            return Err(ApiError::Conflict("that username is taken".into()))
        }
        Err(e) => return Err(e.into()),
    };
    let token = new_session(&state, id).await?;
    let user = load_profile(&state, id, Some(id)).await?;
    Ok(Json(AuthResponse { token, user }))
}

pub async fn login(
    State(state): State<AppState>,
    Json(body): Json<LoginBody>,
) -> ApiResult<Json<AuthResponse>> {
    let row: Option<(i64, String)> =
        sqlx::query_as("SELECT id, password_hash FROM users WHERE username = ?")
            .bind(body.username.trim())
            .fetch_optional(&state.db)
            .await?;
    let bad = || ApiError::Forbidden("wrong username or password".into());
    let (id, stored) = row.ok_or_else(bad)?;
    let parsed = PasswordHash::new(&stored).map_err(|e| ApiError::Internal(e.to_string()))?;
    Argon2::default()
        .verify_password(body.password.as_bytes(), &parsed)
        .map_err(|_| bad())?;
    let token = new_session(&state, id).await?;
    let user = load_profile(&state, id, Some(id)).await?;
    Ok(Json(AuthResponse { token, user }))
}

pub async fn logout(
    State(state): State<AppState>,
    parts: axum::http::HeaderMap,
) -> ApiResult<Json<serde_json::Value>> {
    if let Some(token) = parts
        .get(axum::http::header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
    {
        sqlx::query("DELETE FROM sessions WHERE token_hash = ?")
            .bind(token_hash(token.trim()))
            .execute(&state.db)
            .await?;
    }
    Ok(Json(serde_json::json!({ "ok": true })))
}
