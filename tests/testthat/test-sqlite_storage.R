test_that("sqlite_storage opens a connection", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))

  expect_s3_class(storage, "sqlite_storage")
  expect_s4_class(storage$con, "SQLiteConnection")
  expect_true(DBI::dbIsValid(storage$con))
  expect_identical(DBI::dbListTables(storage$con), character())
})

test_that("sqlite_storage enables foreign keys", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))

  result <- DBI::dbGetQuery(storage$con, "PRAGMA foreign_keys")

  expect_identical(result$foreign_keys, 1L)
})

test_that("create_sqlite_schema creates both tables", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))

  create_sqlite_schema(storage)

  expect_setequal(
    DBI::dbListTables(storage$con),
    c("sessions", "records")
  )
})

test_that("created tables match the reference schema", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))

  create_sqlite_schema(storage)

  tables <- list(
    sessions = "session",
    records = "record"
  )

  primary_keys <- c(
    sessions = "session_id",
    records = "record_id"
  )

  for (table_name in names(tables)) {
    info <- DBI::dbGetQuery(
      storage$con,
      paste0("PRAGMA table_info(", table_name, ")")
    )

    expected <- reference_schema()[[tables[[table_name]]]]
    primary_key <- primary_keys[[table_name]]

    expect_identical(info$name, expected$field)
    expect_identical(info$type, expected$sqlite_type)
    expect_identical(
      info$notnull,
      as.integer(expected$required)
    )
    expect_identical(
      info$pk,
      as.integer(expected$field == primary_key)
    )
  }
})

test_that("schema creation can run more than once", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))

  create_sqlite_schema(storage)

  expect_no_error(create_sqlite_schema(storage))
  expect_setequal(
    DBI::dbListTables(storage$con),
    c("sessions", "records")
  )
})

test_that("fresh schema returns a zero-row tibble with the expected columns", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))

  create_sqlite_schema(storage)
  result <- list_sessions(storage)

  expect_s3_class(result, "tbl_df")
  expect_identical(nrow(result), 0L)
  expect_identical(names(result), reference_schema()$session$field)
})

test_that("inserted sessions return in deterministic order", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))

  create_sqlite_schema(storage)

  sessions <- tibble::tibble(
    session_id = c("later", "earlier"),
    session_name = c("Later", "Earlier"),
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = "2024-01-01T08:00:00Z",
    created_at = c(
      "2024-01-02T08:00:00Z",
      "2024-01-01T08:00:00Z"
    ),
    updated_at = created_at,
    created_by = "tester"
  )

  DBI::dbAppendTable(storage$con, "sessions", sessions)

  expect_identical(
    list_sessions(storage)$session_id,
    c("earlier", "later")
  )
})

test_that("all session columns have expected R type", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))

  create_sqlite_schema(storage)

  result <- list_sessions(storage)

  actual_types <- purrr::map_chr(
    result,
    \(column) class(column)[[1]]
  )

  expected_types <- reference_schema()$session$r_type

  expected_types <- setNames(expected_types, reference_schema()$session$field)

  expect_identical(actual_types, expected_types)
})

test_that("upsert_session inserts and returns a session", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  result <- upsert_session(storage, session)

  expect_equal(result, session)
  expect_equal(list_sessions(storage), session)
})

test_that("upserting an existing session ID updates without duplication", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  upsert_session(storage, session)

  updated_session <- session |>
    dplyr::mutate(
      session_name = "Test change",
      created_at = as.POSIXct("2025-01-01 00:00:00", tz = "UTC"),
      created_by = "someone-else"
    )

  upsert_session(storage, updated_session)

  result <- list_sessions(storage) |>
    dplyr::filter(session_id == "session-1")

  expect_equal(nrow(result), 1)
  expect_equal(result$session_name, "Test change")
  expect_equal(result$created_at, session$created_at)
  expect_identical(result$created_by, session$created_by)
})

test_that("upsert_session generates a UUID and UTC timestamps", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_by = "tester"
  )

  result <- upsert_session(storage, session)

  expect_match(
    result$session_id,
    "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"
  )
  expect_s3_class(result$created_at, "POSIXct")
  expect_s3_class(result$updated_at, "POSIXct")
  expect_false(anyNA(result$created_at))
  expect_false(anyNA(result$updated_at))
  expect_identical(attr(result$created_at, "tzone"), "UTC")
  expect_identical(attr(result$updated_at, "tzone"), "UTC")
})

test_that("list_records returns a tibble of records for the correct session", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  record <- tibble::tibble(
    record_id = "1234",
    session_id = session$session_id,
    net_id = "A",
    captured_at = "2026-12-15T16:42:00Z",
    retriever = "Nick",
    band_number = "4567",
    species_code = "BCCH",
    wing_chord = 1,
    tarsus = 2,
    weight = 10,
    notes = "test record",
    created_at = "2026-12-15T16:42:00Z",
    updated_at = created_at,
    created_by = "Admin"
  )

  expected_record <- record |>
    dplyr::mutate(dplyr::across(
      c(captured_at, created_at, updated_at),
      \(x) as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%OSZ", tz = "UTC")
    ))

  upsert_session(storage, session)

  DBI::dbAppendTable(storage$con, "records", record)

  result <- list_records(storage, session$session_id)

  expect_equal(result, expected_record)

  # test that list_records filters by session_id
  # add second session and record
  session2 <- tibble::tibble(
    session_id = "session-2",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  record2 <- tibble::tibble(
    record_id = "0987",
    session_id = session2$session_id,
    net_id = "A",
    captured_at = "2026-12-15T16:42:00Z",
    retriever = "Nick",
    band_number = "4567",
    species_code = "BCCH",
    wing_chord = 1,
    tarsus = 2,
    weight = 10,
    notes = "test record",
    created_at = "2026-12-15T16:42:00Z",
    updated_at = created_at,
    created_by = "Admin"
  )

  upsert_session(storage, session2)

  DBI::dbAppendTable(storage$con, "records", record2)

  result2 <- list_records(storage, session_id = "session-2")

  expect_equal(result2$record_id, "0987")
})

test_that("list_records returns a tibble with 0 rows when session has no records", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  upsert_session(storage, session)

  result <- list_records(storage, session_id = "session-1")
  expect_s3_class(result, "tbl_df")
  expect_identical(nrow(result), 0L)
  expect_identical(names(result), reference_schema()$record$field)
})

test_that("upsert_record inserts and returns a record", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  upsert_session(storage, session)

  record <- tibble::tibble(
    record_id = "1234",
    session_id = session$session_id,
    net_id = "A",
    captured_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    retriever = "Nick",
    band_number = "4567",
    species_code = "BCCH",
    wing_chord = 1,
    tarsus = 2,
    weight = 10,
    notes = "test record",
    created_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    updated_at = created_at,
    created_by = "Admin"
  )

  result <- upsert_record(storage, record)

  expect_s3_class(result, "tbl_df")
  expect_identical(record, result)
  expect_identical(nrow(record), 1L)
})

test_that("upsert_record generates a UUID and UTC timestamps", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  upsert_session(storage, session)

  record <- tibble::tibble(
    session_id = session$session_id,
    net_id = "A",
    captured_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    retriever = "Nick",
    band_number = "4567",
    species_code = "BCCH",
    wing_chord = 1,
    tarsus = 2,
    weight = 10,
    notes = "test record",
    created_by = "Admin"
  )

  result <- upsert_record(storage, record)

  expect_match(
    result$record_id,
    "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"
  )
  expect_s3_class(result$created_at, "POSIXct")
  expect_s3_class(result$updated_at, "POSIXct")
  expect_false(anyNA(result$created_at))
  expect_false(anyNA(result$updated_at))
  expect_identical(attr(result$created_at, "tzone"), "UTC")
  expect_identical(attr(result$updated_at, "tzone"), "UTC")
})

test_that("upserting an existing record ID updates without duplication", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  upsert_session(storage, session)

  record <- tibble::tibble(
    record_id = "1234",
    session_id = session$session_id,
    net_id = "A",
    captured_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    retriever = "Nick",
    band_number = "4567",
    species_code = "BCCH",
    wing_chord = 1,
    tarsus = 2,
    weight = 10,
    notes = "test record",
    created_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    updated_at = created_at,
    created_by = "Admin"
  )

  result <- upsert_record(storage, record)

  rows_before <- nrow(result)

  result_updated <- result |>
    dplyr::mutate(net_id = "B")

  result_updated <- upsert_record(storage, result_updated)
  result_updated <- upsert_record(storage, result_updated)

  rows_after <- nrow(list_records(storage, record$session_id))

  expect_identical(rows_before, rows_after)
  expect_identical(result_updated$net_id, "B")
})

test_that("`session_id`, `created_at`, and `created_by` are immutable", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  upsert_session(storage, session)

  record <- tibble::tibble(
    record_id = "1234",
    session_id = session$session_id,
    net_id = "A",
    captured_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    retriever = "Nick",
    band_number = "4567",
    species_code = "BCCH",
    wing_chord = 1,
    tarsus = 2,
    weight = 10,
    notes = "test record",
    created_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    updated_at = created_at,
    created_by = "Admin"
  )

  result <- upsert_record(storage, record)

  result_updated <- result |>
    dplyr::mutate(
      session_id = "1",
      created_at = as.POSIXct("2026-12-16T00:00:00Z", tz = "UTC"),
      created_by = "Someone else"
    )

  expect_snapshot(
    upsert_record(storage, result_updated),
    error = TRUE
  )

  expect_identical(
    list_records(storage, session_id = record$session_id),
    result
  )
})

test_that("record columns have the expected type", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  upsert_session(storage, session)

  record <- tibble::tibble(
    record_id = "1234",
    session_id = session$session_id,
    net_id = "A",
    captured_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    retriever = "Nick",
    band_number = "4567",
    species_code = "BCCH",
    wing_chord = 1,
    tarsus = 2,
    weight = 10,
    notes = "test record",
    created_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    updated_at = created_at,
    created_by = "Admin"
  )

  upsert_record(storage, record)
  result <- list_records(storage, session$session_id) |>
    purrr::map_chr(\(column) class(column)[[1]])

  schema_types <- reference_schema()$record$r_type |>
    dplyr::recode(double = "numeric") |>
    setNames(reference_schema()$record$field)

  expect_identical(result, schema_types)
})

test_that("NAs in records survive round trip", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  upsert_session(storage, session)

  record <- tibble::tibble(
    record_id = "1234",
    session_id = session$session_id,
    net_id = "A",
    captured_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    retriever = "Nick",
    band_number = "4567",
    species_code = "BCCH",
    wing_chord = NA_real_,
    tarsus = NA_real_,
    weight = NA_real_,
    notes = NA_character_,
    created_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    updated_at = created_at,
    created_by = "Admin"
  )

  stored <- upsert_record(storage, record)
  retrieved <- list_records(storage, session$session_id)

  expect_identical(stored, record)
  expect_identical(retrieved, record)
})

test_that("records with unknown session_id are rejected", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  session <- tibble::tibble(
    session_id = "session-1",
    session_name = "Morning banding",
    location = "Test site",
    bander = "Test bander",
    session_notes = NA_character_,
    start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )

  upsert_session(storage, session)

  record <- tibble::tibble(
    record_id = "1234",
    session_id = "session-2",
    net_id = "A",
    captured_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    retriever = "Nick",
    band_number = "4567",
    species_code = "BCCH",
    wing_chord = NA_real_,
    tarsus = NA_real_,
    weight = NA_real_,
    notes = NA_character_,
    created_at = as.POSIXct("2026-12-15T16:42:00Z", tz = "UTC"),
    updated_at = created_at,
    created_by = "Admin"
  )

  expect_error(
    upsert_record(storage, record),
    "FOREIGN KEY constraint failed"
  )

  expect_identical(
    nrow(list_records(storage, "session-2")),
    0L
  )
})
