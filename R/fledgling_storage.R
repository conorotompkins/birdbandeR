open_fledgling_storage <- function(path) {
  is_new_database <- !file.exists(path)
  storage <- sqlite_storage(path)
  on.exit(
    if (DBI::dbIsValid(storage$con)) DBI::dbDisconnect(storage$con),
    add = TRUE
  )

  if (is_new_database) {
    create_sqlite_schema(storage)
  }

  mismatches <- check_schema(storage)
  if (nrow(mismatches) > 0L) {
    mismatch_messages <- purrr::pmap_chr(
      mismatches,
      function(table, field, problem, expected, actual) {
        switch(
          problem,
          missing_table = paste0("Table `", table, "` is missing."),
          missing_field = paste0(
            "Field `",
            table,
            ".",
            field,
            "` is missing."
          ),
          type_mismatch = paste0(
            "Field `",
            table,
            ".",
            field,
            "` has SQLite type `",
            actual,
            "`; expected `",
            expected,
            "`."
          )
        )
      }
    )

    rlang::abort(c(
      "Cannot start Fledgling with an incompatible SQLite schema.",
      stats::setNames(mismatch_messages, rep("*", length(mismatch_messages))),
      i = paste(
        "Migrate or restore the SQLite schema explicitly,",
        "then restart Fledgling."
      )
    ))
  }

  on.exit(NULL, add = FALSE)
  storage
}
