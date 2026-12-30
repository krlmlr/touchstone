# The process that is measured. Base R only: whatever this file loads, the benchmark sees.
# Called as `Rscript --vanilla worker.R job.rds result.rds` with R_LIBS set to the library of the branch and the shared library.

local({
  args <- commandArgs(trailingOnly = TRUE)
  job <- readRDS(args[[1]])
  options(job$options)

  # path_pinned_asset(), for the expressions and for files that they source.
  # The library path has a stub of touchstone, a package without dependencies that has only this function.
  if (identical(job$assets, "stub")) {
    library("touchstone", character.only = TRUE, warn.conflicts = FALSE)
  } else if (!is.null(job$assets)) {
    # Only for the comparison in f-compat.R: the function alone, not as a package
    sys.source(job$stand_in, attach(NULL, name = "touchstone:worker"))
  }

  time_once <- function(expr, env) {
    start <- Sys.time()
    eval(expr, env)
    as.numeric(Sys.time()) - as.numeric(start)
  }

  # Load what the package imports, not the package itself. Today, touchstone has loaded a part of it by accident, see e-preload.R.
  desc <- file.path(job$lib_branch, job$package, "DESCRIPTION")
  if (!isFALSE(job$preload) && file.exists(desc)) {
    imports <- unlist(strsplit(read.dcf(desc, c("Depends", "Imports")), ","))
    imports <- setdiff(trimws(sub("\\(.*", "", imports[!is.na(imports)])), c("R", ""))
    for (pkg in imports) requireNamespace(pkg, quietly = TRUE)
  }

  env <- new.env(parent = globalenv())
  phase <- "expr_before_benchmark"
  overhead <- NA_real_
  calls <- NULL
  result <- tryCatch(
    withCallingHandlers(
      {
        eval(job$before, env)
        # Loading packages leaves garbage; without this, the benchmark pays for collecting it, see e-clock.R.
        gc()
        # Loads and compiles what the clock needs, brings it back into the cache after gc(), and measures its overhead.
        for (i in 1:3) overhead <- time_once(NULL, env)
        phase <- "benchmark"
        list(elapsed = time_once(job$expr, env))
      },
      error = function(e) {
        n <- length(sys.calls())
        # Without the frames of this file at the top and of the handler at the bottom
        calls <<- vapply(sys.calls()[seq_len(n)], function(x) deparse(x, nlines = 1L)[[1L]], "")
      }
    ),
    error = function(e) {
      ours <- max(which(grepl("^eval\\((job\\$before|expr), env\\)", calls)), 0L)
      calls <- calls[-seq_len(ours)]
      calls <- calls[!grepl("^(eval\\(|\\.handleSimpleError|h\\(simpleError|\\(function \\(e\\))", calls)]
      list(error = list(message = conditionMessage(e), class = class(e), calls = calls, phase = phase))
    }
  )

  loaded <- setdiff(loadedNamespaces(), "base")
  path <- vapply(loaded, getNamespaceInfo, "", "path")
  version <- vapply(loaded, getNamespaceVersion, "")
  result$namespaces <- data.frame(package = loaded, version = version, path = path, row.names = NULL)
  result$overhead <- overhead

  # Replaces assert_no_global_installation(): what counts is what was loaded.
  if (is.null(result$error) && job$package %in% loaded) {
    from <- normalizePath(dirname(path[[job$package]]))
    if (from != job$lib_branch) {
      result$error <- list(
        message = paste0("Package '", job$package, "' was loaded from '", from, "', not from the library of the branch."),
        class = "error", calls = character(), phase = "check"
      )
    }
  }

  saveRDS(result, args[[2]])
  if (!is.null(result$error)) quit(status = 1L)
})
