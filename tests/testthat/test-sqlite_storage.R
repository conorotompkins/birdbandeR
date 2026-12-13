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
