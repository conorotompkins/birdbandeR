#' Create the record list module UI
#'
#' @param id A module ID.
#'
#' @return A Reactable output for the saved banding records.
#' @export
record_list_ui <- function(id) {
  ns <- shiny::NS(id)

  reactable::reactableOutput(ns("records"))
}

#' List saved banding records
#'
#' Lists records for the active session and refreshes when `refresh` changes.
#' Pass the reactive returned by [record_entry_server()] as `refresh` to reload
#' the list after each save.
#'
#' @param id A module ID.
#' @param storage A storage adapter.
#' @param active_session A reactive containing the active session ID.
#' @param refresh A reactive that changes when a record is saved.
#'
#' @return A reactive containing a tibble of records for the active session.
#' @export
record_list_server <- function(id, storage, active_session, refresh) {
  shiny::moduleServer(id, function(input, output, session) {
    records <- shiny::reactive({
      session_id <- active_session()
      refresh()

      shiny::req(session_id)

      list_records(storage, session_id)
    })

    output$records <- reactable::renderReactable({
      reactable::reactable(records())
    })

    records
  })
}
