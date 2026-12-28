# birdbandeR
A repo for maintaining a front-end data entry and validation system for bird banding operations. The front-end is agnostic to the back-end. The back-end could run locally or in the cloud, and could be file-based or a SQL database. The front-end is parametrized to allow it to be adopted by any bird banding operation.

## Architecture

See [design/architecture.md](design/architecture.md) for the system architecture, constraints, and open decisions.

## Fledgling local example app

Fledgling assembles the session, record-entry, and record-list modules into a small local app backed by SQLite. It requires no login, external service, or runtime internet access.

After installing the package, launch it with:

```r
Sys.setenv(FLEDGLING_USER = "Your name")
shiny::runApp(system.file("fledgling", package = "birdbandeR"))
```

`FLEDGLING_USER` sets the local identity stored in `created_by`; it defaults to the system username. Data is stored in `fledgling.sqlite` under `tools::R_user_dir("birdbandeR", "data")`. To use a different database, set `FLEDGLING_SQLITE_PATH` to its full path before launching.

Create a session, enter and save a record, and use the saved-session selector to review the data. After stopping and relaunching the app, select the session again to read back its metadata and records.

Fledgling currently covers only the minimal local workflow. Media, recaptures, net management, sync, Postgres, and authentication are outside this example's current scope.

## Workflow:

### Define Banding Operation

1. Master Bander defines organization name, banding locations, personnel
    * Can be updated at any time ("Operation settings") 
2. Master Bander defines data validation settings
     * https://github.com/conorotompkins/birdbandeR/issues/33
     * Can be updated at any time ("Data validation settings")
  
### Band birds

1. Arrive at banding location
2. Deploy nets as quickly as possible
4. Define banding session
    *  https://github.com/conorotompkins/birdbandeR/issues/1
*  Mark nets as deployed in "Net Manager" interface
    * https://github.com/conorotompkins/birdbandeR/issues/53
2. Check nets and retrieve birds
    * Happens every ~30 minutes. Nets are checked in the same order every time
3. Enter banding data
    * Each bird is banded with a unique banding number. Bands are issued in strings, and are arranged on the string in a sequence that rolls over after a set number of bands. The app UI needs to handle this banding number sequence logic
        * https://github.com/conorotompkins/birdbandeR/issues/43
    * Is bird a recapture or not? (issue for forking path)
        * If not recapture
            * Enter measurement data
                * https://github.com/conorotompkins/bird_banding_ui/issues/2
        * If recapture, enter recapture data entry mode
            * https://github.com/conorotompkins/birdbandeR/issues/51
4. Validate data during data entry
    * The UI will read from the data validation configuration file and check that each field matches the expectations
    * https://github.com/conorotompkins/bird_banding_ui/issues/34
5. Save banding record
6. End session
7. Generate daily summary
