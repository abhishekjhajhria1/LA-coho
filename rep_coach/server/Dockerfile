# Rep Coach social server: docker build -t rep-coach-server . && docker run -p 8080:8080 -v repcoach:/data rep-coach-server
FROM rust:1-slim AS build
WORKDIR /app
COPY Cargo.toml Cargo.lock ./
COPY src ./src
RUN cargo build --release --locked

FROM debian:bookworm-slim
RUN useradd --create-home app && mkdir /data && chown app /data
COPY --from=build /app/target/release/rep_coach_server /usr/local/bin/rep_coach_server
USER app
WORKDIR /data
ENV DATABASE_URL=sqlite:///data/rep_coach.db \
    BIND=0.0.0.0:8080 \
    RUST_LOG=info
EXPOSE 8080
VOLUME /data
CMD ["rep_coach_server"]
