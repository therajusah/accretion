# WebBuilder

Generate and edit React applications with an AI agent. The Next.js frontend uses a
FastAPI backend for authentication, chat history, and WebSocket progress. One bounded
OpenAI coding loop edits files in E2B. The backend runs production-build and browser
checks, allows two targeted repairs, and persists a final outcome. Stop and reconnect
operate on a run independently of its WebSocket connection.

See [orchestration, limits, and verification](docs/architecture/orchestration.md),
the [original audit](docs/research/2026-09-12-orchestration-audit.md), and the
[LLM Council decision](docs/council/council-transcript-2026-09-12-orchestration.md).

Project history retrieval and optional summaries are described in
[context and memory](docs/context-memory.md). Retrieval uses the existing database;
automatic compaction is disabled pending quality evaluation.

The [runtime skills](docs/runtime-skills.md) load the 13 original
Leonxlnx Taste skills, Anthropic's `frontend-design`, UI UX Pro Max, Impeccable,
Emil's `emil-design-eng`, and Vercel's React guidance and `find-skills`
on demand in the existing editing loop. Supporting references load individually;
UI UX Pro Max's search scripts and Impeccable's launcher are installed files, not runtime tools.
The skill catalog is available automatically in every editing run for every user;
the agent loads relevant instructions on demand. No activation flag is required.

## Deleting projects

Use **Delete** on a project card in the project list or workspace project drawer.
After confirmation, `DELETE /projects/{id}` checks ownership and refuses deletion
while a generation or preview-opening operation is active. The database transaction
removes the project, messages, runs, events, revisions, and derived memory, and queues
the saved revision objects, log archives, and legacy local directory for cleanup.
File deletion and sandbox termination start immediately after that transaction,
in parallel, with a 10-second cleanup wait. The response reports each independently
as `completed` or `queued`; the UI shows when cleanup is still pending. Failed or
timed-out work retains its durable records for the backend maintenance loop to retry
(60 seconds between passes). No separate queue service or new table is needed.

On the single-worker backend, file deletion waits for already-started uploads,
including uploads whose callers were cancelled. New uploads check that the project
still exists before writing. This replaces the fixed 24-hour cleanup delay. Successful
deletes remove their retry records; other queued objects continue processing after
individual failures. GCS generations and MinIO versions/delete
markers are removed by exact object name. Storage credentials need object-version
listing and deletion permissions. This does not delete the shared bucket.

Provider retention, object holds, database backups, and infrastructure access logs
have separate lifetimes. In particular, [GCS soft delete](https://cloud.google.com/storage/docs/soft-delete)
can retain recoverable objects after deletion until its retention period expires.
The application does not change bucket-wide retention policies. A successful delete
response means access is revoked. Even `completed` cleanup does not mean provider
backups or soft-deleted copies have already been permanently erased.

## Production

- Frontend: https://webbuilder.devraju.in (Vercel)
- Backend: https://webbuilder-api.devraju.in (Oracle)
- Database: PostgreSQL on Neon
- Default model: `gpt-5.6-luna`, configurable with `OPENAI_MODEL`

See [deployment configuration and rollback](deploy/README.md). Pushes to `main`
deploy the frontend through Vercel and backend changes through GitHub Actions.
The VM runs only the backend container, persistent project files, and Caddy.

## Local development

Docker Compose runs only PostgreSQL and local MinIO. The frontend and backend run on your machine.
Requires Docker Compose v2, Python 3.12+, uv, Node.js 22+, and make.

For a fresh checkout, copy `.env.example` to `.env` and
`frontend/.env.example` to `frontend/.env.local`. Fill the OpenAI and E2B
credentials and a random `SECRET_KEY` of at least 32 characters in `.env`.
Keep `DATABASE_URL` aligned with the `POSTGRES_*` values. Local frontend URLs
and `ALLOWED_ORIGINS` are already configured in these files.
Install dependencies once with `uv sync` and `npm --prefix frontend ci`.

Run these commands from the repository root:

```bash
# Dependencies: PostgreSQL on :5432 and MinIO on :9000/:9001.
docker compose up -d --build --wait
```

```bash
# Backend: localhost:8000 (in its own terminal).
make backend
```

```bash
# Frontend: localhost:3000 (in its own terminal).
make frontend
```

`make backend` runs the database migration and initializes the private local
MinIO bucket before starting Uvicorn with reload. This is a
fresh local database; it does not contain your production accounts or projects.
Open http://localhost:3000 and create a local account. AI generation still uses
the configured OpenAI and E2B services.

Use the `webbuilder-react-design-20260914` E2B template (`dwel3q1jkunk4chqfw7h`
in the existing deployment account), or build your own from `sandbox/Dockerfile`.
Templates without Playwright under `/opt/webbuilder-checks` cannot
run this backend's browser checks. The runner checks browser tooling before
calling the model and stops with a setup error if it is unavailable.
After changing `.env`, stop and restart `make backend`; Uvicorn source reload
does not reload the environment inherited from `uv run`.

Stop each app with Ctrl+C. Stop dependencies with `docker compose down`; their
named volumes preserve data. Run `docker compose logs -f postgres` for database logs.
The production stack remains in `deploy/compose.yaml`. See
[project persistence setup](docs/persistence-setup.md) for GCS, retention, recovery
and verification status. Set a private `MINIO_SECRET_KEY` when creating `.env`.

## E2B template

The sandbox contains Node LTS, React JSX, React Router, React Icons, Vite,
Tailwind CSS v4 and optional Motion for React. Python supports binary-safe
archives; Playwright and headless Chromium live outside the application.
Its server starts on port 5173. No OpenAI or database credentials are copied
into the sandbox template.

The [starter configuration](sandbox/README.md) documents exact versions,
neutral theme tokens, animation imports and upgrade policy. Starter files and
both npm lockfiles are checked in; `npm ci` replaces build-time scaffolding.
Updates use current stable releases at template release time, never floating
`latest` installs during a user's build. Generated apps only bundle Motion if
they import it. Full component kits, charts and 3D libraries remain on demand.

With the E2B CLI authenticated, build from its separate directory:

```bash
e2b template create webbuilder-react-design-20260914 --path sandbox --dockerfile Dockerfile \
  --cmd 'cd /home/user/react-app && npm run dev -- --host 0.0.0.0 --port 5173 --strictPort' \
  --ready-cmd 'curl -fsS http://127.0.0.1:5173/ >/dev/null' \
  --cpu-count 1 --memory-mb 1024
```

Set `E2B_TEMPLATE_ID` to the resulting template ID. Existing templates remain
available; building this template does not delete them.
The template built and smoke-checked on 14 September 2026 is
`dwel3q1jkunk4chqfw7h`. See the [validation record](docs/e2b-starter-validation-2026-09-14.md).
Restart the backend after changing its environment. Saved revisions retain their
recorded template IDs and dependencies; they are not automatically upgraded.
Older templates without Chromium cannot pass the new browser gate.

### Preview synchronization

Vite continues to serve the live app on port 5173 with HMR. After a successful
build of edited files, the backend replaces the project's Vite process once,
then checks the actual page at desktop and mobile sizes. This clears stale
server-side modules without regenerating code or creating another sandbox.
The browser check rejects the untouched `Ready to build` starter; passing it
is a smoke check, not proof that every requested feature was implemented.

Saved-file restoration stops Vite before replacing source files and installing
dependencies, then starts it once. Healthy unchanged resumes do not restart it.
An unhealthy reused preview gets one restart attempt in the same sandbox.
Failures preserve durable saved revisions and do not trigger AI repair calls
for server startup errors. A restart briefly interrupts the preview and resets
its in-memory UI state.

The host controller recognizes the existing template's Vite command and the
replacement process by project directory, executable, and explicit port. It
uses a sandbox-local lock and Linux process handles, never a public restart
endpoint or a broad `pkill`. Unknown port owners are not killed. No polling or
blanket dependency-cache deletion is enabled. The helper ships with the backend
and runs outside the archived source tree, so compatible existing templates
do not need rebuilding for this change.

OpenAI and E2B usage have their own billing or free-credit limits. Free frontend
and VM hosting do not make AI generation free.

## Local build

```bash
cd frontend
npm run build
```

This repository does not maintain test suites. Runtime build, preview, and
deployment readiness checks remain enabled. See AGENTS.md for contributor rules.
