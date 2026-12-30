# Shared by all scripts: paths, and running R with a library path of its own. Base R only.

work <- Sys.getenv("TOUCHSTONE_EXP_WORK")
exp_dir <- Sys.getenv("EXP_DIR")
stopifnot(nzchar(work), nzchar(exp_dir))

codename <- sub(".*=", "", grep("^VERSION_CODENAME=", readLines("/etc/os-release"), value = TRUE))
# Current packages as binaries, and the state of CRAN shortly before cli 3.6.1 was released, as sources.
repos_current <- c(CRAN = sprintf("https://packagemanager.posit.co/cran/__linux__/%s/2026-12-29", codename))
repos_snapshot <- c(CRAN = "https://packagemanager.posit.co/cran/2023-03-01")

lib <- function(name) file.path(work, "lib", name)
repo <- function(name) file.path(work, "repo", name)

base_pkgs <- rownames(installed.packages(.Library))

heading <- function(...) cat("\n## ", ..., "\n\n", sep = "")

# Run `code` in a fresh R process that sees only `libs` and the library of R itself.
# `prototype` loads touchstone and replaces its functions, `shared` separates the libraries.
run_r <- function(code, libs, wd = work, prototype = FALSE, shared = NULL, env = character(), repos = repos_current) {
  file <- tempfile(fileext = ".R")
  writeLines(c(
    sprintf("options(repos = %s, width = 100)", paste(deparse(repos), collapse = "")),
    if (prototype) sprintf("source(%s)", deparse(file.path(exp_dir, "prototype", "prototype.R"))),
    code
  ), file)
  old <- setwd(wd)
  on.exit(setwd(old))
  env <- c(
    paste0("R_LIBS=", shQuote(paste(libs, collapse = ":"))),
    if (!is.null(shared)) paste0("TOUCHSTONE_LIB_SHARED=", shQuote(paste(shared, collapse = ":"))),
    env
  )
  out <- suppressWarnings(
    system2(file.path(R.home("bin"), "Rscript"), c("--no-environ", shQuote(file)), stdout = TRUE, stderr = TRUE, env = env)
  )
  status <- attr(out, "status")
  list(out = as.vector(out), status = if (is.null(status)) 0L else status)
}

refs <- c("GITHUB_BASE_REF=main", "GITHUB_HEAD_REF=slow")

must <- function(res) {
  if (res$status != 0) stop("The process failed:\n", paste(res$out, collapse = "\n"), call. = FALSE)
  invisible(res)
}

# The first error with the lines after it, or else the end of the output.
show <- function(res, n = 6) {
  out <- res$out[nzchar(trimws(res$out))]
  start <- grep("^Error", out)
  out <- if (length(start)) utils::head(out[start[[1]]:length(out)], n) else utils::tail(out, n)
  if (length(out)) cat(paste0("    ", out), sep = "\n")
  cat("    exit status: ", res$status, "\n", sep = "")
}

# The table of the comment on the pull request
show_table <- function(path) {
  file <- file.path(path, "touchstone", "pr-comment", "info.txt")
  if (file.exists(file)) cat(paste0("    ", grep("^\\|", readLines(file), value = TRUE)), sep = "\n")
}

# Runs touchstone/script.R of a repository as the action does, from a clean touchstone directory.
run_touchstone <- function(pkg, libs, ..., path = repo(pkg)) {
  unlink(file.path(path, "touchstone", c("lib", "records", "plots", "pr-comment")), recursive = TRUE)
  run_r('touchstone::run_script("touchstone/script.R")', libs, wd = path, ..., env = refs)
}

records <- function(path, name) {
  files <- list.files(file.path(path, "touchstone", "records", name), full.names = TRUE)
  do.call(rbind, lapply(files, read.table, header = TRUE))
}

ms <- function(x, digits = 2) formatC(x * 1000, format = "f", digits = digits)

# A repository for any installed package without its sources: the libraries of both branches hold a copy of it,
# branch_install() is told to skip the installation, and the rest of the script runs as usual.
each_repo <- function(pkg) {
  path <- file.path(work, "each", pkg, pkg)
  unlink(dirname(path), recursive = TRUE)
  for (branch in c("main", "slow")) {
    dir.create(file.path(path, "touchstone", "lib", branch), recursive = TRUE)
    file.copy(file.path(lib("touchstone"), pkg), file.path(path, "touchstone", "lib", branch), recursive = TRUE)
  }
  writeLines(c(paste("Package:", pkg), "Version: 1.0"), file.path(path, "DESCRIPTION"))
  writeLines("touchstone", file.path(path, ".gitignore"))
  writeLines(
    c(
      "options(touchstone.skip_install = TRUE)",
      "touchstone::branch_install()",
      sprintf("touchstone::benchmark_run(load = loadNamespace(%s), n = 2)", deparse(pkg)),
      "touchstone::benchmark_analyze()"
    ),
    file.path(path, "touchstone", "script.R")
  )
  git <- function(...) stopifnot(system2("git", c("-C", shQuote(path), ...), stdout = FALSE) == 0)
  git("init", "-b", "main")
  git("add", "-A")
  git("-c", "user.name=experiment", "-c", "user.email=experiment@example.com", "commit", "-m", "main")
  git("branch", "slow")
  path
}

in_parallel <- function(x, fun, export = character()) {
  cl <- parallel::makeCluster(4)
  on.exit(parallel::stopCluster(cl))
  parallel::clusterEvalQ(cl, source(file.path(Sys.getenv("EXP_DIR"), "common.R")))
  parallel::clusterExport(cl, export)
  parallel::clusterApplyLB(cl, x, fun)
}

say <- function(title, pkgs) cat(title, " (", length(pkgs), "): ", paste(pkgs, collapse = ", "), "\n\n", sep = "")
