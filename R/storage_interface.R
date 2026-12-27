# contract

# list_sessions(storage)
# Returns a tibble with zero or more rows.

# upsert_session(storage, session)
# Accepts a one-row tibble containing session fields.
# Inserts a new session_id or updates the existing row.
# Returns the stored session as a one-row tibble.

#' List banding sessions
#'
#' Returns all stored sessions in deterministic order by creation time and
#' session ID.
#'
#' @param storage A storage adapter.
#'
#' @return A tibble with zero or more sessions.
#' @export
list_sessions <- function(storage) {
  UseMethod("list_sessions")
}

#' Insert or update a banding session
#'
#' Inserts a new session or updates the session with the same `session_id`. `session_id`, `created_at`, and `updated_at` are generated when omitted. `created_at` and `created_by` are preserved when updating an existing session.
#'
#' @param storage A storage adapter.
#' @param session A one-row tibble containing session fields.
#'
#' @return A one-row tibble containing the stored session.
#' @export
upsert_session <- function(storage, session) {
  UseMethod("upsert_session")
}

#' List banding records from a session
#'
#' @param storage A storage adapter.
#' @param session_id The ID of the banding session.
#'
#' @returns A tibble containing the banding records for the specified session.
#'
#' @export
list_records <- function(storage, session_id) {
  UseMethod("list_records")
}

#' Insert or update a banding record
#'
#' Inserts a new record or updates the record with the same `record_id`. `record_id`, `created_at`, and `updated_at` are generated when omitted. `session_id`, `created_at`, and `created_by` are immutable.
#'
#' @param storage A storage adapter.
#' @param record A one-row tibble containing record fields.
#'
#' @return A one-row tibble containing the stored record.
#' @export
upsert_record <- function(storage, record) {
  UseMethod("upsert_record")
}
