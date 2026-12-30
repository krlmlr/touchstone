# F. touchstone's own tests, with the package as it is and with the prototype.
source(file.path(Sys.getenv("EXP_DIR"), "common.R"))

for (prototype in c(FALSE, TRUE)) {
  heading(if (prototype) "Prototype" else "Today")
  tests <- file.path(tempfile(), "testthat")
  dir.create(dirname(tests))
  file.copy(file.path(work, "src", "touchstone", "tests", "testthat"), dirname(tests), recursive = TRUE)
  total <- 0
  # One process per file, as in the parallel tests of touchstone: stubs of one file must not reach the next.
  for (file in dir(tests, "^test-")) {
    res <- must(run_r(c(
      sprintf("res <- testthat::test_file(%s, package = 'touchstone', load_package = 'installed', reporter = 'silent')", deparse(file.path(tests, file))),
      "df <- as.data.frame(res)",
      "cat('\\nCOUNTS', nrow(df), sum(df$nb), sum(df$failed), sum(df$error), sum(df$skipped), '\\n')",
      "for (r in res) for (x in r$results) if (inherits(x, c('expectation_failure', 'expectation_error', 'expectation_skip')))",
      "  cat('RESULT', r$file, '|', r$test, '|', gsub('\\n', ' ', conditionMessage(x)), '\\n')"
    ), c(lib("touchstone"), lib("tests")), prototype = prototype, env = "NOT_CRAN=true"))
    counts <- as.numeric(strsplit(trimws(sub("COUNTS", "", grep("^COUNTS", res$out, value = TRUE))), " ")[[1]])
    total <- total + counts
    writeLines(sub("^RESULT ", "- ", grep("^RESULT", res$out, value = TRUE)))
  }
  cat("\n", paste(total, c("tests", "expectations", "failures", "errors", "skipped"), collapse = ", "), "\n", sep = "")
}
