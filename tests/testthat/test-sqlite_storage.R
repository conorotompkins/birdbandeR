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
    record_id = "record-1",
    session_id = "session-2",
    net_id = "A",
    captured_at = as.POSIXct("2024-01-01 08:05:00", tz = "UTC"),
    retriever = "Test retriever",
    band_number = "1234-56789",
    species_code = "BCCH",
    wing_chord = NA_real_,
    tarsus = NA_real_,
    weight = NA_real_,
    notes = NA_character_,
    created_at = as.POSIXct("2024-01-01 08:06:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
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

test_storage_contract(
  fresh_adapter = function() {
    storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
    create_sqlite_schema(storage)
    storage
  },
  cleanup = function(storage) DBI::dbDisconnect(storage$con),
  schema = reference_schema()
)
