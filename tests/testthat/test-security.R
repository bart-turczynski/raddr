# OSS Index dependency vulnerability audit (Sonatype Guide), in seor's shape
# (seor tests/testthat/test-security.R; SEOR-lavybtkr).
#
# `guide_audit_description()` (helper-guide.R) resolves the DESCRIPTION and
# audits the package's hard dependencies against Sonatype Guide's OSS Index
# compatibility endpoint. Until SEOR-xrxmvpnd this file called
# oysteR::audit_description(), whose CRAN release (0.1.4) is fixed to the OSS
# Index endpoint Sonatype shuts down on 2026-12-31; the helper builds the same
# set of components. It is a network test that requires the credentials
# OSSINDEX_USER / OSSINDEX_TOKEN (a Guide personal access token): the API
# rejects unauthenticated requests with HTTP 401.
#
# Scope: hard dependencies only -- `Depends` + `Imports`, never `Suggests`.
# The audit once ran through `oysteR::expect_secure()`, which also audits
# `Suggests` and so drags in the dev tooling's own trees (oysteR's reaches
# `curl` through httr): the gate would fail on a vulnerability in the auditor
# rather than in anything a user of raddr installs. A package's security
# posture is what it makes users install, so the audit passes the narrower
# `fields`, and names the CRAN mirror whose metadata expands the closure
# (`repos`).
#
# WHERE THIS RUNS, AND WHY THE PRECONDITIONS ARE NOT ALWAYS SKIPS. Everywhere
# ordinary -- a local `testthat::test_local()`, `R CMD check` -- a missing
# precondition is a skip: a developer without OSS Index credentials is not a
# security regression. In the one place that exists to run this audit, the
# `security-audit` CI job, it is not: a job that skips and reports success has
# audited nothing (PUNY-rsxtbbln, SEOR-fkvlzltx). That job sets
# OSSINDEX_AUDIT_REQUIRED=true, and under that flag every precondition below
# becomes a hard failure naming what is missing. The flag is set by the
# fleet-ci template's `security-audit` job (pinned in `.gitlab-ci.yml`) and
# nowhere else. Every other template job drops the credentials, so the test
# skips there. raddr's own `x-floor` keeps them, but its rcmdcheck call leaves
# NOT_CRAN unset, so `skip_on_cran()` skips the test there.
#
# NOTE ON THE LOCAL GATE. `.fleet-ci.yml`'s `exclude_tests` drops this file
# from the T1 gate, whose R CMD check runs with NOT_CRAN=true and fails on a
# skip it does not allow: a developer without credentials would otherwise be
# blocked, and this audit is the scheduled `security-audit` job's to run. The
# offline allow-list tests are in test-security-allowlist.R, which the gate
# runs through scripts/check-audit-tests.R.

test_that("hard dependencies report only allow-listed OSS Index advisories", {
  # The dedicated, credentialed audit job. A precondition it cannot meet is a
  # failure there, never a skip -- see the header.
  required <- identical(Sys.getenv("OSSINDEX_AUDIT_REQUIRED"), "true")
  no_credentials <- Sys.getenv("OSSINDEX_USER") == "" ||
    Sys.getenv("OSSINDEX_TOKEN") == ""

  client <- c("curl", "jsonlite")

  if (required) {
    missing <- client[!vapply(client, requireNamespace, NA, quietly = TRUE)]
    if (length(missing) > 0) {
      stop(
        "OSSINDEX_AUDIT_REQUIRED is set but the audit client's packages ",
        "are not installed (",
        toString(missing),
        "), so this job cannot ",
        "audit anything. Install them or unset the flag; do not let the job ",
        "report success."
      )
    }
    if (no_credentials) {
      stop(
        "OSSINDEX_AUDIT_REQUIRED is set but OSSINDEX_USER / OSSINDEX_TOKEN ",
        "are absent, so Sonatype Guide would reject every request with HTTP ",
        "401 and this job would report success having audited nothing. Add ",
        "both as CI/CD variables (project Settings > CI/CD > Variables); the ",
        "`security-audit` job is the fleet-ci template's, included by ",
        ".gitlab-ci.yml."
      )
    }
    # Deliberately no skip_if_offline() on this path: a network the job cannot
    # reach is the same vacuous green as a credential it does not have, so let
    # the audit attempt the call and fail on the transport error.
  } else {
    skip_on_cran()
    for (package in client) {
      skip_if_not_installed(package)
    }
    skip_if_offline()
    skip_if(
      no_credentials,
      "OSS Index credentials (OSSINDEX_USER / OSSINDEX_TOKEN) not set"
    )
  }

  audit <- guide_audit_description(
    dirname(system.file("DESCRIPTION", package = "raddr")),
    fields = c("Depends", "Imports"),
    repos = c(CRAN = "https://cran.rstudio.com")
  )
  found <- oss_index_reported(audit)
  findings <- oss_index_rule_findings(found, oss_index_allowlist)

  # An audit that resolved nothing is not a clean audit. Without this an empty
  # result satisfies rules A and B vacuously, which is the same green-on-
  # nothing failure the credential guard above exists to stop.
  expect_gt(nrow(audit), 0)

  # Rule A -- an advisory reported and not allow-listed.
  expect_equal(findings$unexpected, character())

  # Rule B -- an allow-listed advisory no longer reported. The list may not
  # over-permit, so a row that has outlived its justification fails here.
  expect_equal(findings$stale, character())

  # Rule C -- drift warns, never fails. See helper-security.R.
  oss_index_warn_drift(found, oss_index_allowlist)
})
