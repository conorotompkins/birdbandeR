#' Create a SQLite storage adapter
#'
#' Opens a SQLite database connection and enables foreign-key enforcement.
#'
#' @param path Path to the SQLite database file.
#'
#' @return A SQLite storage adapter. Close its connection with
#'   `DBI::dbDisconnect(storage$con)` when finished.
#' @export
sqlite_storage <- function(path) {
  con <- DBI::dbConnect(RSQLite::SQLite(), dbname = path)
  DBI::dbExecute(con, "PRAGMA foreign_keys = ON")
  structure(
    list(con = con),
    class = "sqlite_storage"
  )
}

#' Create the reference SQLite tables
#'
#' Creates the `sessions` and `records` tables if they do not already exist.
#'
#' @inheritParams upsert_session
#'
#' @return The storage adapter, invisibly.
#' @export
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

    foreign_key <- if (table_name == "records") {
      ", FOREIGN KEY (session_id) REFERENCES sessions(session_id)"
    } else {
      ""
    }

    sql <- paste0(
      "CREATE TABLE IF NOT EXISTS ",
      DBI::dbQuoteIdentifier(con, table_name),
      " (",
      column_sql,
      foreign_key,
      ")"
    )

    DBI::dbExecute(con, sql)
  }

  create_table(con, "sessions", schema$session)
  create_table(con, "records", schema$record)

  invisible(storage)
}

#' @exportS3Method
check_schema.sqlite_storage <- function(storage, config = reference_schema()) {
  empty_mismatches <- tibble::tibble(
    table = character(),
    field = character(),
    problem = character(),
    expected = character(),
    actual = character()
  )

  tables <- list(
    sessions = config$session,
    records = config$record
  )
  existing_tables <- DBI::dbListTables(storage$con)

  purrr::imap_dfr(tables, function(fields, table_name) {
    if (!table_name %in% existing_tables) {
      return(tibble::tibble(
        table = table_name,
        field = NA_character_,
        problem = "missing_table",
        expected = "present",
        actual = "missing"
      ))
    }

    table_info <- DBI::dbGetQuery(
      storage$con,
      paste0(
        "PRAGMA table_info(",
        DBI::dbQuoteIdentifier(storage$con, table_name),
        ")"
      )
    )
    actual_types <- stats::setNames(table_info$type, table_info$name)

    purrr::pmap_dfr(
      list(field = fields$field, expected_type = fields$sqlite_type),
      function(field, expected_type) {
        if (!field %in% names(actual_types)) {
          return(tibble::tibble(
            table = table_name,
            field = field,
            problem = "missing_field",
            expected = "present",
            actual = "missing"
          ))
        }

        actual_type <- unname(actual_types[[field]])
        if (identical(toupper(actual_type), toupper(expected_type))) {
          return(empty_mismatches)
        }

        tibble::tibble(
          table = table_name,
          field = field,
          problem = "type_mismatch",
          expected = expected_type,
          actual = actual_type
        )
      }
    )
  })
}

#' @exportS3Method
list_sessions.sqlite_storage <- function(storage) {
  sql <- "SELECT session_id, session_name, location, bander, session_notes,
       start_at, end_at, created_at, updated_at, created_by
FROM sessions
ORDER BY created_at, session_id"

  result <- DBI::dbGetQuery(storage$con, sql) |>
    tibble::as_tibble()

  timestamp_cols <- reference_schema()$session |>
    dplyr::filter(.data$r_type == "POSIXct") |>
    dplyr::pull(.data$field)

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

#' @exportS3Method
upsert_session.sqlite_storage <- function(storage, session) {
  if (!"session_id" %in% names(session)) {
    session$session_id <- uuid::UUIDgenerate()
  }

  now <- Sys.time()

  if (!"end_at" %in% names(session)) {
    session$end_at <- as.POSIXct(NA_character_, tz = "UTC")
  }

  if (!"created_at" %in% names(session)) {
    session$created_at <- now
  }

  if (!"updated_at" %in% names(session)) {
    session$updated_at <- now
  }

  timestamp_cols <- reference_schema()$session |>
    dplyr::filter(.data$r_type == "POSIXct") |>
    dplyr::pull(.data$field)

  session <- session |>
    dplyr::select(dplyr::all_of(reference_schema()$session$field)) |>
    dplyr::mutate(dplyr::across(
      dplyr::all_of(timestamp_cols),
      \(x) format(x, "%Y-%m-%dT%H:%M:%OSZ", tz = "UTC")
    ))

  # excluded.* means "the value from the attempted insert"
  sql <- "
    INSERT INTO sessions (
      session_id,
      session_name,
      location,
      bander,
      session_notes,
      start_at,
      end_at,
      created_at,
      updated_at,
      created_by
    )
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(session_id) DO UPDATE SET
      session_name = excluded.session_name,
      location = excluded.location,
      bander = excluded.bander,
      session_notes = excluded.session_notes,
      start_at = excluded.start_at,
      end_at = excluded.end_at,
      updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
  "

  DBI::dbExecute(
    storage$con,
    sql,
    params = unname(as.list(session))
  )

  list_sessions(storage) |>
    dplyr::filter(.data$session_id == session$session_id)
}

#' @exportS3Method
list_records.sqlite_storage <- function(storage, session_id) {
  sql <- "
    SELECT
      record_id,
      session_id,
      net_id,
      captured_at,
      retriever,
      band_number,
      species_code,
      wing_chord,
      tarsus,
      weight,
      notes,
      created_at,
      updated_at,
      created_by
    FROM records
    WHERE session_id = ?
    ORDER BY created_at, record_id
  "

  result <- DBI::dbGetQuery(
    storage$con,
    sql,
    params = list(session_id)
  ) |>
    tibble::as_tibble()

  timestamp_cols <- reference_schema()$record |>
    dplyr::filter(.data$r_type == "POSIXct") |>
    dplyr::pull(.data$field)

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

#' @exportS3Method
upsert_record.sqlite_storage <- function(storage, record) {
  if (!"record_id" %in% names(record)) {
    record$record_id <- uuid::UUIDgenerate()
  }

  now <- Sys.time()

  if (!"created_at" %in% names(record)) {
    record$created_at <- now
  }

  if (!"updated_at" %in% names(record)) {
    record$updated_at <- now
  }
  timestamp_cols <- reference_schema()$record |>
    dplyr::filter(.data$r_type == "POSIXct") |>
    dplyr::pull(.data$field)

  record <- record |>
    dplyr::select(dplyr::all_of(reference_schema()$record$field)) |>
    dplyr::mutate(dplyr::across(
      dplyr::all_of(timestamp_cols),
      \(x) format(x, "%Y-%m-%dT%H:%M:%OSZ", tz = "UTC")
    ))

  # emit error if function tries to update immutable fields
  existing <- DBI::dbGetQuery(
    storage$con,
    "
    SELECT session_id, created_at, created_by
    FROM records
    WHERE record_id = ?
    ",
    params = list(record$record_id)
  )

  immutable_fields <- c("session_id", "created_at", "created_by")

  if (nrow(existing) == 1L) {
    fields_match <- purrr::map_lgl(
      immutable_fields,
      \(field) identical(existing[[field]], record[[field]])
    )

    if (!all(fields_match)) {
      changed_fields <- immutable_fields[!fields_match]
      rlang::abort(paste0(
        "Cannot update immutable record fields: ",
        paste(changed_fields, collapse = ", ")
      ))
    }
  }

  # excluded.* means "the value from the attempted insert"
  sql <- "
    INSERT INTO records (
      record_id,
      session_id,
      net_id,
      captured_at,
      retriever,
      band_number,
      species_code,
      wing_chord,
      tarsus,
      weight,
      notes,
      created_at,
      updated_at,
      created_by
    )
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(record_id) DO UPDATE SET
      net_id = excluded.net_id,
      captured_at = excluded.captured_at,
      retriever = excluded.retriever,
      band_number = excluded.band_number,
      species_code = excluded.species_code,
      wing_chord = excluded.wing_chord,
      tarsus = excluded.tarsus,
      weight = excluded.weight,
      notes = excluded.notes,
      updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
  "

  DBI::dbExecute(
    storage$con,
    sql,
    params = unname(as.list(record))
  )

  list_records(storage, session_id = record$session_id) |>
    dplyr::filter(.data$record_id == record$record_id)
}
