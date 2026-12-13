# contract

# list_sessions(storage)
# Returns a tibble with zero or more rows.

# upsert_session(storage, session)
# Accepts a one-row tibble containing all session fields.
# Inserts a new session_id or updates the existing row.
# Returns the stored session as a one-row tibble.

list_sessions <- function(storage) {
  UseMethod("list_sessions")
}
