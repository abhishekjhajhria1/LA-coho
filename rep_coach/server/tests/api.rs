//! End-to-end API tests against an in-memory database.

use axum::body::Body;
use axum::http::{Method, Request, StatusCode};
use axum::Router;
use http_body_util::BodyExt;
use rep_coach_server::{app, db, AppState};
use serde_json::{json, Value};
use tower::ServiceExt;

struct TestApp {
    router: Router,
}

impl TestApp {
    async fn new() -> Self {
        let pool = db::connect("sqlite::memory:").await.unwrap();
        TestApp {
            router: app(AppState { db: pool }),
        }
    }

    async fn call(
        &self,
        method: Method,
        path: &str,
        token: Option<&str>,
        body: Option<Value>,
    ) -> (StatusCode, Value) {
        let mut req = Request::builder().method(method).uri(path);
        if let Some(t) = token {
            req = req.header("authorization", format!("Bearer {t}"));
        }
        let req = match body {
            Some(b) => req
                .header("content-type", "application/json")
                .body(Body::from(b.to_string()))
                .unwrap(),
            None => req.body(Body::empty()).unwrap(),
        };
        let res = self.router.clone().oneshot(req).await.unwrap();
        let status = res.status();
        let bytes = res.into_body().collect().await.unwrap().to_bytes();
        let value = if bytes.is_empty() {
            Value::Null
        } else {
            serde_json::from_slice(&bytes).unwrap()
        };
        (status, value)
    }

    async fn get(&self, path: &str, token: Option<&str>) -> (StatusCode, Value) {
        self.call(Method::GET, path, token, None).await
    }

    async fn post(&self, path: &str, token: Option<&str>, body: Value) -> (StatusCode, Value) {
        self.call(Method::POST, path, token, Some(body)).await
    }

    async fn register(&self, username: &str) -> String {
        let (status, body) = self
            .post(
                "/api/v1/auth/register",
                None,
                json!({ "username": username, "display_name": username.to_uppercase(), "password": "supersecret" }),
            )
            .await;
        assert_eq!(status, StatusCode::OK, "{body}");
        body["token"].as_str().unwrap().to_string()
    }

    async fn workout(&self, token: &str, exercise: &str, reps: i64) -> Value {
        let (status, body) = self
            .post(
                "/api/v1/activities",
                Some(token),
                json!({ "exercise": exercise, "title": "Evening set", "reps": reps, "average_quality": 90.0,
                        "duration_ms": 60000, "calories": 12.5, "badges": ["Century"], "rep_qualities": [90, 95] }),
            )
            .await;
        assert_eq!(status, StatusCode::OK, "{body}");
        body
    }
}

#[tokio::test]
async fn health_check() {
    let app = TestApp::new().await;
    let (status, body) = app.get("/health", None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["ok"], true);
}

#[tokio::test]
async fn register_login_logout() {
    let app = TestApp::new().await;
    let token = app.register("alice").await;

    // Usernames are unique, case-insensitively.
    let (status, _) = app
        .post(
            "/api/v1/auth/register",
            None,
            json!({ "username": "ALICE", "display_name": "x", "password": "supersecret" }),
        )
        .await;
    assert_eq!(status, StatusCode::CONFLICT);

    // Validation.
    let (status, _) = app
        .post(
            "/api/v1/auth/register",
            None,
            json!({ "username": "a!", "display_name": "x", "password": "supersecret" }),
        )
        .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, _) = app
        .post(
            "/api/v1/auth/register",
            None,
            json!({ "username": "bobby", "display_name": "x", "password": "short" }),
        )
        .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    let (status, me) = app.get("/api/v1/me", Some(&token)).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(me["username"], "alice");
    assert_eq!(me["is_me"], true);

    let (status, _) = app
        .post(
            "/api/v1/auth/login",
            None,
            json!({ "username": "alice", "password": "wrong-password" }),
        )
        .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    let (status, login) = app
        .post(
            "/api/v1/auth/login",
            None,
            json!({ "username": "alice", "password": "supersecret" }),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    let token2 = login["token"].as_str().unwrap().to_string();
    assert_ne!(token, token2);

    app.post("/api/v1/auth/logout", Some(&token2), json!({}))
        .await;
    let (status, _) = app.get("/api/v1/me", Some(&token2)).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    // The other session still works.
    assert_eq!(app.get("/api/v1/me", Some(&token)).await.0, StatusCode::OK);
}

#[tokio::test]
async fn auth_is_required_for_writes() {
    let app = TestApp::new().await;
    let (status, _) = app
        .post(
            "/api/v1/activities",
            None,
            json!({ "exercise": "squat", "reps": 5 }),
        )
        .await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    let (status, _) = app.get("/api/v1/feed", Some("not-a-token")).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn activities_validate_input() {
    let app = TestApp::new().await;
    let t = app.register("alice").await;
    let (status, _) = app
        .post(
            "/api/v1/activities",
            Some(&t),
            json!({ "exercise": "moonwalk", "reps": 5 }),
        )
        .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, _) = app
        .post(
            "/api/v1/activities",
            Some(&t),
            json!({ "exercise": "squat", "reps": 0 }),
        )
        .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, _) = app
        .post(
            "/api/v1/activities",
            Some(&t),
            json!({ "exercise": "squat", "reps": -3 }),
        )
        .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let a = app.workout(&t, "squat", 20).await;
    assert_eq!(a["reps"], 20);
    assert_eq!(a["badges"], json!(["Century"]));
    assert_eq!(a["user"]["username"], "alice");
}

#[tokio::test]
async fn feed_shows_self_and_followed_only() {
    let app = TestApp::new().await;
    let alice = app.register("alice").await;
    let bob = app.register("bob").await;
    let carol = app.register("carol").await;

    app.workout(&alice, "squat", 10).await;
    app.workout(&bob, "pushUp", 15).await;
    app.workout(&carol, "plank", 1).await;

    let (_, feed) = app.get("/api/v1/feed", Some(&alice)).await;
    assert_eq!(feed.as_array().unwrap().len(), 1);

    let (status, profile) = app
        .post("/api/v1/users/bob/follow", Some(&alice), json!({}))
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(profile["is_following"], true);
    assert_eq!(profile["followers"], 1);

    let (_, feed) = app.get("/api/v1/feed", Some(&alice)).await;
    let users: Vec<&str> = feed
        .as_array()
        .unwrap()
        .iter()
        .map(|a| a["user"]["username"].as_str().unwrap())
        .collect();
    assert_eq!(users, ["bob", "alice"]);

    // Pagination.
    let first_id = feed[0]["id"].as_i64().unwrap();
    let (_, page2) = app
        .get(
            &format!("/api/v1/feed?before={first_id}&limit=10"),
            Some(&alice),
        )
        .await;
    assert_eq!(page2.as_array().unwrap().len(), 1);
    assert_eq!(page2[0]["user"]["username"], "alice");

    // Can't follow yourself.
    let (status, _) = app
        .post("/api/v1/users/alice/follow", Some(&alice), json!({}))
        .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    let (_, profile) = app
        .call(
            Method::DELETE,
            "/api/v1/users/bob/follow",
            Some(&alice),
            None,
        )
        .await;
    assert_eq!(profile["is_following"], false);
}

#[tokio::test]
async fn hype_and_comments() {
    let app = TestApp::new().await;
    let alice = app.register("alice").await;
    let bob = app.register("bob").await;
    let activity = app.workout(&alice, "burpee", 25).await;
    let id = activity["id"].as_i64().unwrap();

    let (status, a) = app
        .post(
            &format!("/api/v1/activities/{id}/hype"),
            Some(&bob),
            json!({ "emoji": "💪" }),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(a["hype_count"], 1);
    assert_eq!(a["hyped_by_me"], true);
    assert_eq!(a["reactions"], json!(["💪"]));

    // Changing your reaction doesn't double count.
    let (_, a) = app
        .post(
            &format!("/api/v1/activities/{id}/hype"),
            Some(&bob),
            json!({ "emoji": "🔥" }),
        )
        .await;
    assert_eq!(a["hype_count"], 1);
    let (status, _) = app
        .post(
            &format!("/api/v1/activities/{id}/hype"),
            Some(&bob),
            json!({ "emoji": "💩" }),
        )
        .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    // Default reaction when no body is sent.
    let (_, a) = app
        .call(
            Method::POST,
            &format!("/api/v1/activities/{id}/hype"),
            Some(&alice),
            None,
        )
        .await;
    assert_eq!(a["hype_count"], 2);

    let (_, comments) = app
        .post(
            &format!("/api/v1/activities/{id}/comments"),
            Some(&bob),
            json!({ "body": "Beast mode!" }),
        )
        .await;
    assert_eq!(comments.as_array().unwrap().len(), 1);
    assert_eq!(comments[0]["user"]["username"], "bob");
    assert_eq!(comments[0]["mine"], true);
    let (status, _) = app
        .post(
            &format!("/api/v1/activities/{id}/comments"),
            Some(&bob),
            json!({ "body": "   " }),
        )
        .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);

    let (_, a) = app
        .get(&format!("/api/v1/activities/{id}"), Some(&alice))
        .await;
    assert_eq!(a["comment_count"], 1);
    assert_eq!(a["hyped_by_me"], true);

    // The activity owner can moderate comments on their workout.
    let comment_id = comments[0]["id"].as_i64().unwrap();
    let (status, _) = app
        .call(
            Method::DELETE,
            &format!("/api/v1/comments/{comment_id}"),
            Some(&alice),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK);

    let (_, a) = app
        .call(
            Method::DELETE,
            &format!("/api/v1/activities/{id}/hype"),
            Some(&bob),
            None,
        )
        .await;
    assert_eq!(a["hype_count"], 1);

    // Only the owner can delete the activity.
    let (status, _) = app
        .call(
            Method::DELETE,
            &format!("/api/v1/activities/{id}"),
            Some(&bob),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    let (status, _) = app
        .call(
            Method::DELETE,
            &format!("/api/v1/activities/{id}"),
            Some(&alice),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(
        app.get(&format!("/api/v1/activities/{id}"), None).await.0,
        StatusCode::NOT_FOUND
    );
}

#[tokio::test]
async fn leaderboards_rank_users() {
    let app = TestApp::new().await;
    let alice = app.register("alice").await;
    let bob = app.register("bob").await;
    let carol = app.register("carol").await;
    app.workout(&alice, "squat", 30).await;
    app.workout(&alice, "squat", 30).await;
    app.workout(&bob, "squat", 50).await;
    app.workout(&carol, "squat", 10).await;
    app.workout(&carol, "pushUp", 100).await;

    let (status, lb) = app
        .get(
            "/api/v1/leaderboard?exercise=squat&period=week",
            Some(&carol),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{lb}");
    let names: Vec<&str> = lb["entries"]
        .as_array()
        .unwrap()
        .iter()
        .map(|e| e["user"]["username"].as_str().unwrap())
        .collect();
    assert_eq!(names, ["alice", "bob", "carol"]);
    assert_eq!(lb["entries"][0]["value"], 60.0);
    assert_eq!(lb["entries"][2]["is_me"], true);

    let (_, best) = app
        .get("/api/v1/leaderboard?exercise=squat&metric=best", None)
        .await;
    assert_eq!(best["entries"][0]["user"]["username"], "bob");

    let (_, following) = app
        .get(
            "/api/v1/leaderboard?exercise=squat&scope=following",
            Some(&carol),
        )
        .await;
    assert_eq!(following["entries"].as_array().unwrap().len(), 1);

    let (status, _) = app.get("/api/v1/leaderboard?period=decade", None).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (status, _) = app.get("/api/v1/leaderboard?scope=following", None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn challenges_track_progress() {
    let app = TestApp::new().await;
    let alice = app.register("alice").await;

    let (status, list) = app.get("/api/v1/challenges", Some(&alice)).await;
    assert_eq!(status, StatusCode::OK);
    let squat = list
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["title"] == "500 Squat Week")
        .unwrap()
        .clone();
    assert_eq!(squat["official"], true);
    assert_eq!(squat["joined"], false);
    let id = squat["id"].as_i64().unwrap();

    let (_, joined) = app
        .post(
            &format!("/api/v1/challenges/{id}/join"),
            Some(&alice),
            json!({}),
        )
        .await;
    assert_eq!(joined["joined"], true);
    assert_eq!(joined["members"], 1);

    app.workout(&alice, "squat", 40).await;
    app.workout(&alice, "pushUp", 40).await;
    let (_, list) = app.get("/api/v1/challenges", Some(&alice)).await;
    let squat = list
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["id"] == id)
        .unwrap();
    assert_eq!(squat["my_progress"], 40);
    let grind = list
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["title"] == "Daily Grind")
        .unwrap();
    assert_eq!(grind["my_progress"], 2);

    let (_, board) = app
        .get(
            &format!("/api/v1/challenges/{id}/leaderboard"),
            Some(&alice),
        )
        .await;
    assert_eq!(board[0]["value"], 40.0);

    // User-created challenges.
    let (status, mine) = app
        .post(
            "/api/v1/challenges",
            Some(&alice),
            json!({ "title": "Burpee Bros", "exercise": "burpee", "metric": "reps", "goal": 100, "days": 7 }),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{mine}");
    assert_eq!(mine["official"], false);
    assert_eq!(mine["creator"], "alice");
    assert_eq!(mine["joined"], true);
    let (status, _) = app
        .post(
            "/api/v1/challenges",
            Some(&alice),
            json!({ "title": "x", "metric": "vibes", "goal": 1, "days": 1 }),
        )
        .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn duels_flow() {
    let app = TestApp::new().await;
    let alice = app.register("alice").await;
    let bob = app.register("bob").await;

    let (status, duel) = app
        .post(
            "/api/v1/duels",
            Some(&alice),
            json!({ "opponent": "bob", "exercise": "pushUp", "hours": 24 }),
        )
        .await;
    assert_eq!(status, StatusCode::OK, "{duel}");
    assert_eq!(duel["status"], "pending");
    assert_eq!(duel["you_are_challenger"], true);
    let id = duel["id"].as_i64().unwrap();

    // Only the opponent can accept.
    let (status, _) = app
        .post(
            &format!("/api/v1/duels/{id}/accept"),
            Some(&alice),
            json!({}),
        )
        .await;
    assert_eq!(status, StatusCode::FORBIDDEN);
    let (_, duel) = app
        .post(&format!("/api/v1/duels/{id}/accept"), Some(&bob), json!({}))
        .await;
    assert_eq!(duel["status"], "active");
    let (status, _) = app
        .post(
            &format!("/api/v1/duels/{id}/decline"),
            Some(&bob),
            json!({}),
        )
        .await;
    assert_eq!(status, StatusCode::CONFLICT);

    app.workout(&alice, "pushUp", 22).await;
    app.workout(&alice, "pushUp", 30).await;
    app.workout(&bob, "pushUp", 25).await;
    app.workout(&bob, "squat", 99).await;

    let (_, duels) = app.get("/api/v1/duels", Some(&bob)).await;
    let d = &duels[0];
    assert_eq!(d["challenger_score"], 30);
    assert_eq!(d["opponent_score"], 25);
    assert_eq!(d["you_are_challenger"], false);
    assert_eq!(d["winner"], Value::Null);

    let (status, _) = app
        .post(
            "/api/v1/duels",
            Some(&alice),
            json!({ "opponent": "alice", "exercise": "pushUp", "hours": 24 }),
        )
        .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn profiles_and_search() {
    let app = TestApp::new().await;
    let alice = app.register("alice").await;
    app.register("alicia").await;
    app.register("bob").await;
    app.workout(&alice, "squat", 12).await;

    let (_, results) = app.get("/api/v1/users/search?q=ali", None).await;
    assert_eq!(results.as_array().unwrap().len(), 2);
    // LIKE wildcards are treated literally.
    let (_, results) = app.get("/api/v1/users/search?q=%25", None).await;
    assert_eq!(results.as_array().unwrap().len(), 0);

    let (_, profile) = app.get("/api/v1/users/alice", None).await;
    assert_eq!(profile["stats"]["total_reps"], 12);
    assert_eq!(profile["stats"]["week_reps"], 12);
    assert_eq!(profile["is_me"], false);

    let (_, updated) = app
        .call(
            Method::PATCH,
            "/api/v1/me",
            Some(&alice),
            Some(json!({ "display_name": "Alice A.", "bio": "Squats daily" })),
        )
        .await;
    assert_eq!(updated["display_name"], "Alice A.");
    assert_eq!(updated["bio"], "Squats daily");

    let (_, acts) = app.get("/api/v1/users/alice/activities", None).await;
    assert_eq!(acts.as_array().unwrap().len(), 1);
    assert_eq!(
        app.get("/api/v1/users/nobody", None).await.0,
        StatusCode::NOT_FOUND
    );
}
