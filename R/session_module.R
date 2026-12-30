#' Create the session module UI
#'
#' @param id A module ID.
#'
#' @return A Shiny tag list containing the session form and lifecycle controls.
#' @export
session_ui <- function(id) {
  ns <- shiny::NS(id)

  shiny::tagList(
    shiny::textOutput(ns("mode")),
    shiny::textInput(ns("session_name"), "Session name"),
    shiny::textInput(ns("location"), "Location"),
    shiny::textInput(ns("bander"), "Bander"),
    shiny::textInput(
      ns("start_at"),
      "Start time (UTC)",
      value = format(Sys.time(), "%Y-%m-%dT%H:%M:%OSZ", tz = "UTC")
    ),
    shiny::textAreaInput(ns("session_notes"), "Session notes"),
    shiny::actionButton(ns("create_session"), "Create session"),
    shiny::actionButton(ns("new_session"), "New session"),
    shiny::actionButton(ns("end_session"), "End session")
  )
}

#' Manage a banding session
#'
#' Populates the form from the selected persisted session and saves creations,
#' edits, and ending timestamps through the supplied storage adapter. The host
#' owns session selection and navigation.
#'
#' @param id A module ID.
#' @param storage A storage adapter.
#' @param selected_session A reactive containing a one-row session tibble, an
#'   empty session tibble, or `NULL` when creating a new session.
#' @param created_by A non-empty string identifying the user creating the
#'   session.
#'
#' @return A list containing `last_saved_session`, a reactive one-row session tibble
#'   or `NULL`, and `session_init_counter`, a reactive integer event that increments
#'   when the user requests a new session.
#' @export
session_server <- function(id, storage, selected_session, created_by) {
  if (
    !is.character(created_by) ||
      length(created_by) != 1L ||
      is.na(created_by) ||
      !nzchar(created_by)
  ) {
    rlang::abort("`created_by` must be a non-empty string.")
  }

  shiny::moduleServer(id, function(input, output, session) {
    last_saved_session <- shiny::reactiveVal(NULL)
    session_init_counter <- shiny::reactiveVal(0L)
    current_session <- shiny::reactiveVal(NULL)

    reset_form <- function() {
      shiny::updateTextInput(session, "session_name", value = "")
      shiny::updateTextInput(session, "location", value = "")
      shiny::updateTextInput(session, "bander", value = "")
      shiny::updateTextInput(
        session,
        "start_at",
        value = format(Sys.time(), "%Y-%m-%dT%H:%M:%OSZ", tz = "UTC")
      )
      shiny::updateTextAreaInput(session, "session_notes", value = "")
    }

    populate_form <- function(selected) {
      shiny::updateTextInput(
        session,
        "session_name",
        value = selected$session_name
      )
      shiny::updateTextInput(session, "location", value = selected$location)
      shiny::updateTextInput(session, "bander", value = selected$bander)
      shiny::updateTextInput(
        session,
        "start_at",
        value = format(
          selected$start_at,
          "%Y-%m-%dT%H:%M:%OSZ",
          tz = "UTC"
        )
      )
      shiny::updateTextAreaInput(
        session,
        "session_notes",
        value = dplyr::coalesce(selected$session_notes, "")
      )
    }

    store_session <- function(session_data) {
      stored_session <- upsert_session(storage, session_data)
      current_session(stored_session)
      last_saved_session(stored_session)
    }

    shiny::observeEvent(
      selected_session(),
      {
        selected <- selected_session()

        if (is.null(selected) || nrow(selected) == 0L) {
          current_session(NULL)
          reset_form()
          return()
        }

        shiny::req(nrow(selected) == 1L)
        current_session(selected)
        populate_form(selected)
      },
      ignoreNULL = FALSE
    )

    shiny::observe({
      label <- if (is.null(current_session())) {
        "Create session"
      } else {
        "Save changes"
      }
      shiny::updateActionButton(session, "create_session", label = label)
    })

    output$mode <- shiny::renderText({
      selected <- current_session()

      if (is.null(selected)) {
        "Create a new session."
      } else if (is.na(selected$end_at)) {
        "Edit the selected session."
      } else {
        "Edit the selected session (ended)."
      }
    })

    shiny::observeEvent(input$new_session, {
      current_session(NULL)
      reset_form()
      session_init_counter(session_init_counter() + 1L)
    })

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

      current <- current_session()
      session_data <- tibble::tibble(
        session_name = input$session_name,
        location = input$location,
        bander = input$bander,
        session_notes = input$session_notes,
        start_at = start_at,
        end_at = if (is.null(current)) {
          as.POSIXct(NA_character_, tz = "UTC")
        } else {
          current$end_at
        },
        created_by = created_by
      )

      if (!is.null(current)) {
        session_data <- session_data |>
          dplyr::mutate(
            session_id = current$session_id,
            created_at = current$created_at,
            created_by = current$created_by
          )
      }

      store_session(session_data)
    })

    shiny::observeEvent(input$end_session, {
      current <- current_session()

      if (
        is.null(current) ||
          nrow(current) != 1L ||
          !is.na(current$end_at)
      ) {
        return()
      }

      ended_session <- current |>
        dplyr::mutate(end_at = as.POSIXct(Sys.time(), tz = "UTC"))

      store_session(ended_session)
    })

    list(
      last_saved_session = shiny::reactive(last_saved_session()),
      session_init_counter = shiny::reactive(session_init_counter())
    )
  })
}
