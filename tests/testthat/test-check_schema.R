schema_metadata <- function(storage) {
  DBI::dbGetQuery(
    storage$con,
    "SELECT type, name, tbl_name, sql
     FROM sqlite_master
     WHERE name NOT LIKE 'sqlite_%'
     ORDER BY name"
  )
}

test_that("a fresh reference schema has no mismatches and is unchanged", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  metadata_before <- schema_metadata(storage)

  result <- check_schema(storage)

  expect_s3_class(result, "tbl_df")
  expect_identical(
    names(result),
    c("table", "field", "problem", "expected", "actual")
  )
  expect_identical(nrow(result), 0L)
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

test_that("missing fields and type mismatches are aggregated", {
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

  result <- check_schema(storage, config)

  expect_equal(
    result,
    tibble::tibble(
      table = "sessions",
      field = c("missing", "wrong_type"),
      problem = c("missing_field", "type_mismatch"),
      expected = c("present", "TEXT"),
      actual = c("missing", "INTEGER")
    )
  )
  expect_identical(schema_metadata(storage), metadata_before)
})
