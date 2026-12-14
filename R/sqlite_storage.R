sqlite_storage <- function(path) {
  con <- DBI::dbConnect(RSQLite::SQLite(), dbname = path)
  DBI::dbExecute(con, "PRAGMA foreign_keys = ON")
  structure(
    list(con = con),
    class = "sqlite_storage"
  )
}

create_sqlite_schema <- function(storage) {
  schema <- reference_schema()
  con <- storage$con

  create_table <- function(con, table_name, fields) {
    primary_key <- switch(
      table_name,
      sessions = "session_id",
      records = "record_id",
      stop("Unknown table: ", table_name)
    )

    columns <- paste(
      DBI::dbQuoteIdentifier(con, fields$field),
      fields$sqlite_type,
      ifelse(fields$required, "NOT NULL", ""),
      ifelse(fields$field == primary_key, "PRIMARY KEY", "")
    )

    column_sql <- paste(columns, collapse = ", ")

    sql <- paste0(
      "CREATE TABLE IF NOT EXISTS ",
      DBI::dbQuoteIdentifier(con, table_name),
      " (",
      column_sql,
      ")"
    )
    DBI::dbExecute(con, sql)
  }

  create_table(con, "sessions", schema$session)
  create_table(con, "records", schema$record)

  invisible(storage)
}

list_sessions.sqlite_storage <- function(storage) {
  sql <- "SELECT session_id, session_name, location, bander, session_notes,
       start_at, created_at, updated_at, created_by
FROM sessions
ORDER BY created_at, session_id"

  result <- DBI::dbGetQuery(storage$con, sql) |>
    tibble::as_tibble()

  timestamp_cols <- reference_schema()$session |>
    dplyr::filter(r_type == "POSIXct") |>
    dplyr::pull(field)

  convert_timestamp <- function(x) {
    as.POSIXct(
      x,
      format = "%Y-%m-%dT%H:%M:%OSZ",
      tz = "UTC"
    )
  }

  result |>
    dplyr::mutate(dplyr::across(
      dplyr::all_of(timestamp_cols),
      convert_timestamp
    ))
}
