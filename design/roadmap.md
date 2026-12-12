# birdbandeR roadmap

Status: proposed

This is a forward-looking release plan, not an assessment of the current implementation. Each release builds on the previous one and must leave Fledgling usable. Version numbers advance by 0.1.0; patch releases contain fixes only.

## Release principles

- Fledgling is the reference app used to demonstrate and test the package. The host app owns its layout, pages, and navigation.
- v0.1.0 is the smallest useful local app: Fledgling runs against SQLite and saves banding data without media or external services.
- v1.0.0 supports the complete no-media Fledgling workflow with local SQLite and hosted Postgres, including offline-to-central sync and recovery from hosted disconnections.
- Media is not supported before v1.5.0. v1.1.0 through v1.4.0 develop it behind an experimental, disabled-by-default flag.
- v1 uses the Fledgling reference operation. v2 removes operation-specific assumptions so another operation can adopt the package through configuration and reference data without changing package code.
- Storage adapters never modify an existing backend to make it match the configuration. Optional table-creation helpers are for new backends; operators own migrations.
- Records are identified by UUID, writes are idempotent, timestamps use UTC, and retries must not create duplicates.
- App authentication, hosting, backend provisioning, reporting, and analysis remain outside the package. The package provides clear integration points and deployment examples.

## Milestones

| Release | Outcome |
|---|---|
| v0.1.0 | Minimal local Fledgling app with SQLite; no media |
| v0.2.0 | Reliable local session and record lifecycle |
| v0.3.0 | New-capture and recapture workflows |
| v0.4.0 | Reference configuration, generated inputs, and validation |
| v0.5.0 | Complete local field workflow |
| v0.6.0 | Resumable offline sync |
| v0.7.0 | Postgres storage support |
| v0.8.0 | Hosted disconnection recovery |
| v0.9.0 | v1 release candidate |
| v1.0.0 | Complete no-media Fledgling release for SQLite and Postgres |
| v1.1.0–v1.4.0 | Experimental media capabilities |
| v1.5.0 | Supported local and hosted media |
| v1.6.0–v1.9.0 | Generalize operation configuration and prove adoption |
| v2.0.0 | Fully parametrized release |

## Common release gate

Every release includes tests, documentation, and upgrade notes for its new scope. Storage changes pass the shared adapter contract tests on every supported backend. UI changes pass module and Fledgling end-to-end tests, plus the manual laptop and iPad checklist where applicable. A release is not done if it regresses an earlier workflow or can duplicate or silently lose saved data.

# v0: Local first, then hosted Postgres

## v0.1.0 — Minimal local Fledgling

**Goal:** Run the smallest useful Fledgling workflow on one laptop with a local SQLite file.

- Assemble a thin Fledgling app from initial session and record-entry modules.
- Use a fixed reference definition for core fields and the minimum measurement set. Do not attempt general operation configuration.
- Add a DBI storage interface and SQLite adapter. A helper creates a new local schema on first run.
- Create a session, enter a new banding record, save it, and list saved records.
- Generate session and record UUIDs and created/updated UTC timestamps. Make saves idempotent by UUID.
- Set the local user through configuration or at launch; do not add login.

**Done when:** A user can launch Fledgling without external services or runtime network access, save a session and record, restart the app, and read the same data back. Media, recaptures, net management, sync, and Postgres are out of scope.

## v0.2.0 — Reliable local sessions and records

**Goal:** Make the local workflow durable enough for repeated data entry.

- Support opening, resuming, editing, and ending a session.
- List records within the active session and reopen a record for correction.
- Add `check_schema(config)` with clear startup errors for missing or mistyped fields; never alter the backend during checks.
- Establish the shared storage contract test suite: UUID upserts, listing by session, declared-field and type round-trips, and schema mismatch reporting.
- Refresh module state after saves without backend-specific polling requirements.
- Return actionable save and validation errors rather than losing form contents.

**Done when:** A user can interrupt and resume a local session, correct a record without creating a duplicate, and receive a clear error when the SQLite schema does not match the reference definition.

## v0.3.0 — Banding and recapture workflow

**Goal:** Support the central new-capture and recapture decisions made while banding.

- Add band-string sequencing, including rollover and prevention of duplicate band issuance within the operation's data.
- Fork record entry into new-capture and recapture paths based on the band number.
- Look up prior captures and show the relevant band history when entering a recapture.
- Support the reference measurement fields for both paths while keeping one record per bird banding instance.
- Test sequence boundaries, repeated submissions, unknown bands, and recaptures across sessions.

**Done when:** A user can issue the next band, enter a new capture, then enter a later recapture of that bird without duplicate band numbers or records.

## v0.4.0 — Reference configuration and validation

**Goal:** Drive the fixed Fledgling reference operation from validated configuration instead of scattered field logic.

- Read a versioned YAML configuration and validate it against a JSON Schema at startup.
- Represent core columns and configurable measurements with the supported text, integer, numeric, choice, boolean, date, datetime, and time types.
- Generate Shiny inputs from field definitions while leaving page layout to Fledgling.
- Apply declarative `required`, `min`, `max`, and `choices` rules during entry and before storage writes.
- Load species, locations, nets, and personnel reference data from configured local CSV files.
- Check that storage round-trips every configured field and fails clearly on configuration or schema drift.

**Done when:** Changing a label, field order, choice list, or validation rule in the reference configuration changes Fledgling without module edits. Arbitrary operations, cross-field rules, and conditional visibility remain out of scope.

## v0.5.0 — Complete local field workflow

**Goal:** Cover the full no-media field-day sequence in local mode.

- Add session setup using configured location and personnel data.
- Add the Net Manager workflow for marking configured nets deployed and updating their state during a session.
- Complete session closeout and generate the session/daily summary.
- Keep all app assets, configuration, and reference data local; local data entry makes no runtime network requests.
- Add an end-to-end test covering session creation, net updates, new captures, recaptures, validation, corrections, closeout, and summary.

**Done when:** A bander can complete a representative field day in Fledgling using only a laptop and SQLite, then reopen the saved data after restarting.

## v0.6.0 — Offline sync

**Goal:** Copy local field data to another storage adapter safely.

- Provide console-run `sync_storage(from, to, config, media = FALSE)` for one-way session and record push.
- Resume interrupted runs and make repeated runs harmless through UUID upserts.
- Return a tibble reporting copied and failed items.
- Preserve source data; sync never deletes local sessions or records.
- Test SQLite-to-SQLite sync, duplicate runs, partial failures, and sessions originating on different devices.

**Done when:** Two runs of the same sync produce one copy of every session and record at the target, and an interrupted run can finish without manual cleanup.

## v0.7.0 — Postgres storage

**Goal:** Run the complete no-media Fledgling workflow against Postgres through the same storage interface.

- Extend the DBI adapter for Postgres with RPostgres and connection pooling.
- Supply credentials through environment variables or the host's secret store.
- Support SQLite/Postgres selection through adapter configuration without changing Fledgling modules.
- Handle Postgres SQL types, nulls, identifiers, upserts, connection cleanup, and errors explicitly.
- Run the shared storage contract tests against real Postgres in CI as well as SQLite.
- Keep operator-owned schema migration separate from startup schema checks.

**Done when:** The same Fledgling acceptance workflow passes against fresh SQLite and Postgres backends, including save, reload, correction, recapture, closeout, and summary.

## v0.8.0 — Hosted disconnection recovery

**Goal:** Prevent brief hosted connection failures from losing in-progress work.

- Cache the active session ID, current form draft, and submitted records not yet confirmed by the server in browser storage.
- Restore the active session and draft after a websocket drop, browser reload, or Shiny server restart.
- Retry unconfirmed saves with idempotent UUID writes and clear pending/saved/failed states.
- Keep browser storage independent of SQLite and Postgres; local mode does not require it.
- Use a failure-injecting adapter to test dropped saves, retries, expired server state, and duplicate submission attempts.

**Done when:** A hosted user can recover an interrupted session and pending records without re-entering the form or creating duplicates. Unconfirmed work is never shown as saved.

## v0.9.0 — v1 release candidate

**Goal:** Harden and document the complete no-media SQLite/Postgres product.

- Support SQLite-to-Postgres sync for sessions and records with resumable reporting.
- Provide a reproducible Fledgling-with-Postgres deployment example, including connection pooling, secrets, startup checks, and shutdown behavior.
- Document operator responsibilities for provisioning, least-privilege database roles, schema changes, backup/restore, and monitoring.
- Document the host authentication boundary; do not add a package-specific login system.
- Run full storage, module, sync, failure-recovery, and Fledgling end-to-end suites. Complete the manual laptop and iPad checklist.
- Resolve release-blocking defects and freeze the intended v1 module, configuration, and storage contracts.

**Done when:** A clean deployment can run Fledgling with Postgres, recover from tested interruptions, accept synced local data, and pass the complete no-media release checklist.

## v1.0.0 — Complete no-media Fledgling

**Goal:** Release stable support for Fledgling in local and hosted modes.

- Support the full field workflow on local SQLite and hosted Postgres: session setup, nets, new captures, recaptures, validation, corrections, closeout, and summary.
- Support offline field entry and one-way console sync to central storage.
- Support hosted draft and unconfirmed-record recovery without duplicates.
- Ship the reference configuration, adapter contract tests, module documentation, deployment example, and operator guide.
- Make no media claims; media inputs and requirements remain absent.

**Done when:** All v0.9.0 acceptance checks pass on the release artifacts and the public no-media contracts are ready for semantic-versioning guarantees.

# v1.1–v1.5: Optional media

Media remains experimental and disabled by default until v1.5.0. Records always save independently of media. A failed or pending upload must never block, duplicate, or discard a banding record.

## v1.1.0 — Media contract and local photos

**Goal:** Establish the optional media extension with local record photos.

- Add media UUIDs and metadata linking an item to a record or session, including kind, content type, size, and upload status.
- Add `supports_media()`, metadata upserts, file write/read, confirmation, listing, and download functions to capable adapters.
- Implement a local folder store with metadata in SQLite and object names derived from media UUIDs.
- Attach photos to records through the Shiny server, with configured file size, count, format, and resized-dimension limits.
- Keep the capability optional; adapters without media return `supports_media() = FALSE` and hide media inputs.

**Done when:** Local photo metadata and bytes survive reload, repeated uploads do not duplicate items, and record saves still succeed when photo writes fail.

## v1.2.0 — Audio and session attachments

**Goal:** Cover the planned local media types and attachment levels.

- Attach photos or audio to either a record or a session.
- Add browser audio recording and file upload paths, accounting for desktop and iPad format differences.
- Resize photos in the browser before upload; do not retain originals.
- Show per-item queued, uploading, uploaded, and failed states.
- Extend media contract, module, and end-to-end tests for audio, session attachments, limits, and unsupported adapters.

**Done when:** The local experimental app can save a session, add record photos and session audio, reload them, and clearly identify any item that was not stored.

## v1.3.0 — Hosted object storage

**Goal:** Support media with Postgres records and S3-compatible object storage.

- Combine Postgres metadata with an object-storage file store behind the same media interface.
- Add short-lived upload and download URLs where the adapter supports them.
- Upload directly from the browser when possible; retain the Shiny-server path for stores without upload URLs.
- Confirm object existence before marking metadata uploaded and derive object keys from media UUIDs.
- Test against an S3-compatible service in CI, including expired URLs, retries, and overwrite-by-UUID behavior.

**Done when:** Hosted Fledgling can attach and retrieve experimental media without passing file bytes through record tibbles or treating an unconfirmed object as uploaded.

## v1.4.0 — Media recovery and sync

**Goal:** Make optional media resilient without weakening record guarantees.

- Queue hosted media in browser storage, refresh expired upload URLs, and retry with increasing delays.
- Remove browser files after confirmation; mark evicted or repeatedly failing files as failed with a visible explanation.
- Extend `sync_storage()` to copy metadata and then files, resuming from target upload status.
- Report media failures per item and complete record sync even when media fails.
- Never delete source media during sync; document operator-confirmed cleanup.
- Test interrupted uploads and sync, browser eviction, repeated runs, and per-item failure isolation.

**Done when:** Interrupted media work can resume without duplicates, record sync succeeds independently, and no pending or failed item is presented as saved.

## v1.5.0 — Supported media

**Goal:** Promote the complete optional media capability to a stable release.

- Support record and session photos and audio in local SQLite/folder and hosted Postgres/S3-compatible deployments.
- Enable media only when both configuration and adapter capability allow it.
- Stabilize media configuration, adapter contracts, status reporting, browser recovery, and sync behavior.
- Complete desktop end-to-end tests and the manual iPad camera, microphone, upload, and browser-storage checklist.
- Document limits, storage requirements, privacy considerations, backup expectations, failure recovery, and cleanup.

**Done when:** Media is optional per record and per deployment, all media contract and recovery tests pass, and existing no-media deployments require no media store or workflow changes.

# v1.6–v2.0: Fully parametrized operations

“Fully parametrized” means an operation can define its identity, reference data, measurement fields, input presentation, validation, storage mapping, and media limits through versioned configuration. The package's core identifiers and timestamps remain fixed. Host apps still own layout and navigation; configuration does not embed arbitrary R code.

## v1.6.0 — Operation configuration model

**Goal:** Remove Fledgling-specific assumptions from operation setup.

- Generalize versioned configuration for organization identity, locations, personnel, nets, species references, local user selection, and storage choices.
- Validate configured CSV schemas and report missing references before field work begins.
- Support configuration versions and explicit operator migration steps for backend-affecting changes.
- Separate operation-independent package rules from Fledgling's reference configuration.
- Test that Fledgling remains unchanged when represented as one instance of the generalized model.

**Done when:** A second fixture operation can run session setup and reference-data workflows from its own YAML/CSV files without Fledgling-specific code branches.

## v1.7.0 — Configurable measurements and generated inputs

**Goal:** Let each operation define its own measurement schema and form presentation.

- Support operation-selected fields using every declared core field type, with labels, help text, order, and grouping hints.
- Generate touch-friendly inputs for each type and preserve the host app's control over page layout.
- Derive storage reads, writes, and schema checks entirely from the selected configuration.
- Round-trip optional and required custom fields, including nulls, on SQLite and Postgres.
- Verify that changing measurement configuration produces actionable schema drift rather than silent data loss.

**Done when:** Two fixture operations with different measurement sets can complete and reload records on both supported databases using the same package code.

## v1.8.0 — Operation-specific validation

**Goal:** Support validation and input behavior beyond the reference operation's rules.

- Generalize required, range, choice, and format validation across all configurable fields.
- Add a declarative cross-field rule format and conditional input visibility; do not execute embedded R expressions.
- Apply the same rules in generated inputs and server-side write validation.
- Keep validation configuration versioned and produce field-specific, actionable errors.
- Test invalid configurations, conflicting rules, hidden required fields, and backend write rejection.

**Done when:** Fixture operations can express their supported validation and conditional-entry behavior without custom module code, and invalid records cannot bypass rules through direct storage calls.

## v1.9.0 — v2 adoption release candidate

**Goal:** Prove that another banding operation can adopt the complete package through configuration.

- Run at least two materially different operation configurations through local, hosted, sync, and optional-media acceptance workflows.
- Test every generated input on laptop and iPad browsers, including validation and conditional behavior.
- Finalize the custom storage adapter contract kit and adoption guide.
- Document configuration migration, backend migration, compatibility, security, and upgrade paths from the v1 reference configuration.
- Remove remaining operation-specific assumptions and freeze v2 public contracts.

**Done when:** A new fixture operation needs only its host layout, YAML/CSV configuration, compatible backend, and deployment settings—no package source changes—to complete the supported workflows.

## v2.0.0 — Fully parametrized release

**Goal:** Release stable, operation-independent bird banding building blocks.

- Support operation-defined reference data, measurement schemas, generated inputs, validation, conditional visibility, storage mappings, and optional media limits.
- Preserve fixed core columns and the backend-independent storage and media contracts.
- Support SQLite, Postgres, local media folders, and S3-compatible media stores through the documented adapters.
- Provide reference configurations, contract tests, migration tooling guidance, and end-to-end adoption examples.
- Maintain explicit boundaries: host apps own layout and authentication, operators own backends and migrations, and reporting remains separate.

**Done when:** The v1.9.0 multi-operation acceptance matrix passes on the release artifacts, and Fledgling runs solely as a reference configuration with no privileged operation-specific behavior.
