#' Describe the reference database schema
#'
#' Returns the fields, labels, R types, SQLite types, and required status for
#' banding sessions and records.
#'
#' @return A list with `session` and `record` tibbles. Each tibble describes
#'   the fields in its corresponding database table.
#' @export
reference_schema <- function() {
  list(
    session = tibble::tibble(
      field = c(
        "session_id",
        "session_name",
        "location",
        "bander",
        "session_notes",
        "start_at",
        "end_at",
        "created_at",
        "updated_at",
        "created_by"
      ),
      label = c(
        "Session ID",
        "Session name",
        "Location",
        "Bander",
        "Session notes",
        "Started at",
        "Ended at",
        "Created at",
        "Updated at",
        "Created by"
      ),
      r_type = c(
        "character", # session_id
        "character", # session_name
        "character", # location
        "character", # bander
        "character", # session_notes
        "POSIXct", # start_at
        "POSIXct", # end_at
        "POSIXct", # created_at
        "POSIXct", # updated_at
        "character" # created_by
      ),
      sqlite_type = c(
        "TEXT", # session_id
        "TEXT", # session_name
        "TEXT", # location
        "TEXT", # bander
        "TEXT", # session_notes
        "TEXT", # start_at
        "TEXT", # end_at
        "TEXT", # created_at
        "TEXT", # updated_at
        "TEXT" # created_by
      ),
      required = c(
        TRUE, # session_id
        TRUE, # session_name
        TRUE, # location
        TRUE, # bander
        FALSE, # session_notes
        TRUE, # start_at
        FALSE, # end_at
        TRUE, # created_at
        TRUE, # updated_at
        TRUE # created_by
      )
    ),
    record = tibble::tibble(
      field = c(
        "record_id",
        "session_id",
        "net_id",
        "captured_at",
        "retriever",
        "band_number",
        "species_code",
        "wing_chord",
        "tarsus",
        "weight",
        "notes",
        "created_at",
        "updated_at",
        "created_by"
      ),
      label = c(
        "Record ID",
        "Session ID",
        "Net",
        "Captured at",
        "Retriever",
        "Band number",
        "Species code",
        "Wing chord",
        "Tarsus",
        "Weight",
        "Notes",
        "Created at",
        "Updated at",
        "Created by"
      ),
      r_type = c(
        "character", # record_id
        "character", # session_id
        "character", # net_id
        "POSIXct", # captured_at
        "character", # retriever
        "character", # band_number
        "character", # species_code
        "double", # wing_chord
        "double", # tarsus
        "double", # weight
        "character", # notes
        "POSIXct", # created_at
        "POSIXct", # updated_at
        "character" # created_by
      ),
      sqlite_type = c(
        "TEXT", # record_id
        "TEXT", # session_id
        "TEXT", # net_id
        "TEXT", # captured_at
        "TEXT", # retriever
        "TEXT", # band_number
        "TEXT", # species_code
        "REAL", # wing_chord
        "REAL", # tarsus
        "REAL", # weight
        "TEXT", # notes
        "TEXT", # created_at
        "TEXT", # updated_at
        "TEXT" # created_by
      ),
      required = c(
        TRUE, # record_id
        TRUE, # session_id
        TRUE, # net_id
        TRUE, # captured_at
        TRUE, # retriever
        TRUE, # band_number
        TRUE, # species_code
        FALSE, # wing_chord
        FALSE, # tarsus
        FALSE, # weight
        FALSE, # notes
        TRUE, # created_at
        TRUE, # updated_at
        TRUE # created_by
      )
    )
  )
}
