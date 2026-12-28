create_record_list_test_session <- function(storage, session_name) {
  upsert_session(
    storage,
    tibble::tibble(
      session_name = session_name,
      location = "Test site",
      bander = "Test bander",
      session_notes = NA_character_,
      start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
      created_by = "tester"
    )
  )
}

create_record_list_test_record <- function(storage, session_id, band_number) {
  upsert_record(
    storage,
    tibble::tibble(
      session_id = session_id,
      net_id = "A",
      captured_at = as.POSIXct("2024-01-01 08:15:00", tz = "UTC"),
      retriever = "Test retriever",
      band_number = band_number,
      species_code = "BCCH",
      wing_chord = NA_real_,
      tarsus = NA_real_,
      weight = NA_real_,
      notes = NA_character_,
      created_by = "tester"
    )
  )
}

test_that("record list UI creates a namespaced output", {
  ui <- as.character(record_list_ui("listing"))

  expect_match(ui, 'id="listing-records"', fixed = TRUE)
})

test_that("record list follows the active session", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  first_session <- create_record_list_test_session(storage, "First session")
  second_session <- create_record_list_test_session(storage, "Second session")
  create_record_list_test_record(storage, first_session$session_id, "first")
  create_record_list_test_record(storage, second_session$session_id, "second")
  active_session <- shiny::reactiveVal(first_session$session_id)
  refresh <- shiny::reactiveVal(NULL)

  shiny::testServer(
    record_list_server,
    args = list(
      storage = storage,
      active_session = active_session,
      refresh = refresh
    ),
    {
      listed_records <- session$getReturned()

      expect_equal(listed_records()$band_number, "first")

      active_session(second_session$session_id)

      expect_equal(listed_records()$band_number, "second")
    }
  )
})

test_that("record list refreshes after a save", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  banding_session <- create_record_list_test_session(storage, "Test session")
  create_record_list_test_record(storage, banding_session$session_id, "first")
  active_session <- shiny::reactiveVal(banding_session$session_id)
  refresh <- shiny::reactiveVal(NULL)

  shiny::testServer(
    record_list_server,
    args = list(
      storage = storage,
      active_session = active_session,
      refresh = refresh
    ),
    {
      listed_records <- session$getReturned()

      expect_equal(nrow(listed_records()), 1L)

      saved_record <- create_record_list_test_record(
        storage,
        banding_session$session_id,
        "second"
      )

      expect_equal(nrow(listed_records()), 1L)

      refresh(saved_record)

      expect_setequal(listed_records()$band_number, c("first", "second"))
    }
  )
})
