# Package Architecture

Status: draft. Items marked **OPEN** are undecided.

## Overview

{birdbandeR} is a toolset for building Shiny app front-ends for entering bird banding data in the field. birdbandeR is NOT a Shiny app, and it does not dictate the form of the UI. The Shiny app front-end owns the layout, pages, and navigation. {birdbandeR} exports building blocks that the host app can optionally use (Shiny modules, UI factory functions, and a storage interface). These provide standard methods for any bird banding app to interact with a backend storage system. This reduces the burden for individual banding operations to develop end-to-end data entry app + backend solutions.

Reporting and analysis are out of scope and will be handled by a separate reporting app, except for generating a summary of the session after it is complete.

The front-end is agnostic to the backend (the storage system), and is parametrized so that any banding operation can adopt it. The Bird Lab app and backend are being developed in parallel with {birdbandeR}, as the reference deployment.

```mermaid
flowchart LR
  subgraph Package[birdbandeR package]
    UI[Shiny modules + UI factory functions] --> I{{Storage interface}}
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
    APP[Bird Lab app: own layout + config] --> UI
    DBB -->|read-only role| R[Reporting app]
  end
```

### Current state

- `inst/fledgling/app.R` assembles the session, record-entry, and record-list modules into a local example app backed by SQLite.
- Fledgling reads the local user and SQLite path from launch configuration, creates the reference schema, and persists sessions and records across app restarts without external services.
- The legacy root `ui.R` and `server.R` prototype still writes Parquet files under `test_data/` and reads them with `arrow::open_dataset()` inside `reactiveFileReader()` (`R/fetch_from_storage.R`).
- The package exports the storage interface, SQLite adapter, reference schema, and Shiny modules used by Fledgling. Authentication, sync, and media are not implemented.

---

# Part 1: Package architecture

## Package constraints

| Area | Constraint |
|---|---|
| Adoption | Any bird banding operation can adopt the package and point it at its own storage. |
| Storage | Records can be stored in a variety of storage systems, not only one. |
| Configuration | Fields and validation rules are parametrized per operation (issue #33). |
| Devices | The UI must work on laptops and in tablet (iPad) browsers. |
| Concurrency | One user enters data for a given session. Real-time multi-user conflict handling is not required. |
| Connectivity | Hosted mode: occasional disconnections must not lose data. Offline mode: fully offline data entry is supported, with data synced later (P9). |

## Assumptions

Connectivity assumptions depend on the deployment mode (P9):

- **Hosted mode:** the user has an internet connection when they start a session. The app is served over the network, so without a connection it cannot be loaded.
- **Offline mode:** no internet connection is needed to run the app or enter data. A connection is needed only for installation, updates, and syncing.

## Package responsibilities

| In the package |
|---|
| Shiny UI and server modules |
| Validation from configuration |
| Storage interface and built-in storage adapters, and a sync function between adapters |
| Security and authentication for storage adapters |
| Contract tests for storage adapters |
| "fledgling", a Shiny app for testing and demonstration |

| Not in the package |
|---|
| UI layout, pages, and navigation (the host app decides) |
| App hosting and deployment |
| App authentication (each operation supplies its own) |
| Backend |
| Operation-specific schemas, roles, and infrastructure |
| Reporting |

## Decisions

### P1. Storage interface

**Status:** **CONFIRMED**

Terminology: the backend is the storage system itself (Postgres, Parquet files, and so on). A storage adapter is the set of R functions that interface with one backend. The app never reads or writes a backend directly; it calls the storage interface, and the adapter translates those calls for its backend (for example, Postgres via {DBI}).

The storage interface is a set of functions that every storage adapter implements. These include (not an exhaustive list):

- `check_schema(config)`
- `list_sessions()`
- `upsert_session(session)`
- `list_records(session_id)`
- `upsert_record(record)`

#### Contract:

- The backend schema must match the declared config (see P4). `check_schema(config)` compares the fields the config declares (core columns plus configured measurements, with types and required or optional) against the backend. It returns the list of mismatches (missing fields, wrong types), and the app calls it at startup and refuses to start if there are any. It never changes the backend.
- The config is the source of truth. Reads and writes cover exactly the fields the config declares, and an adapter needs only the config to interface with its backend. The operator builds the backend to match the config, not the other way around.
- Records and sessions are identified by UUID (see P2).
- `upsert_*` is idempotent: writing the same UUID twice results in one row.
- Reads return a tibble.
- Credentials are supplied through the storage adapter's configuration, from environment variables or the host's secret store, never stored in the package.

Implementation options for the interface: S3 generics dispatching on a storage adapter class (lightest), or S7 / R6.

Built-in storage adapters, in order:

1. **Parquet** (local path or S3, via arrow). This is the current behavior.
2. **{DBI}**, covering SQLite, DuckDB, and Postgres with one implementation using `INSERT ... ON CONFLICT DO UPDATE`.

Other systems (REST API, Google Sheets, pins, and so on) can be added by implementing the same functions.

Built-in adapters may also provide an optional helper that creates the backend structure from the config (for example `create_tables(config)` for {DBI}). It is a convenience only. An operation with its own schema, such as Bird Lab, can ignore it and rely on `check_schema()`.

A single shared contract test suite ({testthat}) runs against every storage adapter, using a config. It covers upserting twice without duplicates, listing by session, round-tripping column types, round-tripping every field the config declares, and `check_schema()` reporting a missing or mistyped field. Adopters who write their own storage adapter can run it to check their work.

Refresh: the interface should let the app trigger a refresh after its own saves. Polling (`reactiveFileReader()` today) is optional and specific to the storage adapter.

### P2. Record identity and idempotent writes

**Status:** **CONFIRMED**

- `session_id` and banding record IDs are UUIDs.
- Writes are upserts keyed on UUID, so retrying after a disconnect cannot create duplicates.
- Records carry created and updated timestamps in UTC.
- Banding records are stored one row per session + bird banding instance.

### P3. Browser cache scope

**Status:** decided in principle, implementation **OPEN** (see issue #55)

A Shiny server restart or websocket drop loses all server-side state (`reactiveValues`, `active_session`). The browser cache only needs to hold:

1. The in-progress form draft.
2. The active session ID.
3. Records submitted but not yet confirmed by the server.

This does not require a full sync engine. Candidates: shinyStorePlus, or a small custom IndexedDB queue.

The browser cache applies to hosted mode (P9). In local mode the server and browser are on the same machine, so there is no network link to drop and the cache is not needed.

The cache talks to the Shiny server, which calls the storage interface. It is independent of which backend an operation uses (and of its storage adapter).

### P4. Configurable schema versus storage

**Status:** decided in principle, details **OPEN**

The schema has two layers:

- **Core columns**, fixed by the package and present for every operation (for example `session_id`, record ID, band number, species name, created and updated timestamps). Storage adapters can rely on these existing, and the reporting app can rely on them across operations.
- **Configurable measurements**, defined per operation in the config (P6). Each operation chooses which measurements it collects, with their types and validation rules.

The package is designed around a configuration object for the measurements, not a hard-coded schema. Bird Lab is the reference customer, so the first configuration is Bird Lab's measurements. Supporting other operations' measurements beyond Bird Lab is planned for after v1.

**Contract between the config and the backend:** the contract is logical, not physical. The YAML config is the single source of truth for which fields exist and their types. The operator defines the config first, then sets up a backend whose schema matches it. Storage adapters need only the config to interface with that backend. The package does not own table definitions or migrations. It enforces the match with `check_schema(config)` (see P1), which runs at startup and fails fast on a mismatch.

Each storage adapter maps the config's declared fields to its backend and must round-trip every field (survive read/write). The mapping is derived from the config alone. Examples: a JSON column, one column per measurement, or a long-format measurements table. When the config changes (a new measurement or a new `config_version`), the operator must migrate the backend to match, and `check_schema()` reports the drift.

**Decided:**

- Core columns are fixed: `record_id`, `session_id`, `band_number`, `species_code`, `created_at`, `updated_at` (UTC), `created_by`. The config may relabel them in the UI but cannot rename, remove, or make them optional.
- Field types and their backend mapping, used by `check_schema()`:

| Config type | R / backend type |
|---|---|
| `text` | character |
| `integer` | integer |
| `numeric` | double |
| `choice` | character, validated against `choices` |
| `boolean` | logical |
| `date` | Date |
| `datetime` | POSIXct, UTC |
| `time` | character, `HH:MM` |

Multi-valued fields are out of scope for v1.

### P5. Package structure

**Status:** **CONFIRMED**

- Export Shiny modules (UI and server pairs, for example session selection, record entry, record list, session summary) that the host app places in its own layout. There is no `run_app()` entry point.
- Modules communicate through explicit arguments and return values, with no hidden shared state. They take reactives (config, storage adapter, active session) and return reactives (for example the saved record or selected session), and the host app wires them together.
- Test operation configuration file
- Storage adapters
- Contract tests for storage adapters
- Provide a thin example app named "fledgling", which is the reference layout showing how to assemble the modules into an app. The example app uses SQLite (via `{RSQLite}`) through the DBI storage adapter, so it runs locally and needs no external services. Media is enabled in the example app and uses the local folder media store. It serves as a demo for adopters and as a fixture for testing the storage interface and Shiny modules against a realistic backend.

### P6. Configuration format

**Status:** proposed

- The configuration is a YAML file, read with the `yaml` package into an R list.
- The config is validated against a JSON Schema (for example with `jsonvalidate`) when the app starts. An invalid config fails at startup with a clear message, not during a banding session.
- A top-level `config_version` field is required, to support later schema evolution.
- v1 validation rules are declarative and per-field (for example `type`, `required`, `min`, `max`, `choices`). Cross-field rules and embedded R expressions are out of scope for v1.
- The schema declares each field's type, and string codes (such as species codes) must be quoted, to avoid YAML type coercion.
- The package provides UI factory functions that read each field's definition from the YAML and return the matching Shiny input (for example text, numeric, select, date-time), with that field's validation applied. The config defines fields and, optionally, a field order or grouping hint. It does not define pages or layout; the host app arranges the inputs. App developers are not constrained to these UI inputs; they can create their own.

**Decided:**

- Supported field types are listed in P4.
- Reference data (species, nets, locations) is supplied as CSV files referenced from the config. No storage interface change, and it works offline.
- Required fields are marked per field with `required: true|false` (default `false`). It is enforced in the UI and validation. `check_schema()` checks nullability only for core columns, so a config change to `required` does not force a backend migration.

**OPEN:**

- The schema for the optional field order or grouping hint, and conditional visibility.
- The exact list of modules and each module's arguments and return values.
- How the factory functions map field types to inputs, and how the generated inputs work on iPad (touch-friendly widgets, time entry instead of free text).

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

**Status:** decided in principle, implementation **OPEN**

Banding operations may want to attach photos of captured birds and audio notes. Media is optional in two ways:

- **Per record:** a record never requires media. It is saved on its own, and media attaches to it separately, so a failed or pending media upload cannot block or lose a record.
- **As a capability:** an operation can run the package without media, and a storage adapter does not have to support it.

- **Scope:** media is part of v1, as an optional capability.
- **Attachment level:** media can attach to a record or to a session (for example, a session audio note).
- **Photo resizing:** photos are resized in the browser before upload, with the maximum dimension set in the config. Originals are not kept.

#### Media adapter functions

An adapter that supports media also implements these functions. The app checks `supports_media()` and the config before showing any media inputs:

- `supports_media()`
- `upsert_media(media)`: writes media metadata (media UUID, the record or session it attaches to, kind, content type, size, upload status).
- `write_media(media_id, file, content_type)`: the server writes a file into the media store. Used for server-side uploads and for sync.
- `read_media(media_id)`: returns the path of a local copy of the file (downloaded to a temporary file if the store is remote). Used by sync.
- `confirm_media(media_id)`: checks that the file exists in the media store and marks the metadata as uploaded.
- `list_media(parent_id)`: returns a tibble of metadata for a record or session. It never returns file bytes.
- `media_download_url(media_id)`: returns a URL for viewing a file (short-lived for remote stores, a locally served path for local stores).
- `media_upload_url(media_id, content_type)`: **optional**. Returns a short-lived URL the browser uploads to directly. Only adapters whose store supports this (for example S3) implement it. Others return `NULL`.

The app picks the upload path by capability. If the adapter provides an upload URL, the browser uploads directly (hosted mode, P8). Otherwise the file goes through the Shiny server and `write_media()`. This is fine in offline mode, because the browser and server are on the same machine.

The object key for a file is derived from its media UUID, so repeating an upload overwrites the same object and cannot create duplicates. The same UUID is used in the local and central stores. Adapters with no media store return `FALSE` from `supports_media()`.

Design consequences:

- Media is stored apart from the record, linked by the record's UUID, not as columns in the record row. Media items have their own UUIDs, and uploads are idempotent like record writes (P2).
- Media functions are an optional extension of the storage interface (for example `upsert_media()`, `get_media()`, `list_media(record_id)`). An adapter declares whether it supports media. Media bytes do not pass through the tibble-based read functions.
- The config (P6) has an optional media section that enables media and declares limits (file size, count per record, allowed formats). `check_schema()` checks media storage only when media is enabled.
- A backend may keep records and media in different systems, for example records in Postgres and files in object storage. The storage adapter is responsible for combining them.
- The browser cache (P3) can treat queued media as best-effort, while records stay strict. The UI must show the upload status of each item, so a bander never believes unsent media is saved.

#### Browser cache and media

When media is enabled (P8), the browser cache also holds queued media files and uploads them directly to storage:

- Each queued item stores the file, its media UUID, and a status: queued, uploading, uploaded, or failed.
- To upload, the browser asks the server for a fresh upload URL (`media_upload_url()`), because URLs are short-lived and may expire between attempts. It uploads to that URL, then asks the server to call `confirm_media()`.
- A failed attempt is retried with increasing delays, requesting a new URL each time. Retries are safe because the object key comes from the media UUID.
- Media is best-effort. A record is saved and never waits for its media. After repeated failures, or if the browser evicts the stored file, the item is marked failed and the bander is told, so unsent media is never presented as saved.
- The UI shows the status of each item.
- Media files are large, so they are removed from the browser as soon as the upload is confirmed. Browser storage limits on iPad (see P8) are a risk for queued files.

Decisions:

**OPEN:**

- Not every storage adapter can issue upload URLs. Media in v1 is supported by two kinds of media store: the local folder store, where files go through the Shiny server (used by the fledgling example app, P5), and object-storage-style stores (S3 or compatible), where the browser uploads directly. The storage interface functions are in P1 and the upload retry design is in P3.
- How the S3-compatible media adapter is tested in CI (for example MinIO). The local folder media store covers the media contract tests without any service (P9).
- How the browser handles iPad storage limits and eviction for queued files.
- Size and format limits, other than photo dimensions.
- Audio recording in the browser (MediaRecorder) and the differing formats on iPad and desktop.

### P9. Deployment modes and sync

**Status:** proposed

The package supports two deployment modes with the same Shiny modules, config, and storage interface:

| | Hosted mode | Offline mode |
|---|---|---|
| Where the app runs | A server, used from a browser | On the bander's laptop |
| Backend | Central storage (for example Postgres) | Local storage (for example SQLite) |
| Internet needed | At session start, and to keep working | Only for installation, updates, and syncing |
| Devices | Laptops and iPad browsers | Laptops only |
| Browser cache (P3) | Used | Not needed |

Offline mode is for operations in remote areas without an internet connection.

**Sync** The package provides a sync function that copies sessions and records from one storage adapter to another, typically from a local adapter to the central one. It uses the idempotent upserts keyed on UUID (P1, P2), so running it twice, or after a partial failure, creates no duplicates. UUIDs are generated on each device, so sessions from different laptops cannot collide. Sync is one-way (push). The function reports what was copied and what failed.

**Media in sync** After sessions and records, sync copies media:

1. Copy media metadata with `upsert_media()`.
2. For each item the target does not yet have as uploaded, call `read_media()` on the source, `write_media()` on the target, then `confirm_media()` on the target.

Media failures are reported per item and never fail the record sync. Because the target's upload status decides what to copy, an interrupted sync resumes where it left off, and the object key from the media UUID makes repeats harmless. Sync never deletes local files. The bander removes them after checking that everything is confirmed.

**Local mode requirements:**

- All front-end assets, the config file, and reference data are available locally, with no run-time fetching from the internet.
- The local adapter creates its tables from the config on first run (the optional `create_tables(config)` helper in P1).
- Media works offline through a local folder media store. The local storage adapter keeps media metadata in its database and the files in a folder named by media UUID. It implements `write_media()`, `read_media()`, `confirm_media()`, `list_media()`, and `media_download_url()`, but not `media_upload_url()`, so files go through the Shiny server. Without a local media store, media is disabled in local mode.
- The current user is set locally (in the config or prompted at launch), since there is no login.
- Timestamps come from the laptop clock.

**Decided:** `sync_storage(from, to, config, media = TRUE)` returns a tibble reporting copied and failed items. In v1 it runs from the R console only. An in-app sync module is deferred.
