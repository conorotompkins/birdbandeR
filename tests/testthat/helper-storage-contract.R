test_storage_contract <- function(fresh_adapter, cleanup, schema) {
  expect_declared_fields <- function(result, fields) {
    expect_s3_class(result, "tbl_df")
    expect_identical(names(result), fields$field)

    actual_types <- purrr::map_chr(result, \(column) class(column)[[1]])
    expected_types <- fields$r_type |>
      dplyr::recode(double = "numeric") |>
      rlang::set_names(fields$field)

    expect_identical(actual_types, expected_types)

    timestamp_fields <- fields |>
      dplyr::filter(.data$r_type == "POSIXct") |>
      dplyr::pull(.data$field)

    purrr::walk(timestamp_fields, \(field) {
      expect_identical(attr(result[[field]], "tzone"), "UTC")
    })
  }

  new_session <- function(session_id = "session-1") {
    tibble::tibble(
      session_id = session_id,
      session_name = "Morning banding",
      location = "Test site",
      bander = "Test bander",
      session_notes = "Test session notes",
      start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
      end_at = as.POSIXct("2024-01-01 09:00:00", tz = "UTC"),
      created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
      updated_at = created_at,
      created_by = "tester"
    )
  }

  new_record <- function(record_id = "record-1", session_id = "session-1") {
    tibble::tibble(
      record_id = record_id,
      session_id = session_id,
      net_id = "A",
      captured_at = as.POSIXct("2024-01-01 08:05:00", tz = "UTC"),
      retriever = "Test retriever",
      band_number = "1234-56789",
      species_code = "BCCH",
      wing_chord = 67.5,
      tarsus = 18.2,
      weight = 10.1,
      notes = "Test record notes",
      created_at = as.POSIXct("2024-01-01 08:06:00", tz = "UTC"),
      updated_at = created_at,
      created_by = "tester"
    )
  }

  test_that("empty reads have declared columns and R types", {
    storage <- fresh_adapter()
    on.exit(cleanup(storage), add = TRUE)

    sessions <- list_sessions(storage)
    records <- list_records(storage, "session-without-records")

    expect_identical(nrow(sessions), 0L)
    expect_declared_fields(sessions, schema$session)
    expect_identical(nrow(records), 0L)
    expect_declared_fields(records, schema$record)
  })

  test_that("upserts round-trip every declared field", {
    storage <- fresh_adapter()
    on.exit(cleanup(storage), add = TRUE)

    session <- new_session()
    stored_session <- upsert_session(storage, session)

    expect_identical(stored_session, session)
    expect_identical(list_sessions(storage), session)
    expect_declared_fields(stored_session, schema$session)

    record <- new_record(session_id = stored_session$session_id)
    stored_record <- upsert_record(storage, record)

    expect_identical(stored_record, record)
    expect_identical(list_records(storage, session$session_id), record)
    expect_declared_fields(stored_record, schema$record)
  })

  test_that("optional NA values survive write/read round trips", {
    storage <- fresh_adapter()
    on.exit(cleanup(storage), add = TRUE)

    session <- new_session() |>
      dplyr::mutate(
        session_notes = NA_character_,
        end_at = as.POSIXct(NA_character_, tz = "UTC")
      )
    stored_session <- upsert_session(storage, session)

    record <- new_record(session_id = stored_session$session_id) |>
      dplyr::mutate(
        wing_chord = NA_real_,
        tarsus = NA_real_,
        weight = NA_real_,
        notes = NA_character_
      )
    stored_record <- upsert_record(storage, record)

    expect_identical(stored_session, session)
    expect_identical(list_sessions(storage), session)
    expect_identical(stored_record, record)
    expect_identical(list_records(storage, session$session_id), record)
  })

  test_that("upserts generate UUIDs and UTC timestamps", {
    storage <- fresh_adapter()
    on.exit(cleanup(storage), add = TRUE)

    session <- new_session() |>
      dplyr::select(-session_id, -end_at, -created_at, -updated_at)
    stored_session <- upsert_session(storage, session)

    record <- new_record(session_id = stored_session$session_id) |>
      dplyr::select(-record_id, -created_at, -updated_at)
    stored_record <- upsert_record(storage, record)

    uuid_pattern <- "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"

    expect_match(stored_session$session_id, uuid_pattern)
    expect_match(stored_record$record_id, uuid_pattern)
    expect_identical(
      stored_session$end_at,
      as.POSIXct(NA_character_, tz = "UTC")
    )

    purrr::walk(
      list(
        stored_session$created_at,
        stored_session$updated_at,
        stored_record$created_at,
        stored_record$updated_at
      ),
      \(timestamp) {
        expect_s3_class(timestamp, "POSIXct")
        expect_false(anyNA(timestamp))
        expect_identical(attr(timestamp, "tzone"), "UTC")
      }
    )
  })

  test_that("session corrections preserve identity and advance updated_at", {
    storage <- fresh_adapter()
    on.exit(cleanup(storage), add = TRUE)

    stored_session <- upsert_session(storage, new_session())
    correction <- stored_session |>
      dplyr::mutate(
        session_name = "Corrected session",
        end_at = as.POSIXct("2024-01-01 10:00:00", tz = "UTC"),
        created_at = as.POSIXct("2025-01-01 00:00:00", tz = "UTC"),
        created_by = "someone-else"
      )

    corrected_session <- upsert_session(storage, correction)
    upsert_session(storage, corrected_session)
    sessions <- list_sessions(storage)

    expect_identical(nrow(sessions), 1L)
    expect_identical(sessions$session_name, "Corrected session")
    expect_identical(sessions$end_at, correction$end_at)
    expect_identical(sessions$created_at, stored_session$created_at)
    expect_identical(sessions$created_by, stored_session$created_by)
    expect_gt(corrected_session$updated_at, stored_session$updated_at)
    expect_identical(attr(corrected_session$updated_at, "tzone"), "UTC")
  })

  test_that("record corrections preserve identity and advance updated_at", {
    storage <- fresh_adapter()
    on.exit(cleanup(storage), add = TRUE)

    session <- upsert_session(storage, new_session())
    stored_record <- upsert_record(
      storage,
      new_record(session_id = session$session_id)
    )
    correction <- stored_record |>
      dplyr::mutate(net_id = "B")

    corrected_record <- upsert_record(storage, correction)
    upsert_record(storage, corrected_record)
    records <- list_records(storage, session$session_id)

    expect_identical(nrow(records), 1L)
    expect_identical(records$record_id, stored_record$record_id)
    expect_identical(records$session_id, stored_record$session_id)
    expect_identical(records$net_id, "B")
    expect_identical(records$created_at, stored_record$created_at)
    expect_identical(records$created_by, stored_record$created_by)
    expect_gt(corrected_record$updated_at, stored_record$updated_at)
    expect_identical(attr(corrected_record$updated_at, "tzone"), "UTC")
  })

  test_that("records are listed only for the requested session", {
    storage <- fresh_adapter()
    on.exit(cleanup(storage), add = TRUE)

    upsert_session(storage, new_session("session-1"))
    upsert_session(storage, new_session("session-2"))
    upsert_record(storage, new_record("record-1", "session-1"))
    upsert_record(storage, new_record("record-2", "session-2"))

    session_1_records <- list_records(storage, "session-1")
    session_2_records <- list_records(storage, "session-2")

    expect_identical(session_1_records$record_id, "record-1")
    expect_identical(session_2_records$record_id, "record-2")
    expect_identical(nrow(session_1_records), 1L)
    expect_identical(nrow(session_2_records), 1L)
  })

  test_that("record creation fields are immutable", {
    storage <- fresh_adapter()
    on.exit(cleanup(storage), add = TRUE)

    session <- upsert_session(storage, new_session())
    stored_record <- upsert_record(
      storage,
      new_record(session_id = session$session_id)
    )
    correction <- stored_record |>
      dplyr::mutate(
        session_id = "session-2",
        created_at = as.POSIXct("2025-01-01 00:00:00", tz = "UTC"),
        created_by = "someone-else"
      )

    expect_error(
      upsert_record(storage, correction),
      "Cannot update immutable record fields: session_id, created_at, created_by",
      fixed = TRUE
    )
    expect_identical(
      list_records(storage, session$session_id),
      stored_record
    )
  })

  test_that("a compatible schema has no mismatches", {
    storage <- fresh_adapter()
    on.exit(cleanup(storage), add = TRUE)

    result <- check_schema(storage, schema)

    expect_s3_class(result, "tbl_df")
    expect_identical(
      names(result),
      c("table", "field", "problem", "expected", "actual")
    )
    expect_identical(nrow(result), 0L)
  })

  test_that("missing and mistyped fields are reported together", {
    storage <- fresh_adapter()
    on.exit(cleanup(storage), add = TRUE)

    config <- schema
    config$session <- config$session |>
      dplyr::mutate(
        sqlite_type = dplyr::if_else(
          field == "session_name",
          "INTEGER",
          sqlite_type
        )
      ) |>
      tibble::add_row(
        field = "contract_missing",
        label = "Contract missing",
        r_type = "character",
        sqlite_type = "TEXT",
        required = FALSE
      )

    result <- check_schema(storage, config)

    expect_equal(
      result,
      tibble::tibble(
        table = c("sessions", "sessions"),
        field = c("session_name", "contract_missing"),
        problem = c("type_mismatch", "missing_field"),
        expected = c("INTEGER", "present"),
        actual = c("TEXT", "missing")
      )
    )
  })
}
