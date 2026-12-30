# Replaces functions of the installed touchstone from outside. The bodies are what R/ would contain.
# TOUCHSTONE_LIB_SHARED names the library with the dependencies of the benchmarked package;
# if it is not set, everything is in one library, as today.

local({
  here <- file.path(Sys.getenv("EXP_DIR"), "prototype")
  options(touchstone.worker = file.path(here, "worker.R"), touchstone.install = file.path(here, "install.R"), touchstone.stub = file.path(here, "stub"))
  shared <- Sys.getenv("TOUCHSTONE_LIB_SHARED")
  if (nzchar(shared)) options(touchstone.lib_shared = strsplit(shared, .Platform$path.sep, fixed = TRUE)[[1]])

  ns <- loadNamespace("touchstone")
  # A namespace is locked, so the new helpers live in an environment in front of it, where the replaced functions see them.
  helpers <- new.env(parent = ns)
  helper <- function(name, fun) {
    environment(fun) <- helpers
    assign(name, fun, envir = helpers)
  }
  replace <- function(name, fun) {
    environment(fun) <- helpers
    unlockBinding(name, ns)
    assign(name, fun, envir = ns)
    lockBinding(name, ns)
  }

  # Library path of a branch: its own library, then the shared one.
  helper("libpath_benchmark", function(branch) {
    shared <- getOption("touchstone.lib_shared")
    if (is.null(shared)) {
      local_without_touchstone_lib()
      shared <- .libPaths()
    }
    lib <- libpath_touchstone(branch)
    fs::dir_create(lib)
    normalizePath(c(lib, shared))
  })

  # processx is there already, through callr. No shell, so no quoting.
  helper("rscript", function(script, args, libpath, timeout = Inf) {
    processx::run(
      file.path(R.home("bin"), "Rscript"),
      c("--vanilla", script, args),
      env = c("current",
        R_LIBS = paste(libpath, collapse = .Platform$path.sep), R_LIBS_USER = "NULL", R_LIBS_SITE = "NULL",
        # as callr does
        CYGWIN = "nodosfilewarning", R_TESTS = "", R_BROWSER = "false", R_PDFVIEWER = "false"
      ),
      stdout = "|", stderr = "2>&1", error_on_status = FALSE, timeout = timeout, cleanup_tree = TRUE
    )
  })

  # Installs the stub that provides path_pinned_asset() in the worker, once per session.
  helper("lib_stub", function() {
    lib <- file.path(tempdir(), "touchstone-stub")
    if (!dir.exists(file.path(lib, "touchstone"))) {
      dir.create(lib, showWarnings = FALSE)
      callr::rcmd("INSTALL", c("--no-test-load", "--no-docs", "-l", lib, getOption("touchstone.stub")), fail_on_status = TRUE)
    }
    normalizePath(lib)
  })

  # An alternative to the stub, only for the comparison in f-compat.R:
  # `touchstone::path_pinned_asset` becomes `path_pinned_asset`, which the worker provides.
  helper("unqualify", function(x) {
    if (is.call(x) && length(x) == 3L && (identical(x[[1L]], quote(`::`)) || identical(x[[1L]], quote(`:::`))) &&
      identical(as.character(x[[2L]]), "touchstone") && identical(as.character(x[[3L]]), "path_pinned_asset")) {
      return(quote(path_pinned_asset))
    }
    if (is.call(x) || is.pairlist(x)) {
      for (i in seq_along(x)) {
        if (!identical(x[[i]], quote(expr = ))) x[i] <- list(unqualify(x[[i]]))
      }
      # Assigning to an element turns the arguments of a function into a list
      if (is.list(x)) x <- as.pairlist(x)
    }
    x
  })

  replace("benchmark_run_iteration", function(expr_before_benchmark,
                                              dots,
                                              branch,
                                              block,
                                              n_blocks,
                                              n = getOption("touchstone.n_iterations", 1),
                                              path_pkg = ".") {
    if (rlang::is_missing(expr_before_benchmark)) {
      expr_before_benchmark <- rlang::expr({})
    }
    assets <- getOption("touchstone.assets", "stub")
    if (assets != "rewrite") unqualify <- identity
    libpath <- libpath_benchmark(branch)
    all_options <- options()
    job <- list(
      before = unqualify(expr_before_benchmark),
      expr = unqualify(dots[[1]]),
      package = is_installed(path_pkg)$name,
      lib_branch = libpath[[1]],
      options = c(
        all_options[grep("touchstone.dir_assets_", names(all_options))],
        all_options["repos"]
      ),
      preload = getOption("touchstone.preload", TRUE),
      assets = assets,
      stand_in = file.path(getOption("touchstone.stub"), "R", "path_pinned_asset.R")
    )
    if (assets == "stub") libpath <- c(libpath[[1]], lib_stub(), libpath[-1])
    if (assets == "append") libpath <- c(libpath, dirname(getNamespaceInfo("touchstone", "path")))

    path_job <- withr::local_tempfile(fileext = ".rds")
    path_result <- withr::local_tempfile(fileext = ".rds")
    saveRDS(job, path_job)
    for (iteration in seq_len(n)) {
      unlink(path_result)
      out <- rscript(getOption("touchstone.worker"), c(path_job, path_result), libpath,
        timeout = getOption("touchstone.timeout", Inf)
      )
      result <- if (file.exists(path_result)) readRDS(path_result)
      if (is.null(result$elapsed) || !is.null(result$error)) {
        error <- result$error
        output <- utils::tail(strsplit(out$stdout, "\r?\n")[[1]], 10)
        reason <- if (isTRUE(out$timeout)) {
          "Timed out."
        } else if (is.null(error)) {
          paste0("The process ended without a result, exit status ", out$status, ".")
        } else {
          error$message
        }
        where <- error$phase
        calls <- if (length(error$calls)) paste0(seq_along(error$calls), ". ", error$calls)
        msg <- c(
          "Benchmark {.val {names(dots)}} failed on branch {.val {branch}}.",
          "x" = "{reason}",
          if (!is.null(where)) c("i" = "In: {where}"),
          if (length(calls)) c("i" = "Traceback:", rlang::set_names(paste0("{calls[[", seq_along(calls), "]]}"), " ")),
          if (length(output)) c("i" = "Output:", rlang::set_names(paste0("{output[[", seq_along(output), "]]}"), " "))
        )
        cli::cli_abort(msg)
      }
      options(touchstone.last_result = result)
      benchmark_write(list(n_itr = 1, median = result$elapsed), names(dots),
        branch = branch, block = block, iteration = iteration
      )
    }
    if (n == 1) {
      cli::cli_alert_success("Ran iteration {block}/{n_blocks} of branch {.val {branch}}.")
    } else {
      cli::cli_alert_success(
        "Ran iteration {block}/{n_blocks} ({n} runs) of branch {.val {branch}}."
      )
    }
    benchmark_read(names(dots), branch)
  })

  replace("benchmark_run_impl", function(branch, block, expr_before_benchmark, dots, path_pkg, n_blocks) {
    local_git_checkout(branch, path_pkg)
    benchmark_run_iteration(
      expr_before_benchmark = expr_before_benchmark,
      dots = dots,
      branch = branch,
      block = block,
      n_blocks = n_blocks,
      path_pkg = path_pkg
    )
  })

  # Without this replacement, the prototype is the first step alone: worker and check, one library.
  if (!nzchar(Sys.getenv("TOUCHSTONE_FIRST_STEP"))) replace("branch_install_impl", function(branch = "main", path_pkg = ".", install_dependencies = FALSE) {
    local_git_checkout(branch, path_pkg)
    if (getOption("touchstone.skip_install", FALSE)) {
      cli::cli_alert_info(
        "R option {.envvar touchstone.skip_install} is set, skipping installation."
      )
      return(NULL)
    }
    libpath <- libpath_benchmark(branch)
    job <- list(
      path_pkg = normalizePath(path_pkg),
      lib_remotes = dirname(getNamespaceInfo("remotes", "path")),
      dependencies = install_dependencies,
      force = !cache_up_to_date(branch, path_pkg),
      options = options()[intersect(
        names(options()),
        c("repos", "pkgType", "HTTPUserAgent", "Ncpus", "download.file.method", "download.file.extra", "timeout")
      )]
    )
    path_job <- withr::local_tempfile(fileext = ".rds")
    saveRDS(job, path_job)
    out <- rscript(getOption("touchstone.install"), path_job, libpath)
    if (out$status != 0) {
      cat(out$stdout)
      cli::cli_abort("Installing branch {.val {branch}} failed, see the output above.")
    }
    cache_update(branch, path_pkg)
    cli::cli_alert_success("Installed branch {.val {branch}} into {.path {libpath[1]}}.")
    libpath
  })

  # The worker checks where the package was loaded from.
  replace("assert_no_global_installation", function(path_pkg = ".") invisible())

  # Code of the script outside of benchmark_run() runs in this process.
  # It gets another version than that of a branch if touchstone has loaded the package, or has it in its own library.
  helper("warn_not_from_branch", function(path_pkg) {
    pkg <- is_installed(path_pkg)$name
    path <- find.package(pkg, quiet = TRUE)
    if (length(path) && !fs::path_has_parent(normalizePath(path[[1]]), normalizePath(dir_touchstone(), mustWork = FALSE))) {
      cli::cli_warn(c(
        "Outside of {.fun benchmark_run}, this script uses {.pkg {pkg}} from {.path {path[[1]]}}, not from a branch.",
        "i" = "Benchmarks are not affected. Move code that needs the branch to {.arg expr_before_benchmark}."
      ))
    }
  })

  replace("branch_install", function(branches = c(
                                       branch_get_or_fail("GITHUB_BASE_REF"),
                                       branch_get_or_fail("GITHUB_HEAD_REF")
                                     ),
                                     path_pkg = ".",
                                     install_dependencies = FALSE) {
    force(branches)
    gh_cat("::group::Installing branches\n\n")
    withr::defer(gh_cat("::endgroup::\n"))
    cli::cli_alert_info("Start installing branches into separate libraries.")
    libpaths <- purrr::map(branches, branch_install_impl,
      path_pkg = path_pkg,
      install_dependencies = install_dependencies
    ) |>
      purrr::flatten_chr() |>
      unique() |>
      fs::path_abs() |>
      as.character() |>
      sort()
    warn_not_from_branch(path_pkg)
    cli::cli_alert_success("Completed installations.")
    invisible(libpaths)
  })

  # With separate libraries, the library of touchstone comes first in the runner,
  # and the head branch remains available to the script.
  replace("local_touchstone_libpath", function(branch, env = parent.frame()) {
    lib <- libpath_touchstone(branch)
    fs::dir_create(lib)
    current <- local({
      local_without_touchstone_lib()
      .libPaths()
    })
    shared <- getOption("touchstone.lib_shared")
    withr::local_libpaths(
      if (is.null(shared)) c(lib, current) else c(current, lib, shared),
      action = "replace",
      .local_envir = env
    )
  })
})
