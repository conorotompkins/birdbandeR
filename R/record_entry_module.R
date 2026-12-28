#' Create the record entry module UI
#'
#' @param id A module ID.
#'
#' @return A Shiny tag list containing the banding record entry form.
#' @export
record_entry_ui <- function(id) {
  ns <- shiny::NS(id)

  shiny::tagList(
    shiny::textInput(ns("net_id"), "Net"),
    shiny::textInput(
      ns("captured_at"),
      "Capture time (UTC)",
      value = format(Sys.time(), "%Y-%m-%dT%H:%M:%OSZ", tz = "UTC")
    ),
    shiny::textInput(ns("retriever"), "Retriever"),
    shiny::textInput(ns("band_number"), "Band number"),
    shiny::textInput(ns("species_code"), "Species code"),
    shiny::numericInput(ns("wing_chord"), "Wing chord", value = NA_real_),
    shiny::numericInput(ns("tarsus"), "Tarsus", value = NA_real_),
    shiny::numericInput(ns("weight"), "Weight", value = NA_real_),
    shiny::textAreaInput(ns("notes"), "Notes"),
    shiny::actionButton(ns("save_record"), "Save record")
  )
}

#' Enter and save a banding record
#'
#' Saves a record for the active session through the supplied storage adapter.
#' The returned reactive contains the stored record after a save, or `NULL`
#' before the first save.
#'
#' @param id A module ID.
#' @param storage A storage adapter.
#' @param active_session A reactive containing the active session ID.
#' @param created_by A non-empty string identifying the user creating the
#'   record.
#'
#' @return A reactive containing a one-row record tibble or `NULL`.
#' @export
record_entry_server <- function(id, storage, active_session, created_by) {
  if (
    !is.character(created_by) ||
      length(created_by) != 1L ||
      is.na(created_by) ||
      !nzchar(created_by)
  ) {
    rlang::abort("`created_by` must be a non-empty string.")
  }

  shiny::moduleServer(id, function(input, output, session) {
    saved_record <- shiny::reactiveVal(NULL)

    shiny::observeEvent(input$save_record, {
      session_id <- active_session()

      shiny::req(
        session_id,
        input$net_id,
        input$captured_at,
        input$retriever,
        input$band_number,
        input$species_code
      )

      captured_at <- as.POSIXct(
        input$captured_at,
        format = "%Y-%m-%dT%H:%M:%OSZ",
        tz = "UTC"
      )

      if (is.na(captured_at)) {
        rlang::abort("`captured_at` must use the format YYYY-MM-DDTHH:MM:SSZ.")
      }

      new_record <- tibble::tibble(
        session_id = session_id,
        net_id = input$net_id,
        captured_at = captured_at,
        retriever = input$retriever,
        band_number = input$band_number,
        species_code = input$species_code,
        wing_chord = input$wing_chord,
        tarsus = input$tarsus,
        weight = input$weight,
        notes = input$notes,
        created_by = created_by
      )

      saved_record(upsert_record(storage, new_record))
    })

    shiny::reactive(saved_record())
  })
}
