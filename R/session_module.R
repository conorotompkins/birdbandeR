#' Create the session module UI
#'
#' @param id A module ID.
#'
#' @return A Shiny tag list containing the session creation form.
#' @export
session_ui <- function(id) {
  ns <- shiny::NS(id)

  shiny::tagList(
    shiny::textInput(ns("session_name"), "Session name"),
    shiny::textInput(ns("location"), "Location"),
    shiny::textInput(ns("bander"), "Bander"),
    shiny::textInput(
      ns("start_at"),
      "Start time (UTC)",
      value = format(Sys.time(), "%Y-%m-%dT%H:%M:%OSZ", tz = "UTC")
    ),
    shiny::textAreaInput(ns("session_notes"), "Session notes"),
    shiny::actionButton(ns("create_session"), "Create session")
  )
}

#' Create a banding session
#'
#' Saves a session through the supplied storage adapter. The returned reactive
#' contains the stored session after creation, or `NULL` before creation.
#'
#' @param id A module ID.
#' @param storage A storage adapter.
#' @param created_by A non-empty string identifying the user creating the
#'   session.
#'
#' @return A reactive containing a one-row session tibble or `NULL`.
#' @export
session_server <- function(id, storage, created_by) {
  if (
    !is.character(created_by) ||
      length(created_by) != 1L ||
      is.na(created_by) ||
      !nzchar(created_by)
  ) {
    rlang::abort("`created_by` must be a non-empty string.")
  }

  shiny::moduleServer(id, function(input, output, session) {
    saved_session <- shiny::reactiveVal(NULL)

    shiny::observeEvent(input$create_session, {
      shiny::req(
        input$session_name,
        input$location,
        input$bander,
        input$start_at
      )

      start_at <- as.POSIXct(
        input$start_at,
        format = "%Y-%m-%dT%H:%M:%OSZ",
        tz = "UTC"
      )

      if (is.na(start_at)) {
        rlang::abort("`start_at` must use the format YYYY-MM-DDTHH:MM:SSZ.")
      }

      new_session <- tibble::tibble(
        session_name = input$session_name,
        location = input$location,
        bander = input$bander,
        session_notes = input$session_notes,
        start_at = start_at,
        created_by = created_by
      )

      saved_session(upsert_session(storage, new_session))
    })

    shiny::reactive(saved_session())
  })
}
