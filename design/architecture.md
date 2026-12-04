# Architecture

Status: draft. Items marked **OPEN** are undecided.

This document has two parts:

- **Part 1: Package architecture.** The `birdbandeR` R package, which any bird banding operation can adopt and point at its own storage.
- **Part 2: Bird Lab deployment.** The specific app and back-end being built for Bird Lab, which is the first consumer of the package.

Decisions are prefixed `P` (package) or `B` (Bird Lab).

## Overview

birdbandeR is a Shiny front-end for entering bird banding data in the field. Banders create a session (name, start time, location, nets) and then enter one banding record per bird through a multi-page form. Reporting and analysis are out of scope and handled by a separate reporting app, except for generating a summary of the session after it is complete.

The front-end is agnostic to the back-end, and is parametrized so that any banding operation can adopt it (see the README). The Bird Lab app and back-end are developed in parallel, as the reference deployment.

```mermaid
flowchart LR
  subgraph Package[birdbandeR package]
    UI[Shiny modules + validation config] --> I{{Storage interface}}
    I --> PQ[Parquet: local / S3]
    I --> DB[DBI: SQLite / DuckDB / Postgres]
    I --> API[REST API adapter]
    I --> OT[Other: custom backends]
  end
  subgraph BL[Bird Lab deployment]
    APP[Bird Lab app: config + run_app] --> UI
    DB --> PG[(Postgres)]
    PG -->|read-only role| R[Reporting app]
  end
```

### Current state

- Sessions and banding records are written as Parquet files under `test_data/` (`server.R`).
- Tables are read back with `arrow::open_dataset()` inside `reactiveFileReader()`, polling every second (`R/fetch_from_storage.R`).
- `ui.R` and `server.R` are app scripts at the repo root, not exported package functions.
- The filesystem is the only storage. There is no database, authentication, or sync.

---

# Part 1: Package architecture

## Package constraints

| Area | Constraint |
|---|---|
| Adoption | Any bird banding operation can adopt the package and point it at its own storage. |
| Storage | Records can be stored in a variety of storage systems, not only one. |
| Configuration | Fields and validation rules are parametrized per operation (issue #33). |
| Devices | The UI must work on laptops and in iPad browsers. |
| Concurrency | One user enters data for a given session. Real-time multi-user conflict handling is not required. |
| Connectivity | Occasional disconnections must not lose data. Extended offline work is not required. |

## Package responsibilities

| In the package | Not in the package |
|---|---|
| Shiny UI and server modules | Hosting and deployment |
| Validation from configuration | Authentication (each operation supplies its own) |
| Storage interface and built-in backends | Operation-specific schemas, roles, and infrastructure |
| Contract tests for backends | Reporting |

## Decisions

### P1. Storage interface

**Status:** proposed, details **OPEN**

The package talks to storage only through a small interface, so records can be stored in a variety of systems. A backend is an object that implements a few functions:

- `list_sessions()`
- `upsert_session(session)`
- `list_records(session_id)`
- `upsert_record(record)`

Contract:

- Records and sessions are identified by UUID (see P2).
- `upsert_*` is idempotent: writing the same UUID twice results in one row.
- Reads return a tibble.
- Credentials are supplied through the backend's configuration, from environment variables or the host's secret store, never stored in the package.

Implementation options for the interface: S3 generics dispatching on a backend class (lightest), or S7 / R6.

Built-in backends, in order:

1. **Parquet** (local path or S3, via arrow). This is the current behavior.
2. **DBI**, covering SQLite, DuckDB, and Postgres with one implementation using `INSERT ... ON CONFLICT DO UPDATE`.

Other systems (REST API, Google Sheets, pins, and so on) can be added by implementing the same functions.

A single shared contract test suite (testthat) runs against every backend. It covers upserting twice without duplicates, listing by session, and round-tripping column types. Adopters who write their own backend can run it to check their work.

Refresh: the interface should let the app trigger a refresh after its own saves. Polling (`reactiveFileReader()` today) is optional and backend-specific.

### P2. Record identity and idempotent writes

**Status:** proposed

- `session_id` and banding record IDs are UUIDs. The session name becomes a display field.
- Writes are upserts keyed on UUID, so retrying after a disconnect cannot create duplicates.
- Records carry created and updated timestamps in UTC.
- Banding records are stored one row per bird, not one file per session (the current behavior overwrites earlier birds).

### P3. Browser cache scope

**Status:** decided in principle, implementation **OPEN** (see issue #55)

A Shiny server restart or websocket drop loses all server-side state (`reactiveValues`, `active_session`). The browser cache only needs to hold:

1. The in-progress form draft.
2. The active session ID.
3. Records submitted but not yet confirmed by the server.

This does not require a full sync engine. Candidates: shinyStorePlus, or a small custom IndexedDB queue.

The cache talks to the Shiny server, which calls the storage interface. Its design is therefore independent of which backend an operation uses.

### P4. Configurable schema versus storage

**Status:** **OPEN**

Fields and validation rules are configurable per operation, but SQL backends need fixed columns. Options:

- A core set of required columns plus a JSON column for operation-specific fields.
- Generate table definitions from the configuration.
- Fix the schema in v1 and make it configurable later.

This affects every backend and should be decided early.

### P5. Package structure

**Status:** proposed

- Export Shiny modules (UI and server) and a `run_app(backend, config)` entry point.
- Replace the root `ui.R` and `server.R` with a thin example, or remove them.
- Replace `fetch_session_data()` and `fetch_banding_data()` with calls through the storage interface.

## Known issues to address before sync

- Banding saves overwrite each other (file named by session).
- Session IDs are user-typed and can collide across devices.
- No validation, so skipped fields can look like real data (slider defaults).
- Time inputs are free text parsed with `ymd_hms()`, so malformed values silently become `NA`.
- The sync status icon in `ui.R` is not connected to anything.

---

# Part 2: Bird Lab deployment

The Bird Lab app and back-end are a separate project that depends on the package. Decisions in this part do not constrain other operations that adopt the package.

## Target state

```mermaid
flowchart LR
  U[Laptop / iPad browser] -->|HTTPS| P[Reverse proxy / authentication]
  P --> S[Shiny server in a container]
  S -->|DBI backend, upsert by UUID| D[(Managed Postgres)]
  D --> S
  U -. draft form state, active session, unconfirmed saves .- I[(Browser IndexedDB)]
  D -->|read-only role| R[Reporting app]
```

## Bird Lab constraints

| Area | Constraint |
|---|---|
| Connectivity | Cell signal is available about 98% of the time. The app only needs to tolerate occasional disconnections. |
| Devices | Data entry on a laptop. The app must also work in iPad browsers. |
| Users | About 5 Bird Lab users need login access. |
| Reporting | Out of scope. A separate reporting app consumes the data. |
| Access | Only Bird Lab personnel may log in. |
| URL | Served at a subdomain of the existing site (for example `banding.birdlab.org`), with a sign-in page. |
| Budget | Hosting cost is a significant factor. Self-hosting in the cloud is substantially cheaper than a managed Posit Connect deployment, at the cost of more maintenance. Authentication is the main driver of the difference. |

## Decisions

### B1. Hosted Shiny app with a central database

**Status:** proposed, pending team confirmation

The app runs on a server and writes to a central database. Alternatives considered:

- **Local-first (Shiny on the banding laptop, periodic sync):** rejected. iPads cannot run R, and field laptops would need installation and maintenance.
- **Offline-capable PWA with an API:** rejected as overbuilt for 98% connectivity. It would move data entry out of Shiny.

### B2. Database access

**Status:** proposed

- Use the package's DBI backend with `pool` and `RPostgres`.
- Credentials come from server environment variables only.
- The reporting app connects with a read-only database role.

**OPEN:** whether the Bird Lab back-end is a database the app connects to directly, or an API in front of one. If it is an API, the app would use a REST backend instead of DBI.

### B3. Authentication

**Status:** **OPEN**

Options:

- Reverse proxy with OIDC (for example Caddy or oauth2-proxy). Leaves app code unchanged.
- `shinymanager`, with a user table in the database.
- Organization SSO, if available.

Shiny Server Open Source has no built-in authentication, so this choice must be made before deployment.

### B4. Database hosting

**Status:** **OPEN**

- Managed Postgres (RDS, Cloud SQL, Supabase, Neon): higher cost, backups and patching handled.
- Postgres in a container on the same VM: cheaper, but backups and recovery are our responsibility.

### B5. App hosting platform

**Status:** **OPEN**

- Self-hosted container on a cloud VM (Shiny Server Open Source or ShinyProxy). Cheapest, more maintenance.
- Posit Connect Cloud (Advanced plan). Much higher cost, less maintenance.

## Cost comparison (B5)

Assumes about 5 Bird Lab users who need login access. Figures are list prices from public pricing pages as of December 2026 and should be re-checked before a decision. The database is a separate cost in both options and is excluded from the app hosting rows.

| Item | Posit Connect Cloud (Advanced plan) | Self-hosted container on a cloud VM |
|---|---|---|
| App hosting | about $2,490/yr (annual) to $2,988/yr (monthly): $249/month for 5 seats | about $144/yr (2 GB VM) to $288/yr (4 GB VM), before extras |
| Authentication | Included (role-based access control, email authentication) | Built and maintained by us |
| Backups, patching, TLS, monitoring | Handled by Posit | Handled by us |
| Database | Separate cost | Separate cost |
| Indicative total (app only) | $2,490-2,988/yr | about $170-240/yr plus extras below |

### Notes

- Connect Cloud Advanced is the cheapest Connect Cloud tier that restricts access to named users. The Enhanced tier uses private links without login, which is not identity-gated access. SSO is only on Enterprise.
- A 2 GB VM is likely tight for Shiny, tidyverse, arrow, and a reverse proxy together. A 4 GB VM is safer.
- The app will be served at a subdomain of the existing site (for example `banding.birdlab.org`), so no new domain registration is needed. Either option requires someone with access to the `birdlab.org` DNS records to add a record for the subdomain.
- Connect Cloud Advanced lists support for up to 5 custom domains, so a custom subdomain should be possible. The sign-in page is the platform's own, with limited branding control.
- Self-hosted gives full control of the sign-in page, but we are responsible for TLS certificates (for example Let's Encrypt) and DNS.
- The self-hosted figure excludes snapshot storage and any hosted identity provider.
- The largest self-hosted cost is maintenance time, which is not in these dollar figures.
- The Connect Cloud figures are for the hosted service, not self-hosted Posit Connect, which is priced much higher.

### Unverified items

- Whether 5 seats cover everyone who needs login access, including reviewers and the admin who publishes.
- Whether the 200 monthly usage credits per seat cover expected Shiny session usage.
- The current price of additional seats beyond 5.
- Current Connect Cloud plan prices (taken from search results, not checked on the live pricing page).
- Whether a 2 GB VM is enough for the app under real load.
- Whether Connect Cloud supports a custom subdomain such as `banding.birdlab.org` on the Advanced plan in practice, and how much of the sign-in page can be branded.
- Who controls the `birdlab.org` DNS records and how long a change takes.
- Costs of the authentication layer for the self-hosted option (OIDC provider, or shinymanager setup and upkeep).
- Database hosting cost, which depends on B4.
