session_fixture <- function(
  session_id = "session-1",
  session_name = "Morning banding",
  location = "Test site",
  bander = "Test bander",
  session_notes = "Light wind",
  start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
  end_at = as.POSIXct(NA_character_, tz = "UTC")
) {
  tibble::tibble(
    session_id = session_id,
    session_name = session_name,
    location = location,
    bander = bander,
    session_notes = session_notes,
    start_at = start_at,
    end_at = end_at,
    created_at = as.POSIXct("2024-01-01 07:50:00", tz = "UTC"),
    updated_at = created_at,
    created_by = "tester"
  )
}

record_fixture <- function(session_id) {
  tibble::tibble(
    record_id = "record-1",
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

test_that("session UI creates namespaced inputs and lifecycle controls", {
  ui <- as.character(session_ui("create"))

  expect_match(ui, 'id="create-mode"', fixed = TRUE)
  expect_match(ui, 'id="create-session_name"', fixed = TRUE)
  expect_match(ui, 'id="create-location"', fixed = TRUE)
  expect_match(ui, 'id="create-bander"', fixed = TRUE)
  expect_match(ui, 'id="create-start_at"', fixed = TRUE)
  expect_match(ui, 'id="create-session_notes"', fixed = TRUE)
  expect_match(ui, 'id="create-create_session"', fixed = TRUE)
  expect_match(ui, 'id="create-new_session"', fixed = TRUE)
  expect_match(ui, 'id="create-end_session"', fixed = TRUE)
})

test_that("session server saves and returns a new session", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  shiny::testServer(
    session_server,
    args = list(
      storage = storage,
      selected_session = shiny::reactive(NULL),
      created_by = "tester"
    ),
    {
      returned <- session$getReturned()
      expect_null(returned$last_saved_session())
      expect_identical(returned$session_init_counter(), 0L)
      expect_equal(output$mode, "Create a new session.")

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
      expect_identical(
        stored_session$end_at,
        as.POSIXct(NA_character_, tz = "UTC")
      )
      expect_equal(stored_session$created_by, "tester")
      expect_equal(returned$last_saved_session(), stored_session)
      expect_equal(output$mode, "Edit the selected session.")
    }
  )
})

test_that("session server requires all required inputs", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)

  shiny::testServer(
    session_server,
    args = list(
      storage = storage,
      selected_session = shiny::reactive(NULL),
      created_by = "tester"
    ),
    {
      session$setInputs(create_session = 1)

      expect_equal(nrow(list_sessions(storage)), 0L)
      expect_null(session$getReturned()$last_saved_session())
    }
  )
})

test_that("selection enters edit mode and new session resets without writes", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  stored_session <- upsert_session(storage, session_fixture())
  selected_session <- shiny::reactiveVal(NULL)

  shiny::testServer(
    session_server,
    args = list(
      storage = storage,
      selected_session = selected_session,
      created_by = "tester"
    ),
    {
      selected_session(stored_session)
      session$flushReact()

      expect_equal(output$mode, "Edit the selected session.")
      expect_equal(nrow(list_sessions(storage)), 1L)

      session$setInputs(new_session = 1)

      expect_equal(output$mode, "Create a new session.")
      expect_identical(session$getReturned()$session_init_counter(), 1L)
      expect_equal(nrow(list_sessions(storage)), 1L)
    }
  )
})

test_that("editing updates the same session and preserves creation metadata", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  stored_session <- upsert_session(storage, session_fixture())
  selected_session <- shiny::reactiveVal(stored_session)

  shiny::testServer(
    session_server,
    args = list(
      storage = storage,
      selected_session = selected_session,
      created_by = "another-user"
    ),
    {
      session$setInputs(
        session_name = "Edited session",
        location = "Edited site",
        bander = "Edited bander",
        start_at = "2024-01-01T08:30:00Z",
        session_notes = "Edited notes",
        create_session = 1
      )

      edited_session <- list_sessions(storage)

      expect_equal(nrow(edited_session), 1L)
      expect_identical(
        edited_session$session_id,
        stored_session$session_id
      )
      expect_equal(edited_session$session_name, "Edited session")
      expect_equal(edited_session$location, "Edited site")
      expect_equal(edited_session$bander, "Edited bander")
      expect_equal(edited_session$session_notes, "Edited notes")
      expect_equal(
        edited_session$start_at,
        as.POSIXct("2024-01-01 08:30:00", tz = "UTC")
      )
      expect_identical(edited_session$created_at, stored_session$created_at)
      expect_identical(edited_session$created_by, stored_session$created_by)
      expect_identical(edited_session$end_at, stored_session$end_at)
      expect_equal(session$getReturned()$last_saved_session(), edited_session)
    }
  )
})

test_that("ending stores current UTC and preserves the session records", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  stored_session <- upsert_session(storage, session_fixture())
  stored_record <- upsert_record(
    storage,
    record_fixture(stored_session$session_id)
  )
  selected_session <- shiny::reactiveVal(stored_session)

  shiny::testServer(
    session_server,
    args = list(
      storage = storage,
      selected_session = selected_session,
      created_by = "tester"
    ),
    {
      session$setInputs(end_session = 1)

      ended_session <- list_sessions(storage)

      expect_equal(nrow(ended_session), 1L)
      expect_identical(ended_session$session_id, stored_session$session_id)
      expect_identical(ended_session$created_at, stored_session$created_at)
      expect_identical(ended_session$created_by, stored_session$created_by)
      expect_s3_class(ended_session$end_at, "POSIXct")
      expect_identical(attr(ended_session$end_at, "tzone"), "UTC")
      expect_lte(
        abs(as.numeric(difftime(
          Sys.time(),
          ended_session$end_at,
          units = "secs"
        ))),
        2
      )
      expect_identical(
        list_records(storage, stored_session$session_id),
        stored_record
      )
      expect_equal(session$getReturned()$last_saved_session(), ended_session)
      expect_equal(output$mode, "Edit the selected session (ended).")
    }
  )
})

test_that("switching selection saves to the newly selected UUID", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  first_session <- upsert_session(storage, session_fixture())
  second_session <- upsert_session(
    storage,
    session_fixture(
      session_id = "session-2",
      session_name = "Evening banding",
      location = "Other site",
      bander = "Other bander",
      session_notes = "Calm",
      start_at = as.POSIXct("2024-01-02 18:00:00", tz = "UTC")
    )
  )
  selected_session <- shiny::reactiveVal(first_session)

  shiny::testServer(
    session_server,
    args = list(
      storage = storage,
      selected_session = selected_session,
      created_by = "tester"
    ),
    {
      session$setInputs(
        session_name = "Unsaved first-session edit",
        location = "Unsaved site",
        bander = "Unsaved bander",
        session_notes = "Unsaved notes"
      )

      selected_session(second_session)
      session$flushReact()
      session$setInputs(
        session_name = "Edited second session",
        location = "Other site",
        bander = "Other bander",
        start_at = "2024-01-02T18:00:00Z",
        session_notes = "Second-session edit",
        create_session = 1
      )

      sessions <- list_sessions(storage)
      first_after <- dplyr::filter(sessions, session_id == "session-1")
      second_after <- dplyr::filter(sessions, session_id == "session-2")

      expect_equal(nrow(sessions), 2L)
      expect_identical(first_after, first_session)
      expect_equal(second_after$session_name, "Edited second session")
      expect_equal(second_after$session_notes, "Second-session edit")
      expect_identical(second_after$created_at, second_session$created_at)
      expect_identical(second_after$created_by, second_session$created_by)
      expect_identical(
        session$getReturned()$last_saved_session()$session_id,
        "session-2"
      )
    }
  )
})
