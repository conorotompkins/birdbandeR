# birdbandeR (development version)

* Added the local Fledgling example app, with configurable user and SQLite persistence across app restarts (#62).

* Added `create_sqlite_schema()` to create the reference `sessions` and `records` tables (#59).
* Added `list_sessions()` to read sessions in deterministic order (#59).
* Added `reference_schema()` to declare session and record fields, types, labels, and required status (#58).
* Added `sqlite_storage()` to open SQLite storage with foreign-key enforcement (#59).
* Added `upsert_session()` for inserting or updating sessions by `session_id` (#59).
* Added `list_records()` to read records from a `session_id` (#59).
* Added `upsert_record()` for inserting or updating records by `record_id` (#59).
