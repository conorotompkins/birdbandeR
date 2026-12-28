fetch_session_data <- function(x = "test_data/session_data", session) {
  shiny::reactiveFileReader(
    1000,
    session,
    x,
    arrow::open_dataset
  )
}

fetch_banding_data <- function(x = "test_data/banding_data", session) {
  shiny::reactiveFileReader(
    1000,
    session,
    x,
    arrow::open_dataset
  )
}
