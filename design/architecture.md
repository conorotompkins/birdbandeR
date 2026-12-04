# Architecture

Status: draft. Items marked **OPEN** are undecided.

## Overview

birdbandeR is a Shiny app for entering bird banding data in the field. Banders create a session (name, start time, location, nets) and then enter one banding record per bird through a multi-page form. Reporting and analysis are out of scope and handled by a separate reporting app, except for generating a summary of the session after it is complete.

### Current state

- Sessions and banding records are written as Parquet files under `test_data/` (`server.R`).
- Tables are read back with `arrow::open_dataset()` inside `reactiveFileReader()`, polling every second (`R/fetch_from_storage.R`).
- The filesystem is the only storage. There is no database, authentication, or sync.

### Target state

```mermaid
flowchart LR
  U[Laptop / iPad browser] -->|HTTPS| P[Reverse proxy / authentication]
  P --> S[Shiny server in a container]
  S -->|DBI upsert by UUID| D[(Managed Postgres)]
  D --> S
  U -. draft form state, active session, unconfirmed saves .- I[(Browser IndexedDB)]
  D -->|read-only role| R[Reporting app]
```

## Constraints

| Area | Constraint |
|---|---|
| Connectivity | Cell signal is available about 98% of the time. The app only needs to tolerate occasional disconnections, not extended offline work. |
| Devices | Data entry on a laptop. The app must also work in iPad browsers. |
| Concurrency | One user enters data for a given session. Real-time multi-user conflict handling is not required. |
| Reporting | Out of scope. A separate reporting app consumes the data. |
| Access | Only Bird Lab personnel may log in. |
| Budget | Hosting cost is a significant factor. Self-hosting in the cloud is substantially cheaper than a managed Posit Connect deployment, at the cost of more maintenance. Authentication is the main driver of the difference. |

## Decisions

### D1. Hosted Shiny app with a central database

**Status:** decided (proposed, pending team confirmation)

The app runs on a server and writes to a central database. Alternatives considered:

- **Local-first (Shiny on the banding laptop, periodic sync):** rejected. iPads cannot run R, and field laptops would need installation and maintenance.
- **Offline-capable PWA with an API:** rejected as overbuilt for 98% connectivity. It would move data entry out of Shiny.

### D2. Browser cache scope

**Status:** decided in principle, implementation **OPEN** (see issue #55)

A Shiny server restart or websocket drop loses all server-side state (`reactiveValues`, `active_session`). The browser cache only needs to hold:

1. The in-progress form draft.
2. The active session ID.
3. Records submitted but not yet confirmed by the server.

This does not require a full sync engine. Candidates: shinyStorePlus, or a small custom IndexedDB queue.

### D3. Record identity and idempotent writes

**Status:** decided (proposed)

- `session_id` and banding record IDs are UUIDs. The session name becomes a display field.
- Writes are upserts keyed on UUID, so retrying after a disconnect cannot create duplicates.
- Records carry created and updated timestamps in UTC.
- Banding records are stored one row per bird, not one file per session (the current behavior overwrites earlier birds).

### D4. Database access

**Status:** decided (proposed)

- Use `DBI` with `pool` and `RPostgres`.
- Credentials come from server environment variables only.
- Replace `reactiveFileReader()` polling with queries that refresh after saves.
- The reporting app connects with a read-only database role.

### D5. Authentication

**Status:** **OPEN**

Options:

- Reverse proxy with OIDC (for example Caddy or oauth2-proxy). Leaves app code unchanged.
- `shinymanager`, with a user table in the database.
- Organization SSO, if available.

Shiny Server Open Source has no built-in authentication, so this choice must be made before deployment.

### D6. Database hosting

**Status:** **OPEN**

- Managed Postgres (RDS, Cloud SQL, Supabase, Neon): higher cost, backups and patching handled.
- Postgres in a container on the same VM: cheaper, but backups and recovery are our responsibility.

### D7. App hosting platform

**Status:** **OPEN**

- Self-hosted container on a cloud VM (Shiny Server Open Source or ShinyProxy). Cheapest, more maintenance.
- Posit Connect. Much higher cost, less maintenance.

## Known issues to address before sync

- Banding saves overwrite each other (file named by session).
- Session IDs are user-typed and can collide across devices.
- No validation, so skipped fields can look like real data (slider defaults).
- Time inputs are free text parsed with `ymd_hms()`, so malformed values silently become `NA`.
- The sync status icon in `ui.R` is not connected to anything.
