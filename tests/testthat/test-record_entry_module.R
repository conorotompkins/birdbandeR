create_record_entry_test_session <- function(storage) {
  upsert_session(
    storage,
    tibble::tibble(
      session_name = "Morning banding",
      location = "Test site",
      bander = "Test bander",
      session_notes = NA_character_,
      start_at = as.POSIXct("2024-01-01 08:00:00", tz = "UTC"),
      created_by = "tester"
    )
  )
}

test_that("record entry UI creates namespaced inputs", {
  ui <- as.character(record_entry_ui("entry"))

  expect_match(ui, 'id="entry-net_id"', fixed = TRUE)
  expect_match(ui, 'id="entry-captured_at"', fixed = TRUE)
  expect_match(ui, 'id="entry-retriever"', fixed = TRUE)
  expect_match(ui, 'id="entry-band_number"', fixed = TRUE)
  expect_match(ui, 'id="entry-species_code"', fixed = TRUE)
  expect_match(ui, 'id="entry-wing_chord"', fixed = TRUE)
  expect_match(ui, 'id="entry-tarsus"', fixed = TRUE)
  expect_match(ui, 'id="entry-weight"', fixed = TRUE)
  expect_match(ui, 'id="entry-notes"', fixed = TRUE)
  expect_match(ui, 'id="entry-save_record"', fixed = TRUE)
})

test_that("record entry server saves and returns a record", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  banding_session <- create_record_entry_test_session(storage)
  active_session <- shiny::reactiveVal(banding_session$session_id)

  shiny::testServer(
    record_entry_server,
    args = list(
      storage = storage,
      active_session = active_session,
      created_by = "tester"
    ),
    {
      expect_null(session$getReturned()())

      session$setInputs(
        net_id = "A",
        captured_at = "2024-01-01T08:15:00Z",
        retriever = "Test retriever",
        band_number = "1234-56789",
        species_code = "BCCH",
        wing_chord = 65.5,
        tarsus = 18.2,
        weight = 10.4,
        notes = "New capture"
      )
      session$setInputs(save_record = 1)

      stored_record <- list_records(storage, banding_session$session_id)

      expect_equal(nrow(stored_record), 1L)
      expect_equal(stored_record$session_id, banding_session$session_id)
      expect_equal(stored_record$net_id, "A")
      expect_equal(
        stored_record$captured_at,
        as.POSIXct("2024-01-01 08:15:00", tz = "UTC")
      )
      expect_equal(stored_record$retriever, "Test retriever")
      expect_equal(stored_record$band_number, "1234-56789")
      expect_equal(stored_record$species_code, "BCCH")
      expect_equal(stored_record$wing_chord, 65.5)
      expect_equal(stored_record$tarsus, 18.2)
      expect_equal(stored_record$weight, 10.4)
      expect_equal(stored_record$notes, "New capture")
      expect_equal(stored_record$created_by, "tester")
      expect_equal(session$getReturned()(), stored_record)
    }
  )
})

test_that("record entry server requires an active session", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  banding_session <- create_record_entry_test_session(storage)
  active_session <- shiny::reactiveVal(NULL)

  shiny::testServer(
    record_entry_server,
    args = list(
      storage = storage,
      active_session = active_session,
      created_by = "tester"
    ),
    {
      session$setInputs(
        net_id = "A",
        captured_at = "2024-01-01T08:15:00Z",
        retriever = "Test retriever",
        band_number = "1234-56789",
        species_code = "BCCH",
        wing_chord = 65.5,
        tarsus = 18.2,
        weight = 10.4,
        notes = "New capture",
        save_record = 1
      )

      expect_equal(
        nrow(list_records(storage, banding_session$session_id)),
        0L
      )
      expect_null(session$getReturned()())
    }
  )
})

test_that("record entry server requires all required inputs", {
  storage <- sqlite_storage(tempfile(fileext = ".sqlite"))
  on.exit(DBI::dbDisconnect(storage$con))
  create_sqlite_schema(storage)
  banding_session <- create_record_entry_test_session(storage)
  active_session <- shiny::reactiveVal(banding_session$session_id)

  shiny::testServer(
    record_entry_server,
    args = list(
      storage = storage,
      active_session = active_session,
      created_by = "tester"
    ),
    {
      session$setInputs(save_record = 1)

      expect_equal(
        nrow(list_records(storage, banding_session$session_id)),
        0L
      )
      expect_null(session$getReturned()())
    }
  )
})
