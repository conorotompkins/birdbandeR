fledgling_chrome_path <- function() {
  system_chrome <- tryCatch(
    suppressMessages(chromote::find_chrome()),
    error = function(e) NULL
  )

  if (!is.null(system_chrome) && nzchar(system_chrome)) {
    return(system_chrome)
  }

  tryCatch(
    chromote::chrome_versions_path("latest", "chrome-headless-shell"),
    error = function(e) NULL
  )
}

expect_saved_fledgling_data <- function(app, session_id) {
  expect_equal(app$get_value(input = "active_session"), session_id)

  session_text <- app$get_text("#selected_session")
  expect_match(session_text, session_id, fixed = TRUE)
  expect_match(session_text, "Morning banding", fixed = TRUE)
  expect_match(session_text, "Test site", fixed = TRUE)
  expect_match(session_text, "Test bander", fixed = TRUE)
  expect_match(session_text, "Light wind", fixed = TRUE)
  expect_match(session_text, "tester", fixed = TRUE)
  expect_match(session_text, "Open", fixed = TRUE)

  expect_equal(app$get_value(input = "session-session_name"), "Morning banding")
  expect_equal(app$get_value(input = "session-location"), "Test site")
  expect_equal(app$get_value(input = "session-bander"), "Test bander")
  expect_equal(
    app$get_value(input = "session-start_at"),
    "2024-01-01T08:00:00Z"
  )
  expect_equal(app$get_value(input = "session-session_notes"), "Light wind")

  record_text <- app$get_text("#record_list-records")
  expect_match(record_text, session_id, fixed = TRUE)
  expect_match(record_text, "1234-56789", fixed = TRUE)
  expect_match(record_text, "BCCH", fixed = TRUE)
  expect_match(record_text, "Test retriever", fixed = TRUE)
  expect_match(record_text, "New capture", fixed = TRUE)
  expect_match(record_text, "tester", fixed = TRUE)
}

fledgling_app <- function() {
  library(birdbandeR)
  shiny::shinyAppDir(system.file("fledgling", package = "birdbandeR"))
}

test_that("Fledgling resumes, edits, ends, and switches sessions", {
  testthat::skip_on_cran()
  testthat::skip_if_not_installed("shinytest2")
  testthat::skip_if_not_installed("chromote")

  chrome_path <- fledgling_chrome_path()
  testthat::skip_if(
    is.null(chrome_path),
    "No system or chromote-managed Chromium browser is available"
  )

  sqlite_path <- tempfile(fileext = ".sqlite")
  withr::local_envvar(c(
    CHROMOTE_CHROME = chrome_path,
    FLEDGLING_USER = "tester",
    FLEDGLING_SQLITE_PATH = sqlite_path
  ))

  app <- NULL
  on.exit(if (!is.null(app)) try(app$stop(), silent = TRUE), add = TRUE)

  app <- shinytest2::AppDriver$new(
    app_dir = fledgling_app,
    name = "fledgling-before-restart",
    height = 900,
    width = 1200,
    view = FALSE
  )

  app$set_inputs(
    `session-session_name` = "Morning banding",
    `session-location` = "Test site",
    `session-bander` = "Test bander",
    `session-start_at` = "2024-01-01T08:00:00Z",
    `session-session_notes` = "Light wind"
  )
  app$click("session-create_session")
  session_id <- app$get_value(input = "active_session")

  app$set_inputs(
    `record_entry-net_id` = "A",
    `record_entry-captured_at` = "2024-01-01T08:15:00Z",
    `record_entry-retriever` = "Test retriever",
    `record_entry-band_number` = "1234-56789",
    `record_entry-species_code` = "BCCH",
    `record_entry-wing_chord` = 65.5,
    `record_entry-tarsus` = 18.2,
    `record_entry-weight` = 10.4,
    `record_entry-notes` = "New capture"
  )
  app$click("record_entry-save_record")

  expect_saved_fledgling_data(app, session_id)

  app$stop()
  app <- NULL

  app <- shinytest2::AppDriver$new(
    app_dir = fledgling_app,
    name = "fledgling-after-restart",
    height = 900,
    width = 1200,
    view = FALSE
  )
  app$set_inputs(active_session = session_id, wait_ = FALSE)
  app$wait_for_idle()

  expect_saved_fledgling_data(app, session_id)

  app$set_inputs(
    `session-location` = "Updated site",
    `session-session_notes` = "Updated notes"
  )
  app$click("session-create_session")

  expect_equal(app$get_value(input = "active_session"), session_id)
  edited_session_text <- app$get_text("#selected_session")
  expect_match(edited_session_text, "Updated site", fixed = TRUE)
  expect_match(edited_session_text, "Updated notes", fixed = TRUE)
  expect_match(edited_session_text, "Open", fixed = TRUE)

  app$click("session-end_session")

  expect_equal(app$get_value(input = "active_session"), session_id)
  ended_session_text <- app$get_text("#selected_session")
  expect_match(ended_session_text, "Ended", fixed = TRUE)
  expect_match(
    ended_session_text,
    "[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z"
  )
  expect_match(
    app$get_text("#record_list-records"),
    "1234-56789",
    fixed = TRUE
  )

  app$click("session-new_session")

  expect_equal(app$get_value(input = "active_session"), "__new__")
  expect_equal(app$get_value(input = "session-session_name"), "")
  expect_equal(app$get_value(input = "session-location"), "")

  app$set_inputs(
    `session-session_name` = "Evening banding",
    `session-location` = "Second site",
    `session-bander` = "Second bander",
    `session-start_at` = "2024-01-02T18:00:00Z",
    `session-session_notes` = "Calm"
  )
  app$click("session-create_session")
  second_session_id <- app$get_value(input = "active_session")

  expect_true(nzchar(second_session_id))
  expect_false(identical(second_session_id, session_id))
  expect_match(
    app$get_text("#selected_session"),
    "Evening banding",
    fixed = TRUE
  )

  app$set_inputs(
    `session-session_name` = "Unsaved second-session edit",
    `session-location` = "Unsaved site"
  )
  app$set_inputs(active_session = session_id, wait_ = FALSE)
  app$wait_for_idle()

  expect_equal(app$get_value(input = "session-session_name"), "Morning banding")
  expect_equal(app$get_value(input = "session-location"), "Updated site")
  expect_equal(app$get_value(input = "session-session_notes"), "Updated notes")

  app$set_inputs(active_session = second_session_id, wait_ = FALSE)
  app$wait_for_idle()

  expect_equal(app$get_value(input = "session-session_name"), "Evening banding")
  expect_equal(app$get_value(input = "session-location"), "Second site")
  expect_equal(app$get_value(input = "session-session_notes"), "Calm")

  app$stop()
  app <- NULL

  storage <- sqlite_storage(sqlite_path)
  on.exit(DBI::dbDisconnect(storage$con), add = TRUE)

  stored_sessions <- list_sessions(storage)
  first_session <- dplyr::filter(
    stored_sessions,
    .data$session_id == .env$session_id
  )
  second_session <- dplyr::filter(
    stored_sessions,
    .data$session_id == .env$second_session_id
  )

  expect_equal(nrow(stored_sessions), 2L)
  expect_equal(first_session$created_by, "tester")
  expect_equal(first_session$location, "Updated site")
  expect_equal(first_session$session_notes, "Updated notes")
  expect_false(is.na(first_session$end_at))
  expect_identical(attr(first_session$end_at, "tzone"), "UTC")
  expect_equal(second_session$created_by, "tester")
  expect_equal(second_session$session_name, "Evening banding")
  expect_true(is.na(second_session$end_at))

  stored_records <- list_records(storage, session_id)
  expect_equal(nrow(stored_records), 1L)
  expect_equal(stored_records$band_number, "1234-56789")
  expect_equal(stored_records$created_by, "tester")
  expect_equal(nrow(list_records(storage, second_session_id)), 0L)
})
