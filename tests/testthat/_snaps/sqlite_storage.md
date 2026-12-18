# `session_id`, `created_at`, and `created_by` are immutable

    Code
      upsert_record(storage, result_updated)
    Condition
      Error in `upsert_record()`:
      ! Cannot update immutable record fields: session_id, created_at, created_by

