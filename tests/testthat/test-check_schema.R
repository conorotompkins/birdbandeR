test_that("a compatible schema check does not change SQLite metadata", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  metadata_before <- schema_metadata(storage)

  check_schema(storage)

  expect_identical(schema_metadata(storage), metadata_before)
})

test_that("missing tables are reported without changing the database", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  metadata_before <- schema_metadata(storage)

  result <- check_schema(storage)

  expect_equal(
    result,
    tibble::tibble(
      table = c("sessions", "records"),
      field = NA_character_,
      problem = "missing_table",
      expected = "present",
      actual = "missing"
    )
  )
  expect_identical(schema_metadata(storage), metadata_before)
})

test_that("an incompatible schema check does not change SQLite metadata", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))

  DBI::dbExecute(
    storage$con,
    "CREATE TABLE sessions (present TEXT, wrong_type INTEGER)"
  )
  DBI::dbExecute(storage$con, "CREATE TABLE records (record_id TEXT)")
  metadata_before <- schema_metadata(storage)

  config <- list(
    session = tibble::tibble(
      field = c("present", "missing", "wrong_type"),
      sqlite_type = "TEXT"
    ),
    record = tibble::tibble(
      field = "record_id",
      sqlite_type = "TEXT"
    )
  )

  check_schema(storage, config)

  expect_identical(schema_metadata(storage), metadata_before)
})
