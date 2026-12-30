schema_metadata <- function(storage) {
  DBI::dbGetQuery(
    storage$con,
    "SELECT type, name, tbl_name, sql
     FROM sqlite_master
     WHERE name NOT LIKE 'sqlite_%'
     ORDER BY name"
  )
}
