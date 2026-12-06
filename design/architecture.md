# Architecture

Status: draft. Items marked **OPEN** are undecided.

This document has two parts:

- **Part 1: Package architecture.** The `birdbandeR` R package, which any bird banding operation can adopt and point at its own storage.
- **Part 2: Bird Lab deployment.** The specific app and backend being built for Bird Lab, which is the first consumer of the package.

Decisions are prefixed `P` (package) or `B` (Bird Lab).

## Overview

birdbandeR is a Shiny front-end for entering bird banding data in the field. Banders create a session (name, start time, location, nets) and then enter one banding record per bird through a multi-page form. Reporting and analysis are out of scope and handled by a separate reporting app, except for generating a summary of the session after it is complete.

The front-end is agnostic to the backend (the storage system), and is parametrized so that any banding operation can adopt it (see the README). The Bird Lab app and backend are developed in parallel, as the reference deployment.

```mermaid
flowchart LR
  subgraph Package[birdbandeR package]
    UI[Shiny modules + validation config] --> I{{Storage interface}}
    I --> PQ[Parquet adapter]
    I --> DB[DBI adapter]
    I --> API[REST API adapter]
    I --> OT[Other: custom storage adapters]
  end
  subgraph BE[Backends: storage systems]
    PQB[(Parquet files: local / S3)]
    DBB[(SQLite / DuckDB / Postgres)]
    APIB[REST API service]
    OTB[(Other storage)]
  end
  PQ --> PQB
  DB --> DBB
  API --> APIB
  OT --> OTB
  subgraph BL[Bird Lab deployment]
    APP[Bird Lab app: config + run_app] --> UI
    DBB -->|read-only role| R[Reporting app]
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
| Connectivity | Hosted mode: occasional disconnections must not lose data. Local mode: fully offline data entry is supported, with data synced later (P9). |

## Assumptions

Connectivity assumptions depend on the deployment mode (P9), not on the package:

- **Hosted mode:** the user has an internet connection when they start a session. The app is served over the network, so without a connection it cannot be loaded. The Bird Lab deployment states this assumption in Part 2.
- **Local mode:** no internet connection is needed to run the app or enter data. A connection is needed only for installation, updates, and syncing.

## Package responsibilities

| In the package | Not in the package |
|---|---|
| Shiny UI and server modules | Hosting and deployment |
| Validation from configuration | Authentication (each operation supplies its own) |
| Storage interface and built-in storage adapters, and a sync function between adapters | Operation-specific schemas, roles, and infrastructure |
| Contract tests for storage adapters | Reporting |

## Decisions

### P1. Storage interface

**Status:** **CONFIRFMED**

Terminology: the *backend* is the storage system itself (Postgres, Parquet files, and so on), which knows nothing about birdbandeR. A *storage adapter* is the set of R functions that interface with one backend. The app never reads or writes a backend directly; it calls the storage interface, and the adapter translates those calls for its backend (for example, Postgres via DBI).

The storage interface is five functions that every storage adapter implements:

- `check_schema(config)`
- `list_sessions()`
- `upsert_session(session)`
- `list_records(session_id)`
- `upsert_record(record)`

Optional media extension (see P8). An adapter that supports media also implements these functions. The app checks `supports_media()` and the config before showing any media inputs:

- `supports_media()`
- `upsert_media(media)`: writes media metadata (media UUID, the record or session it attaches to, kind, content type, size, upload status).
- `write_media(media_id, file, content_type)`: the server writes a file into the media store. Used for server-side uploads and for sync.
- `read_media(media_id)`: returns the path of a local copy of the file (downloaded to a temporary file if the store is remote). Used by sync.
- `confirm_media(media_id)`: checks that the file exists in the media store and marks the metadata as uploaded.
- `list_media(parent_id)`: returns a tibble of metadata for a record or session. It never returns file bytes.
- `media_download_url(media_id)`: returns a URL for viewing a file (short-lived for remote stores, a locally served path for local stores).
- `media_upload_url(media_id, content_type)`: **optional**. Returns a short-lived URL the browser uploads to directly. Only adapters whose store supports this (for example S3) implement it. Others return `NULL`.

The app picks the upload path by capability. If the adapter provides an upload URL, the browser uploads directly (hosted mode, P8). Otherwise the file goes through the Shiny server and `write_media()`. This is fine in local mode, because the browser and server are on the same machine.

The object key for a file is derived from its media UUID, so repeating an upload overwrites the same object and cannot create duplicates. The same UUID is used in the local and central stores. Adapters with no media store return `FALSE` from `supports_media()`.

Contract:

- The backend schema must match the declared config (see P4). `check_schema(config)` compares the fields the config declares (core columns plus configured measurements, with types and required or optional) against the backend. It returns the list of mismatches (missing fields, wrong types), and the app calls it at startup and refuses to start if there are any. It never changes the backend.
- Reads and writes cover exactly the fields the config declares. How they are laid out in the backend is up to the storage adapter.
- Records and sessions are identified by UUID (see P2).
- `upsert_*` is idempotent: writing the same UUID twice results in one row.
- Reads return a tibble.
- Credentials are supplied through the storage adapter's configuration, from environment variables or the host's secret store, never stored in the package.

Implementation options for the interface: S3 generics dispatching on a storage adapter class (lightest), or S7 / R6.

Built-in storage adapters, in order:

1. **Parquet** (local path or S3, via arrow). This is the current behavior.
2. **DBI**, covering SQLite, DuckDB, and Postgres with one implementation using `INSERT ... ON CONFLICT DO UPDATE`.

Other systems (REST API, Google Sheets, pins, and so on) can be added by implementing the same functions.

Built-in adapters may also provide an optional helper that creates the backend structure from the config (for example `create_tables(config)` for DBI). It is a convenience only. An operation with its own schema, such as Bird Lab, can ignore it and rely on `check_schema()`.

A single shared contract test suite (testthat) runs against every storage adapter, using a config. It covers upserting twice without duplicates, listing by session, round-tripping column types, round-tripping every field the config declares, and `check_schema()` reporting a missing or mistyped field. Adopters who write their own storage adapter can run it to check their work.

Refresh: the interface should let the app trigger a refresh after its own saves. Polling (`reactiveFileReader()` today) is optional and specific to the storage adapter.

### P2. Record identity and idempotent writes

**Status:** **CONFIRFMED**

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

When media is enabled (P8), the cache also holds queued media files and uploads them directly to storage:

- Each queued item stores the file, its media UUID, and a status: queued, uploading, uploaded, or failed.
- To upload, the browser asks the server for a fresh upload URL (`media_upload_url()`), because URLs are short-lived and may expire between attempts. It uploads to that URL, then asks the server to call `confirm_media()`.
- A failed attempt is retried with increasing delays, requesting a new URL each time. Retries are safe because the object key comes from the media UUID.
- Media is best-effort. A record is saved and never waits for its media. After repeated failures, or if the browser evicts the stored file, the item is marked failed and the bander is told, so unsent media is never presented as saved.
- The UI shows the status of each item.
- Media files are large, so they are removed from the browser as soon as the upload is confirmed. Browser storage limits on iPad (see P8) are a risk for queued files.

The browser cache applies to hosted mode (P9). In local mode the server and browser are on the same machine, so there is no network link to drop and the cache is not needed.

The cache talks to the Shiny server, which calls the storage interface. Its design is therefore independent of which backend an operation uses (and of its storage adapter).

### P4. Configurable schema versus storage

**Status:** decided in principle, details **OPEN**

The schema has two layers:

- **Core columns**, fixed by the package and present for every operation (for example `session_id`, record ID, band number, species name, created and updated timestamps). Storage adapters can rely on these existing, and the reporting app can rely on them across operations.
- **Configurable measurements**, defined per operation in the config (P6). Each operation chooses which measurements it collects, with their types and validation rules.

The package is designed around a configuration object for the measurements, not a hard-coded schema. Bird Lab is the reference customer, so the first configuration is Bird Lab's measurements. Supporting other operations' measurements beyond Bird Lab is planned for after v1.

**Contract between the config and the backend:** the contract is logical, not physical. The YAML config is the single source of truth for which fields exist and their types. The person who sets up a backend is responsible for making its schema match the config. The package does not own table definitions or migrations. It enforces the match with `check_schema(config)` (see P1), which runs at startup and fails fast on a mismatch.

How the measurements are laid out in a backend is each storage adapter's choice, as long as every declared field round-trips. Examples: a JSON column, one column per measurement, or a long-format measurements table. When the config changes (a new measurement or a new `config_version`), the backend must be migrated by whoever runs it, and `check_schema()` reports the drift.

**OPEN:**

- The exact list of core columns, and which of them the config may relabel or make optional.
- The mapping from config field types to expected backend types (for example `numeric`, `text`, `datetime` in UTC), which `check_schema()` needs.
- Whether the package gives any migration support, or only the optional `create_tables(config)` helper in built-in adapters.
- Whether the reporting app needs a stable physical layout across operations. If so, that is a Part 2 concern, not the package's.

### P5. Package structure

**Status:** **CONFIRMED**

- Export Shiny modules (UI and server) and a `run_app(storage_adapter, config)` entry point.
- Replace the root `ui.R` and `server.R` with a thin example app. The example app uses SQLite (via `RSQLite`) through the DBI storage adapter, so it runs locally and needs no external services. Media is enabled in the example app, using the local folder media store (P9), so the example app demonstrates and tests media without any external service. Files go through the Shiny server, not direct uploads, because the local store has no upload URLs. It serves as a demo for adopters and as a fixture for testing the storage interface and Shiny modules against a realistic backend.
- Replace `fetch_session_data()` and `fetch_banding_data()` with calls through the storage interface.

### P6. Configuration format

**Status:** proposed

- The configuration is a YAML file, read with the `yaml` package into an R list. Adopters could later supply an R list directly.
- The config is validated against a JSON Schema (for example with `jsonvalidate`) when the app starts. An invalid config fails at startup with a clear message, not during a banding session.
- A top-level `config_version` field is required, to support later schema evolution.
- v1 validation rules are declarative and per-field (for example `type`, `required`, `min`, `max`, `choices`). Cross-field rules and embedded R expressions are out of scope for v1.
- The schema declares each field's type, and string codes (such as species codes) must be quoted, to avoid YAML type coercion (`NO` or `NA` read as booleans or missing values).

- The data entry UI is generated from the config, not hand-built. UI factory functions read each field's definition from the YAML and return the matching Shiny input (for example text, numeric, select, date-time), with that field's validation applied. The pages and field order are also defined in the config.

**OPEN:**

- The config's schema for pages, field order, and conditional visibility, and the list of supported field types.
- How the factory functions map field types to inputs, and how the generated inputs work on iPad (touch-friendly widgets, time entry instead of free text).
- How reference data (species, nets, locations) is supplied.

### P7. Testing

**Status:** proposed

Tests run at three levels. Each uses the example config and SQLite (P5) unless noted.

| Level | What it tests | Tool |
|---|---|---|
| Storage adapter | The storage interface contract: idempotent upserts, listing by session, round-tripping every declared field, and `check_schema()` catching a missing or mistyped field (see P1). For adapters that support media: `write_media()` and `read_media()` round-trip, repeated writes create no duplicates, and `confirm_media()` and `list_media()` report status correctly | The shared contract test suite (`testthat`), run against every storage adapter |
| Shiny modules | Each module's server logic, including validation, saves through the storage interface, and attaching media to a record or session | `shiny::testServer()` |
| End to end | The example app as a user sees it: entering a session and records, attaching a photo or audio file, saving, reloading, and the session summary | `shinytest2`, launching the example app against a fresh SQLite file and media folder for each run |
| Sync | Copying sessions, records, and media from the local adapter to a second adapter: no duplicates when run twice, resuming after an interrupted run, and per-item media failures not failing record sync (see P9) | `testthat`, with two adapters (for example two SQLite files and two media folders) |

- Adopters who write their own storage adapter can run the contract tests against it.
- SQLite is embedded, so it does not reproduce network failures, latency, or Postgres-specific SQL behavior. To test the retry and cache behavior in P2 and P3, a wrapper storage adapter that injects failures (for example, a save that fails once and then succeeds) is needed.
- The browser-direct upload path (`media_upload_url()`) is not covered by the example app, since the local store has no upload URLs. It is tested with the S3-compatible media adapter (for example against MinIO in CI), plus the manual iPad checklist for camera and microphone capture.
- The contract tests should also run against a real Postgres in CI (for example, a service container), so dialect differences from SQLite show up before deployment.

End-to-end tests run in desktop Chrome in CI. iPad behavior (touch input, camera, microphone) is covered by a manual checklist run before each release, not by automated tests.

### P8. Media (images and audio)

**Status:** proposed

Banding operations may want to attach photos of captured birds and audio notes. Media is optional in two ways:

- **Per record:** a record never requires media. It is saved on its own, and media attaches to it separately, so a failed or pending media upload cannot block or lose a record.
- **As a capability:** an operation can run the package without media, and a storage adapter does not have to support it.

Design consequences:

- Media is stored apart from the record, linked by the record's UUID, not as columns in the record row. Media items have their own UUIDs, and uploads are idempotent like record writes (P2).
- Media functions are an optional extension of the storage interface (for example `upsert_media()`, `get_media()`, `list_media(record_id)`). An adapter declares whether it supports media. Media bytes do not pass through the tibble-based read functions.
- The config (P6) has an optional media section that enables media and declares limits (file size, count per record, allowed formats). `check_schema()` checks media storage only when media is enabled.
- A backend may keep records and media in different systems, for example records in Postgres and files in object storage. The storage adapter is responsible for combining them.
- The browser cache (P3) can treat queued media as best-effort, while records stay strict. The UI must show the upload status of each item, so a bander never believes unsent media is saved.

Decisions:

- **Scope:** media is part of v1, as an optional capability. Bird Lab is the reference customer for it.
- **Upload path (hosted mode):** files go directly from the browser to storage using short-lived upload URLs, not through the Shiny server. In local mode, files go through the Shiny server into a local folder (P1, P9). The server only issues the URL and records the result. This avoids Shiny upload size limits and websocket drops on large files. It requires custom JavaScript and CORS configuration on the media store.
- **Attachment level:** media can attach to a record or to a session (for example, a session audio note).
- **Photo resizing:** photos are resized in the browser before upload, with the maximum dimension set in the config. Originals are not kept.

**OPEN:**

- Not every storage adapter can issue upload URLs, so media support in v1 is limited to object-storage-style media stores (S3 or compatible). The storage interface functions are in P1, the upload retry design is in P3, and the example app has media disabled (P5).
- How the S3-compatible media adapter is tested in CI (for example MinIO). The local folder media store covers the media contract tests without any service (P9).
- How the browser handles iPad storage limits and eviction for queued files.
- Size and format limits, other than photo dimensions.
- Audio recording in the browser (MediaRecorder) and the differing formats on iPad and desktop.

### P9. Deployment modes and sync

**Status:** proposed

The package supports two deployment modes with the same Shiny modules, config, and storage interface:

| | Hosted mode | Local mode |
|---|---|---|
| Where the app runs | A server, used from a browser | On the bander's laptop |
| Backend | Central storage (for example Postgres) | Local storage (for example SQLite) |
| Internet needed | At session start, and to keep working | Only for installation, updates, and syncing |
| Devices | Laptops and iPad browsers | Laptops only, because iPads cannot run R |
| Browser cache (P3) | Used | Not needed |

Local mode is for operations in remote areas without an internet connection.

**Sync.** The package provides a sync function that copies sessions and records from one storage adapter to another, typically from a local adapter to the central one. It uses the idempotent upserts keyed on UUID (P1, P2), so running it twice, or after a partial failure, creates no duplicates. UUIDs are generated on each device, so sessions from different laptops cannot collide. Sync is one-way (push). Because one user enters data for a given session, conflict resolution is not needed. The function reports what was copied and what failed.

**Media in sync.** After sessions and records, sync copies media:

1. Copy media metadata with `upsert_media()`.
2. For each item the target does not yet have as uploaded, call `read_media()` on the source, `write_media()` on the target, then `confirm_media()` on the target.

Media failures are reported per item and never fail the record sync. Because the target's upload status decides what to copy, an interrupted sync resumes where it left off, and the object key from the media UUID makes repeats harmless. Sync never deletes local files. The bander removes them after checking that everything is confirmed.

**Local mode requirements:**

- All front-end assets, the config file, and reference data are available locally, with no run-time fetching from the internet.
- The local adapter creates its tables from the config on first run (the optional `create_tables(config)` helper in P1).
- Media works offline through a local folder media store. The local storage adapter keeps media metadata in its database and the files in a folder named by media UUID. It implements `write_media()`, `read_media()`, `confirm_media()`, `list_media()`, and `media_download_url()`, but not `media_upload_url()`, so files go through the Shiny server. Without a local media store, media is disabled in local mode.
- The current user is set locally (in the config or prompted at launch), since there is no login.
- Timestamps come from the laptop clock, which may drift without an internet time source.

**OPEN:**

- The sync function's name and signature, and whether it can run from inside the app or only from the R console.
- How to install and update R and the package on laptops (for example, an installer or a container image).
- How banders back up or export local data before it is synced.

## Known issues to address before sync

- Banding saves overwrite each other (file named by session).
- Session IDs are user-typed and can collide across devices.
- No validation, so skipped fields can look like real data (slider defaults).
- Time inputs are free text parsed with `ymd_hms()`, so malformed values silently become `NA`.
- The sync status icon in `ui.R` is not connected to anything.

---

# Part 2: Bird Lab deployment

The Bird Lab app and backend are a separate project that depends on the package. Decisions in this part do not constrain other operations that adopt the package.

## Target state

```mermaid
flowchart LR
  U[Laptop / iPad browser] -->|HTTPS| P[Reverse proxy / authentication]
  P --> S[Shiny server in a container]
  S -->|DBI storage adapter, upsert by UUID| D[(Managed Postgres)]
  D --> S
  U -. draft form state, active session, unconfirmed saves .- I[(Browser IndexedDB)]
  D -->|read-only role| R[Reporting app]
```

## Bird Lab constraints

| Area | Constraint |
|---|---|
| Connectivity | Cell signal is available about 98% of the time. The app only needs to tolerate occasional disconnections. |
| Assumption | Bird Lab runs in hosted mode (P9), so the user has an internet connection when they start a session. Without one, the app cannot be loaded. |
| Devices | Data entry on a laptop. The app must also work in iPad browsers. |
| Users | About 5 Bird Lab users need login access. |
| Reporting | Out of scope. A separate reporting app consumes the data. |
| Access | Only Bird Lab personnel may log in. |
| URL | Served at a subdomain of the existing site (for example `banding.birdlab.org`), with a sign-in page. |
| Budget | Hosting cost is a significant factor. Self-hosting in the cloud is substantially cheaper than a managed Posit Connect deployment, at the cost of more maintenance. Authentication is the main driver of the difference. |

## Decisions

### B1. Hosted Shiny app with a central database

**Status:** **CONFIRFMED**

The app runs on a server and writes to a central database. Alternatives considered:

- **Local-first (Shiny on the banding laptop, periodic sync):** rejected. iPads cannot run R, and field laptops would need installation and maintenance.
- **Offline-capable PWA with an API:** rejected as overbuilt for 98% connectivity. It would move data entry out of Shiny.

### B2. Database access

**Status:** proposed

- Use the package's DBI storage adapter with `pool` and `RPostgres`.
- Credentials come from server environment variables only.
- The reporting app connects with a read-only database role.

**OPEN:** whether the Bird Lab backend is a database the app connects to directly, or an API in front of one. If it is an API, the app would use a REST storage adapter instead of DBI.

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

**Status:** **CONFIRFMED**

- Self-hosted container on a cloud VM (Shiny Server Open Source or ShinyProxy). Cheapest, more maintenance.

Considered but rejected:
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
