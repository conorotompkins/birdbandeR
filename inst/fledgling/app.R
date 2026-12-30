created_by <- Sys.getenv(
  "FLEDGLING_USER",
  unset = Sys.info()[["user"]]
)

if (
  length(created_by) != 1L ||
    is.na(created_by) ||
    !nzchar(created_by)
) {
  rlang::abort("`FLEDGLING_USER` must be a non-empty string.")
}

sqlite_path <- Sys.getenv(
  "FLEDGLING_SQLITE_PATH",
  unset = file.path(
    tools::R_user_dir("birdbandeR", "data"),
    "fledgling.sqlite"
  )
)

if (length(sqlite_path) != 1L || is.na(sqlite_path) || !nzchar(sqlite_path)) {
  rlang::abort("`FLEDGLING_SQLITE_PATH` must be a non-empty path.")
}

dir.create(dirname(sqlite_path), recursive = TRUE, showWarnings = FALSE)

ui <- bslib::page_sidebar(
  title = "Fledgling",
  fillable = FALSE,
  sidebar = bslib::sidebar(
    shiny::p(paste("Local user:", created_by)),
    shiny::h4("Session"),
    birdbandeR::session_ui("session"),
    shiny::hr(),
    shiny::selectInput(
      "active_session",
      "Active session",
      choices = NULL
    )
  ),
  bslib::card(
    bslib::card_header("Session details"),
    shiny::tableOutput("selected_session")
  ),
  bslib::layout_columns(
    col_widths = c(4, 8),
    bslib::card(
      bslib::card_header("Enter record"),
      birdbandeR::record_entry_ui("record_entry")
    ),
    bslib::card(
      bslib::card_header("Saved records"),
      birdbandeR::record_list_ui("record_list")
    )
  )
)

server <- function(input, output, session) {
  session$userData$storage <- birdbandeR:::open_fledgling_storage(sqlite_path)
  storage <- session$userData$storage

  shiny::onSessionEnded(function() {
    if (DBI::dbIsValid(storage$con)) {
      DBI::dbDisconnect(storage$con)
    }
  })

  active_session <- shiny::reactiveVal(NULL)
  new_session_value <- "__new__"

  sessions <- shiny::reactive({
    session_events$last_saved_session() # set dependency on last_saved_session() for session-list refreshes
    birdbandeR::list_sessions(storage)
  })

  selected_session <- shiny::reactive({
    selected_id <- active_session()
    if (is.null(selected_id)) {
      return(NULL)
    }

    sessions() |>
      dplyr::filter(session_id == selected_id)
  })

  # get most recently saved session and counter
  session_events <- birdbandeR::session_server(
    "session",
    storage = storage,
    selected_session = selected_session,
    created_by = created_by
  )

  # when user initiates a new session, clear the active session
  shiny::observeEvent(
    session_events$session_init_counter(),
    {
      active_session(NULL)
      shiny::updateSelectInput(
        session,
        "active_session",
        selected = new_session_value
      )
    },
    ignoreInit = TRUE
  )

  # synchronize active session dropdown with active_session reactive
  shiny::observe({
    stored_sessions <- sessions()
    session_ids <- stored_sessions$session_id

    choices <- stats::setNames(new_session_value, "New session")
    if (nrow(stored_sessions) > 0L) {
      choices <- c(
        choices,
        stats::setNames(
          session_ids,
          paste0(stored_sessions$session_name, " (", session_ids, ")")
        )
      )
    }

    last_saved_session <- session_events$last_saved_session()
    selected <- if (!is.null(last_saved_session)) {
      last_saved_session$session_id
    } else {
      shiny::isolate(active_session())
    }

    if (length(session_ids) == 0L) {
      selected <- new_session_value
    } else if (is.null(selected) || !selected %in% session_ids) {
      selected <- session_ids[[1]]
    }

    shiny::updateSelectInput(
      session,
      "active_session",
      choices = choices,
      selected = selected
    )

    active_session(if (selected %in% session_ids) selected else NULL)
  })

  # update active_session when dropdown selection changes
  shiny::observeEvent(
    input$active_session,
    {
      active_session(
        if (
          shiny::isTruthy(input$active_session) &&
            !identical(input$active_session, new_session_value)
        ) {
          input$active_session
        } else {
          NULL
        }
      )
    },
    ignoreNULL = FALSE
  )

  output$selected_session <- shiny::renderTable({
    selected <- selected_session()
    shiny::req(selected, nrow(selected) == 1L, cancelOutput = TRUE)

    selected |>
      dplyr::mutate(
        dplyr::across(
          dplyr::where(~ inherits(.x, "POSIXct")),
          ~ format(.x, "%Y-%m-%dT%H:%M:%OSZ", tz = "UTC")
        ),
        status = dplyr::if_else(is.na(end_at), "Open", "Ended"),
        .before = "session_id"
      )
  })

  saved_record <- birdbandeR::record_entry_server(
    "record_entry",
    storage = storage,
    active_session = active_session,
    created_by = created_by
  )

  birdbandeR::record_list_server(
    "record_list",
    storage = storage,
    active_session = active_session,
    refresh = saved_record
  )
}

shiny::shinyApp(ui = ui, server = server)
