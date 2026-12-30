library(dplyr)

test_that("reference_schema returns the correct session fields", {
  expect_identical(
    reference_schema()$session$field,
    c(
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
    )
  )

  expect_identical(
    reference_schema()$record$field,
    c(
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
    )
  )
})

test_that("R/SQLite type mappings are correct", {
  expect_identical(
    reference_schema()$session$r_type,
    c(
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
    )
  )

  expect_identical(
    reference_schema()$session$sqlite_type,
    c(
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
    )
  )

  expect_identical(
    reference_schema()$record$r_type,
    c(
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
    )
  )

  expect_identical(
    reference_schema()$record$sqlite_type,
    c(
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
    )
  )
})

test_that("schema required field statuses are correct", {
  expect_identical(
    reference_schema()$session$required,
    c(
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
  )

  expect_identical(
    reference_schema()$record$required,
    c(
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
})

test_that("field names are unique within each table", {
  expect_equal(anyDuplicated(reference_schema()$session$field), 0L)

  expect_equal(anyDuplicated(reference_schema()$record$field), 0L)
})

test_that("UUIDs and timestamps other than end_at are required", {
  expect_equal(
    reference_schema()$session |>
      filter(
        ((r_type == "POSIXct" & field != "end_at") | field == "session_id"),
        required == FALSE
      ) |>
      nrow(),
    0
  )

  expect_equal(
    reference_schema()$record |>
      filter(
        (r_type == "POSIXct" | field %in% c("record_id", "session_id")),
        required == FALSE
      ) |>
      nrow(),
    0
  )
})

test_that("label values are present and not empty", {
  expect_equal(
    reference_schema()$session |>
      filter(is.na(label) | label == "") |>
      nrow(),
    0
  )

  expect_equal(
    reference_schema()$record |>
      filter(is.na(label) | label == "") |>
      nrow(),
    0
  )
})
