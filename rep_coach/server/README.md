# Rep Coach community server

A small, self-hostable Rust server (axum + SQLite) that powers the social side
of Rep Coach: profiles, follows, an activity feed with 🔥 hype reactions and
comments, leaderboards, weekly community challenges and head-to-head duels.

One binary, one SQLite file, no other services. Run it for yourself, your
friends, your club or your gym, then point the app at its URL.

## Run it

```bash
cd server
cargo run --release
# Rep Coach server listening on http://0.0.0.0:8080
```

Configuration via environment variables:

| Variable       | Default                     | Meaning                         |
| -------------- | --------------------------- | ------------------------------- |
| `DATABASE_URL` | `sqlite://rep_coach.db`     | SQLite database file            |
| `BIND`         | `0.0.0.0:8080`              | Address and port to listen on   |
| `RUST_LOG`     | `info`                      | Log level                       |

### Docker

```bash
docker build -t rep-coach-server .
docker run -d -p 8080:8080 -v repcoach:/data rep-coach-server
```

### In production

- Put it behind HTTPS (for example [Caddy](https://caddyserver.com):
  `reverse_proxy localhost:8080`). The app sends a bearer token with each
  request, so don't expose plain HTTP on the internet.
- Back up the SQLite file (`/data/rep_coach.db` in Docker).
- There is no rate limiting or email verification yet. Add a proxy-level rate
  limit if the server is public.

### Point the app at it

Enter the server URL in the app's **Community** tab, or bake it in at build
time so users don't have to type it:

```bash
flutter build apk --dart-define=REP_COACH_SERVER=https://repcoach.example.com
```

## Security model

- Passwords are hashed with Argon2id.
- Session tokens are 256-bit random values; only their SHA-256 hashes are
  stored, and logging out deletes the session.
- Activity content is validated and size-limited, and request bodies are capped
  at 256 KB.
- People can only delete their own workouts. They can delete their own comments
  and moderate comments on their own workouts.

## API

All endpoints are under `/api/v1`, take and return JSON, and authenticate with
`Authorization: Bearer <token>`. Errors look like `{"error": "message"}`.

| Method & path                         | Auth | What it does |
| ------------------------------------- | ---- | ------------ |
| `POST /auth/register`                 |      | Create an account → `{token, user}` |
| `POST /auth/login`                    |      | Log in → `{token, user}` |
| `POST /auth/logout`                   | ✓    | Revoke the current token |
| `GET /me`, `PATCH /me`                | ✓    | Your profile; update display name / bio |
| `GET /users/search?q=`                |      | Find people |
| `GET /users/{username}`               |      | Profile with followers and totals |
| `GET /users/{username}/activities`    |      | Their workouts (paged with `before`, `limit`) |
| `POST/DELETE /users/{username}/follow`| ✓    | Follow / unfollow |
| `GET /feed`                           | ✓    | You + people you follow, newest first |
| `POST /activities`                    | ✓    | Share a workout |
| `GET/DELETE /activities/{id}`         |      | View / delete (owner) |
| `POST/DELETE /activities/{id}/hype`   | ✓    | React with 🔥 💪 👏 🚀 🏆 😤 |
| `GET/POST /activities/{id}/comments`  |      | Read / add comments |
| `DELETE /comments/{id}`               | ✓    | Delete (author or workout owner) |
| `GET /leaderboard`                    |      | `exercise`, `period` (week/month/all), `metric` (total/best/form), `scope` (global/following) |
| `GET/POST /challenges`                |      | Active challenges with your progress; create one |
| `POST /challenges/{id}/join`          | ✓    | Join |
| `GET /challenges/{id}/leaderboard`    |      | Members ranked by progress |
| `GET/POST /duels`                     | ✓    | Your duels; challenge someone (best single set wins) |
| `POST /duels/{id}/accept`, `/decline` | ✓    | Answer a duel; the clock starts on accept |

Fresh official challenges ("500 Squat Week", "Push-up 300", "Plank Marathon",
"Daily Grind") are created automatically every week.

## Tests

```bash
cargo test
```

The integration tests in `tests/api.rs` drive the real router against an
in-memory database.
