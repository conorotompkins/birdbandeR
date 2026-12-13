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
