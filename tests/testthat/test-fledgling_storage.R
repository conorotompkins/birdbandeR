test_that("Fledgling initializes and checks a new database", {
  path <- tempfile(fileext = ".sqlite")

  storage <- open_fledgling_storage(path)
  on.exit(DBI::dbDisconnect(storage$con))

  expect_true(file.exists(path))
  expect_setequal(DBI::dbListTables(storage$con), c("sessions", "records"))
  expect_identical(nrow(check_schema(storage)), 0L)
})

test_that("Fledgling reopens a compatible existing database", {
  path <- tempfile(fileext = ".sqlite")
  storage <- sqlite_storage(path)
  create_sqlite_schema(storage)
  metadata_before <- schema_metadata(storage)
  DBI::dbDisconnect(storage$con)

  reopened <- open_fledgling_storage(path)
  on.exit(DBI::dbDisconnect(reopened$con))

  expect_true(DBI::dbIsValid(reopened$con))
  expect_identical(nrow(check_schema(reopened)), 0L)
  expect_identical(schema_metadata(reopened), metadata_before)
})

test_that("Fledgling refuses an incompatible existing database unchanged", {
  path <- tempfile(fileext = ".sqlite")
  storage <- sqlite_storage(path)
  on.exit(DBI::dbDisconnect(storage$con))
  DBI::dbExecute(
    storage$con,
    "CREATE TABLE sessions (session_name INTEGER)"
  )
  metadata_before <- schema_metadata(storage)

  error <- expect_error(
    open_fledgling_storage(path),
    "incompatible SQLite schema"
  )

  message <- rlang::cnd_message(error)
  expect_match(message, "Table `records` is missing.", fixed = TRUE)
  expect_match(
    message,
    "Field `sessions.session_name` has SQLite type `INTEGER`; expected `TEXT`.",
    fixed = TRUE
  )
  expect_match(message, "Migrate or restore the SQLite schema explicitly")
  expect_identical(schema_metadata(storage), metadata_before)
})
