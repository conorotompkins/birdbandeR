library(shiny)
library(tidyverse)
library(arrow)
library(glue)
library(gt)
library(reactable)

server <- function(input, output, session) {
  #fetch session data from storage
  session_data_reader <- fetch_session_data(session = session)

  session_data_reactive <- reactive({
    session_data_reader() |>
      arrange(desc(session_start_time))
  })

  #fetch banding data from storage
  banding_data_reader <- fetch_banding_data(session = session)

  banding_data_reactive <- reactive({
    banding_data_reader()
  })

  #set active session to NA
  active_session <- reactiveVal(NA)

  #create shell for session data
  session_data <- reactiveValues(
    session_id = NA,
    session_start_time = NA,
    session_location = NA,
    session_nets = NA
  )

  session_modal <- renderUI({
    modalDialog(
      title = "Create session",
      textInput(inputId = "session_id", label = "Name", value = "Test session"),
      textInput(
        inputId = "session_start_time",
        label = "Start time",
        value = Sys.time()
      ),
      selectizeInput(
        inputId = "session_location",
        label = "Location",
        choices = c("Hays Woods", "Upper St. Clair", "C")
      ),
      selectizeInput(
        inputId = "session_nets",
        label = "Nets",
        choices = c("A", "B", "C"),
        selected = "A",
        multiple = TRUE
      ),
      actionButton(inputId = "create_session", label = "Create session"),
      footer = modalButton("Close"),
      easyClose = TRUE
    )
  })

  observeEvent(1, {
    showModal(session_modal)
  })

  observeEvent(input$open_session_creator, {
    showModal(session_modal)
  })

  observeEvent(input$create_session, {
    session_data$session_id <- input$session_id
    session_data$session_start_time <- ymd_hms(input$session_start_time)
    session_data$session_location <- input$session_location
    session_data$session_nets <- input$session_nets

    new_session_df <- tibble(
      session_id = session_data$session_id,
      session_start_time = session_data$session_start_time,
      session_location = session_data$session_location,
      session_nets = str_c(session_data$session_nets, collapse = ", ")
    )

    active_session(input$session_id) #set active session upon creation

    write_parquet(
      new_session_df,
      glue("test_data/session_data/{session_data$session_id}.parquet")
    )

    removeModal()
  })

  observeEvent(1, {
    updateTextInput(
      inputId = "session_start_time",
      session = session,
      value = Sys.time()
    )
  })

  session_data_tbl_selected <- reactive(getReactableState(
    "session_data_tbl",
    "selected"
  ))

  observeEvent(session_data_tbl_selected(), {
    x <- session_data_reactive() |>
      collect() |>
      filter(row_number() == session_data_tbl_selected()) |>
      pull(session_id)

    active_session(x)
  })

  output$session_data_tbl <- renderReactable({
    session_data_reactive() |>
      collect() |>
      reactable(selection = "single", onClick = "select")
  })

  output$header_session_id <- renderText({
    glue("Session {active_session()}")
  })

  banding_data_entry <- reactive({
    req(active_session())

    tibble(
      session_id = active_session(),
      net_id = input$net_id,
      time = ymd_hms(input$time),
      bander = input$bander,
      code = input$code,
      band_number = input$band_number,
      species_code = input$species_code,
      hp_age = input$hp_age,
      wrp_age = input$wrp_age,
      molt_location_1 = input$molt_location_1,
      molt_location_2 = input$molt_location_2,
      molt_location_3 = input$molt_location_3,
      molt_location_4 = input$molt_location_4,
      sex = input$sex,
      skull = input$skull,
      bp = input$bp,
      cp = input$cp,
      fat = input$fat,
      b_molt = input$b_molt,
      ff_molt = input$ff_molt,
      molt_score = input$molt_score,
      wing_chord = input$wing_chord,
      tarsus = input$tarsus,
      weight = input$weight,
      status = input$status,
      recapture_year = as.integer(input$recapture_year),
      recapture_month = input$recapture_month,
      recapture_time = ymd_hms(input$recapture_time),
      recapture_location = input$recapture_location,
      recapture_net = input$recapture_net,
      notes = input$notes
    )
  })

  observeEvent(input$save_banding_data, {
    write_parquet(
      banding_data_entry(),
      glue("test_data/banding_data/{active_session()}.parquet")
    )
  })

  output$banding_data_tbl <- renderReactable({
    banding_data_reactive() |>
      collect() |>
      filter(session_id == active_session()) |>
      reactable()
  })

  observeEvent(input$open_banding_form, {
    nav_select(id = "top_level_tabs", "wizard_container_tab")
  })

  switch_page <- function(i) {
    nav_select(id = "wizard_form_tab", selected = paste0("Page ", i))
  }

  #can i manage wizard pages with input$wizard_form_tab?
  observeEvent(input$select_page_1, switch_page(1))
  observeEvent(input$select_page_2, switch_page(2))

  # current_tab_r <- reactive(input$wizard_form_tab)

  # output$current_tab <- renderText({
  #   current_tab_r()
  #})
}
