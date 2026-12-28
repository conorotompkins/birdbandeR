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
    shiny::h4("Create session"),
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
  session$userData$storage <- birdbandeR::sqlite_storage(sqlite_path)
  storage <- session$userData$storage
  birdbandeR::create_sqlite_schema(storage)

  shiny::onSessionEnded(function() {
    if (DBI::dbIsValid(storage$con)) {
      DBI::dbDisconnect(storage$con)
    }
  })

  active_session <- shiny::reactiveVal(NULL)

  saved_session <- birdbandeR::session_server(
    "session",
    storage = storage,
    created_by = created_by
  )

  sessions <- shiny::reactive({
    saved_session()
    birdbandeR::list_sessions(storage)
  })

  shiny::observe({
    stored_sessions <- sessions()
    session_ids <- stored_sessions$session_id

    choices <- if (nrow(stored_sessions) == 0L) {
      NULL
    } else {
      stats::setNames(
        session_ids,
        paste0(stored_sessions$session_name, " (", session_ids, ")")
      )
    }

    new_session <- saved_session()
    selected <- if (!is.null(new_session)) {
      new_session$session_id
    } else {
      shiny::isolate(active_session())
    }

    if (length(session_ids) == 0L) {
      selected <- NULL
    } else if (is.null(selected) || !selected %in% session_ids) {
      selected <- session_ids[[1]]
    }

    shiny::updateSelectInput(
      session,
      "active_session",
      choices = choices,
      selected = selected
    )

    active_session(selected)
  })

  shiny::observeEvent(
    input$active_session,
    {
      active_session(
        if (nzchar(input$active_session)) input$active_session else NULL
      )
    },
    ignoreNULL = FALSE
  )

  output$selected_session <- shiny::renderTable({
    shiny::req(active_session())
    sessions() |>
      dplyr::filter(session_id == active_session())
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
