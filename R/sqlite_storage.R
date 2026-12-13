sqlite_storage <- function(path) {
  con <- DBI::dbConnect(RSQLite::SQLite(), dbname = path)
  DBI::dbExecute(con, "PRAGMA foreign_keys = ON")
  structure(
    list(con = con),
    class = "sqlite_storage"
  )
}
