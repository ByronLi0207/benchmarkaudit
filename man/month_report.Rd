\name{audit_month}
\alias{audit_month}
\title{Review a Monthly Health Release}
\usage{
audit_month(counties, states, output, sources = NULL, review = NULL, signoff = FALSE,
            replicates = FALSE, state_names = NULL, title = NULL, keep_empty_columns = FALSE)
}
\arguments{
  \item{counties}{Path to a UTF-8 CSV with one row per county and group.}
  \item{states}{Path to a UTF-8 CSV with one row per state and group, including
  the survey design notes.}
  \item{output}{Path for one report. Use a \file{.csv} or \file{.md} extension.}
  \item{sources}{Optional path to a UTF-8 CSV with reviewer-confirmed sources.
  Supply the group keys and a \code{SOURCE} column to write a release table.
  Add an optional \code{EVIDENCE} column for a source or review reference.}
  \item{review}{Optional path to a monthly review CSV from the same inputs.
  Supply it instead of \code{sources} to make a source choices table.}
  \item{signoff}{Set to \code{TRUE} with \code{sources} to require signoff
  fields for each selected source and record them in the release.}
  \item{replicates}{Set to \code{TRUE} for matched ACS variance replicate counts
  in both inputs. Use the same setting for review, source choices and release.}
  \item{state_names}{Optional path to a UTF-8 CSV with \code{STATEFP} and
  \code{STATE_NAME}. A Markdown review or release displays the name with its
  original FIPS key. An unmapped key appears on its own.}
  \item{title}{Optional one-line title for a Markdown review or release.}
  \item{keep_empty_columns}{Set to \code{TRUE} to retain every column in a
  monthly review CSV based on input margins, including columns with no values.}
}
\description{
Compare county sums with state health estimates in people. Record the model
choice and open review checks in one report. With confirmed sources, prepare
a table of counts and uncertainty for publication.
}
\details{
Both inputs use \code{PERIOD}, \code{STATEFP}, \code{GEOID},
\code{INDICATOR}, \code{UNIVERSE}, \code{ESTIMATE_N} and \code{MOE90_N}.
The group keys are \code{PERIOD}, \code{STATEFP}, \code{INDICATOR} and
\code{UNIVERSE}. Geographic IDs are kept as text. Use year and month as
\code{YYYY-MM}, or dates as \code{YYYY-MM-DD}, \code{YYYY/MM/DD} or
\code{MM/DD/YYYY}. Equivalent dates match.

The state table adds \code{COUNTY_CALIBRATED} (\code{yes}, \code{no},
\code{unknown}), \code{COUNTY_ERROR_ASSUMPTION} (\code{uncorrelated},
\code{correlated}, \code{unknown}), \code{COUNTY_ERROR_BASIS}, \code{RADIUS}
and \code{RADIUS_BASIS}. Blank assessments count as unknown. The basis fields
record the source of the county error assessment and the overlap bound.
Radius 1 uses the full range. Each group needs at least one positive county
margin and a positive state margin.

Header case and surrounding spaces are ignored. Blank rows are skipped.
Standard headers take precedence over aliases. When a standard header is
absent, keep only one of its aliases.
Quote thousands separators and use a decimal point. Estimates and margins
are in people. The calculation uses 90\% input margins and 95\% output
intervals. It assumes zero covariance between county errors.

The console reports the review count and output path. The report lists the
groups and their open checks. The review CSV includes the design notes. The
modeled county sum standard error assumes zero covariance between county
errors. The Markdown table shows the keys, model results and open checks.

For a release table, use one source row per group. Choose \code{published state}
to keep the state count and its 90\% margin of error. Choose \code{model} for
a group with no open model checks. Model counts are rounded to people and
95\% interval bounds are rounded outward. If a model interval extends below
zero, the release table shows 0 as the lower bound and explains the adjustment
in \code{Next step}. Leave the source blank or omit a group to show its keys
and next step with empty figures. If model checks are open, the next step lists
them. Otherwise, it asks the reviewer to choose a source. Evidence references
appear for both confirmed and pending groups.
By default, review CSVs omit columns with no values. Release CSVs keep a fixed set of
columns and leave unused fields blank. The release Markdown uses state FIPS
as the state key. The release CSV also keeps the original state GEOID.

The source choices CSV shows the published state count and 90\% margin of
error, model count and 95\% bounds where available, and the next step for each
group. Fill in \code{source} and \code{Evidence} and pass the CSV as
\code{sources}. Keep the four group keys and the input checksums. Choose
Markdown output for a compact view of the candidates.

A signed release requires \code{Evidence}, \code{Reviewer}, \code{Confirmed on}
and \code{Input version} on each row with a selected source. Enter a full
date and a version label for the county and state files. When the source
choices file includes reviewed input checksums, they must match both input
files. The signed Markdown keeps shared signoff fields and file checksums
above the table. The signed CSV includes each selected row's signoff fields
and gives the input checksums once. The signed CSV keeps the same columns
when signoff fields are blank.

Monthly inputs also accept \code{release_month}, \code{state_fips},
\code{county_fips} (or \code{state_geoid} in the state file), \code{measure},
\code{population}, \code{count_people} and \code{margin90_people} for the seven
common monthly columns in the same order. The source table accepts the same
group key aliases. Use a header-only source file when all groups are pending.

With \code{replicates = TRUE}, use \code{Var_Rep1} through \code{Var_Rep80}
in both inputs. The count and margin columns also accept \code{ESTIMATE}
and \code{MOE}. The five state model design fields are optional. For each
group the county count and each county replicate column are summed. The
90\% design margin uses the ACS variance factor 4/80 and multiplier 1.645.
The report recommends the published state estimate when the two full
estimates and all 80 replicates agree, the estimates and margins are
positive, and the published and design state margins agree within 0.5 people.
For other groups the report gives a check to complete.

The replicate source choices CSV includes \code{source}, \code{Evidence}
and the three other signoff fields. Fill in these fields to confirm selected
rows. Use \code{published state} or leave the source blank. The signed release
keeps the original published margin and includes the design finding as evidence
when the replicates support that source. Other unused columns are omitted.
}
\value{
Invisibly returns a data frame with one row per group in state file order.
The review data include the original state keys, modeled results, units,
parameters and open checks. The release data include the keys, release
status, confirmed source, count, uncertainty, next step and evidence reference.
Source choices include the group keys, candidate figures, next step and fields
to fill in. A signed release also includes the recorded signoff fields.
}
\seealso{\code{\link{audit_row}()} for review notes on a single result.}
