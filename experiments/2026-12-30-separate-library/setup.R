# Builds the libraries and the repositories that the other scripts use.
source(file.path(Sys.getenv("EXP_DIR"), "common.R"))
options(Ncpus = 4L, timeout = 600)

db <- available.packages(repos = repos_current)
db_snapshot <- available.packages(repos = repos_snapshot)
hard <- c("Depends", "Imports", "LinkingTo")
deps_of <- function(pkgs, db, recursive = TRUE) {
  setdiff(unlist(tools::package_dependencies(pkgs, db, hard, recursive = recursive)), base_pkgs)
}
install <- function(pkgs, name, repos = repos_current) {
  dir.create(lib(name), recursive = TRUE, showWarnings = FALSE)
  old <- .libPaths()
  on.exit(.libPaths(old))
  .libPaths(lib(name))
  pkgs <- setdiff(pkgs, rownames(installed.packages(lib(name))))
  if (length(pkgs)) install.packages(pkgs, lib = lib(name), repos = repos, quiet = TRUE)
  stopifnot(pkgs %in% rownames(installed.packages(lib(name))))
}
copy <- function(from, to) stopifnot(system2("cp", c("-a", shQuote(lib(from)), shQuote(lib(to)))) == 0)

unlink(file.path(work, c("lib", "repo", "src")), recursive = TRUE)
src <- file.path(work, "src")
dir.create(src)
dir.create(file.path(work, "repo"))

# touchstone from this checkout, with what benchmark_analyze() needs
root <- normalizePath(file.path(exp_dir, "..", ".."))
touchstone <- file.path(src, "touchstone")
dir.create(touchstone)
system(paste("git -C", shQuote(root), "archive HEAD | tar -x -C", shQuote(touchstone)))
desc <- read.dcf(file.path(touchstone, "DESCRIPTION"), "Imports")
imports <- trimws(gsub("\\(.*?\\)", "", strsplit(desc, ",")[[1]]))
tree <- c(imports, "dplyr", "ggplot2", "glue")
tree <- sort(unique(c(tree, deps_of(tree, db))))
install(tree, "touchstone")
stopifnot(system2(
  file.path(R.home("bin"), "R"), c("CMD", "INSTALL", "--no-test-load", "-l", shQuote(lib("touchstone")), shQuote(touchstone)),
  env = paste0("R_LIBS=", shQuote(lib("touchstone"))), stdout = FALSE
) == 0)
writeLines(tree, file.path(work, "tree.txt"))

# What touchstone's own tests need on top
install(setdiff(c("testthat", "usethis", "openssl", "mockery", "styler", "knitr", "rmarkdown"), tree), "tests")

# One library for everything, as in the action today, before and after `Remove global installation`
for (pkg in c("pillar", "cli", "gtable")) {
  with <- paste0("ci-with-", pkg)
  without <- paste0("ci-without-", pkg)
  copy("touchstone", with)
  install(c(pkg, deps_of(pkg, db)), with)
  copy(with, without)
  unlink(file.path(lib(without), pkg), recursive = TRUE)
}

# The dependencies of the benchmarked package only
dir.create(lib("shared-cli"))
install(deps_of("pillar", db), "shared-pillar")
install(deps_of("pillar", db_snapshot), "shared-snapshot", repos_snapshot)

# Two branches: `slow` sleeps for 50 ms in one function
make_repo <- function(name, pkg, db, repos, fun, script) {
  path <- repo(name)
  tar <- download.packages(pkg, src, available.packages(repos = sub("/__linux__/[^/]*", "", repos), type = "source"),
    repos = sub("/__linux__/[^/]*", "", repos), type = "source", quiet = TRUE
  )[1, 2]
  untar(tar, exdir = file.path(src, name), tar = Sys.which("tar"), extras = "--no-same-owner")
  file.rename(file.path(src, name, pkg), path)
  git <- function(...) stopifnot(system2("git", c("-C", shQuote(path), ...), stdout = FALSE, stderr = FALSE) == 0)
  dir.create(file.path(path, "touchstone"))
  writeLines(script, file.path(path, "touchstone", "script.R"))
  writeLines(c("*", "!script.R"), file.path(path, "touchstone", ".gitignore"))
  git("init", "-b", "main")
  git("config", "user.name", "experiment")
  git("config", "user.email", "experiment@example.com")
  git("add", "-A", "-f")
  git("commit", "-m", "main")
  git("checkout", "-b", "slow")
  found <- FALSE
  for (file in list.files(file.path(path, "R"), full.names = TRUE)) {
    lines <- readLines(file)
    start <- grep(paste0("^", fun, " <- function\\("), lines)
    if (length(start) == 1L) {
      brace <- start - 1L + grep("\\{$", lines[start:length(lines)])[[1]]
      writeLines(append(lines, "  Sys.sleep(0.05)", brace), file)
      found <- TRUE
    }
  }
  stopifnot(found)
  git("commit", "-a", "-m", "slow")
  git("checkout", "main")
}
script <- function(name, before, expr, n = 10) {
  c(
    "touchstone::branch_install()",
    "touchstone::benchmark_run(",
    sprintf("  expr_before_benchmark = %s,", before),
    sprintf("  %s = %s,", name, expr),
    sprintf("  n = %d", n),
    ")",
    "touchstone::benchmark_analyze()"
  )
}
make_repo("pillar", "pillar", db, repos_current, "pillar", script("pillar", "library(pillar)", "pillar(1:3)"))
make_repo("cli", "cli", db, repos_current, "ansi_nchar", script("nchar", "library(cli)", 'ansi_nchar("abc")'))
make_repo("gtable", "gtable", db, repos_current, "gtable", script("gtable", "library(gtable)", "gtable()"))
make_repo("snapshot", "pillar", db_snapshot, repos_snapshot, "pillar", script("pillar", "library(pillar)", "pillar(1:3)"))

versions <- function(name) {
  ip <- installed.packages(lib(name))
  paste(ip[, "Package"], ip[, "Version"], collapse = ", ")
}
cat(R.version.string, "\n", utils::osVersion, "\n", sep = "")
cat("Processors: ", parallel::detectCores(), "\n", sep = "")
cat("Date: ", format(Sys.Date()), "\n", sep = "")
for (name in c("touchstone", "shared-pillar", "shared-snapshot")) {
  heading("Library `", name, "`")
  cat(strwrap(versions(name), 120), sep = "\n")
}
