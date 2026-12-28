test_that("session UI creates namespaced inputs", {
  ui <- as.character(session_ui("create"))

  expect_match(ui, 'id="create-session_name"', fixed = TRUE)
  expect_match(ui, 'id="create-location"', fixed = TRUE)
  expect_match(ui, 'id="create-bander"', fixed = TRUE)
  expect_match(ui, 'id="create-start_at"', fixed = TRUE)
  expect_match(ui, 'id="create-session_notes"', fixed = TRUE)
  expect_match(ui, 'id="create-create_session"', fixed = TRUE)
})

test_that("session server saves and returns a session", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  shiny::testServer(
    session_server,
    args = list(storage = storage, created_by = "tester"),
    {
      expect_null(session$getReturned()())

      session$setInputs(
        session_name = "Morning banding",
        location = "Test site",
        bander = "Test bander",
        start_at = "2024-01-01T08:00:00Z",
        session_notes = "Light wind"
      )
      session$setInputs(create_session = 1)

      stored_session <- list_sessions(storage)

      expect_equal(nrow(stored_session), 1L)
      expect_equal(stored_session$session_name, "Morning banding")
      expect_equal(stored_session$location, "Test site")
      expect_equal(stored_session$bander, "Test bander")
      expect_equal(stored_session$session_notes, "Light wind")
      expect_equal(
        stored_session$start_at,
        as.POSIXct("2024-01-01 08:00:00", tz = "UTC")
      )
      expect_equal(stored_session$created_by, "tester")
      expect_equal(session$getReturned()(), stored_session)
    }
  )
})

test_that("session server requires all required inputs", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  shiny::testServer(
    session_server,
    args = list(storage = storage, created_by = "tester"),
    {
      session$setInputs(create_session = 1)

      expect_equal(nrow(list_sessions(storage)), 0L)
      expect_null(session$getReturned()())
    }
  )
})
