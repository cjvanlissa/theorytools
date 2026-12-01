#' Evaluate one phenomenon expectation
#'
#' Evaluates a logical expression lazily and records its result in the active
#' theory test suite. Outside a suite, returns a standalone result.
#'
#' @param description Character, description of the empirical phenomenon.
#' @param test An expression returning a single non-missing logical, or a list
#' containing `passed` and optional `message` and `details`.
#' @return Invisibly, a `phenomenon_result` list with `description`, `status`,
#' `message`, `details`, `call`, and `source`.
#' @examples
#' expect_phenomenon("A positive relationship", 2 > 1)
#' @export
expect_phenomenon <- function(description, test) {
  expr <- substitute(test)
  caller <- parent.frame()
  call <- match.call(expand.dots = FALSE)
  sr <- attr(sys.call(), "srcref")
  source <- if (is.null(sr)) NULL else as.character(sr)
  result <- .evaluate_phenomenon(description, expr, caller, call, source)
  collector <- .active_collector(caller)
  if (!is.null(collector)) {
    collector$results[[length(collector$results) + 1L]] <- result
  }
  invisible(result)
}

#' Evaluate a suite of phenomenon expectations
#'
#' Runs the supplied code in a child environment with an explicit result
#' collector. Individual failed expectations and errors are recorded rather
#' than aborting the suite. Nested suites have independent collectors.
#'
#' @param name Character, name of the theory being tested.
#' @param code R code containing calls to [expect_phenomenon()].
#' @return A `theory_results` object containing `name` and `results`.
#' @export
#' @examples
#' results <- test_theory("Toy model", {
#'   expect_phenomenon("A positive relationship", 2 > 1)
#'   expect_phenomenon("A counterexample", 2 < 1)
#' })
#' print(results)
#' as.data.frame(results)
test_theory <- function(name, code) {
  if (!is.character(name) || length(name) != 1L || is.na(name) || !nzchar(name)) {
    stop("`name` must be a nonempty string.", call. = FALSE)
  }
  collector <- new.env(parent = emptyenv())
  collector$results <- list()
  env <- new.env(parent = parent.frame())
  env$.theory_collector <- collector
  # Local binding captures expressions in expect_phenomenon itself; no eager
  # eval(substitute(test)) wrapper is used.
  env$expect_phenomenon <- expect_phenomenon
  suite_error <- tryCatch({
    eval(substitute(code), envir = env)
    NULL
  }, error = function(e) e)
  if (!is.null(suite_error)) {
    collector$results[[length(collector$results) + 1L]] <- structure(
      list(description = "Suite execution", status = "error",
           message = conditionMessage(suite_error), details = NULL,
           call = conditionCall(suite_error), source = NULL),
      class = "phenomenon_result"
    )
  }
  structure(list(name = name, results = collector$results), class = "theory_results")
}

.active_collector <- function(env) {
  while (!identical(env, emptyenv())) {
    if (exists(".theory_collector", envir = env, inherits = FALSE)) {
      return(get(".theory_collector", envir = env, inherits = FALSE))
    }
    env <- parent.env(env)
  }
  NULL
}

.evaluate_phenomenon <- function(description, expr, env, call, source) {
  if (!is.character(description) || length(description) != 1L ||
      is.na(description) || !nzchar(description)) {
    stop("`description` must be a nonempty string.", call. = FALSE)
  }
  result <- tryCatch({
    value <- eval(expr, envir = env)
    if (is.logical(value) && length(value) == 1L && !is.na(value)) {
      list(status = if (value) "pass" else "fail", message = NULL, details = NULL)
    } else if (is.list(value) && is.logical(value$passed) &&
               length(value$passed) == 1L && !is.na(value$passed)) {
      list(status = if (value$passed) "pass" else "fail",
           message = value$message, details = value$details)
    } else {
      stop("Expectation must return TRUE/FALSE or a list with `passed`.")
    }
  }, error = function(e) {
    list(status = "error", message = conditionMessage(e), details = NULL)
  })
  if (identical(result$status, "fail") && is.null(result$message)) {
    result$message <- paste("Expectation was FALSE:", paste(deparse(expr), collapse = " "))
  }
  structure(c(list(description = description), result,
              list(call = call, source = source)), class = "phenomenon_result")
}

#' @export
print.theory_results <- function(x, ...) {
  cat("Theory:", x$name, "\n")
  for (r in x$results) {
    mark <- switch(r$status, pass = "PASS", fail = "FAIL", error = "ERROR")
    cat(sprintf("[%s] %s\n", mark, r$description))
    if (!is.null(r$message) && length(r$message)) {
      cat("       ", paste(r$message, collapse = " "), "\n", sep = "")
    }
  }
  statuses <- vapply(x$results, `[[`, character(1), "status")
  cat(sprintf("%d checks: %d passed, %d failed, %d errors\n",
              length(statuses), sum(statuses == "pass"),
              sum(statuses == "fail"), sum(statuses == "error")))
  invisible(x)
}

#' @export
as.data.frame.theory_results <- function(x, row.names = NULL, optional = FALSE, ...) {
  if (!length(x$results)) {
    return(data.frame(description = character(), status = character(), message = character()))
  }
  data.frame(
    description = vapply(x$results, `[[`, character(1), "description"),
    status = vapply(x$results, `[[`, character(1), "status"),
    message = vapply(x$results, function(r) paste(r$message, collapse = " "), character(1)),
    stringsAsFactors = FALSE
  )
}


#' Check whether a theory DAG contains a phenomenon DAG
#'
#' Checks whether every directed edge in a phenomenon DAG is represented
#' in a theory DAG, either as a direct edge or as a directed path.
#'
#' @param phenomenon A `dagitty` DAG representing the phenomenon.
#' @param theory A `dagitty` DAG representing the theory.
#' @param direct Logical. If `TRUE`, each phenomenon edge must occur
#'   directly in the theory. If `FALSE` (default), a directed path
#'   between the same nodes is sufficient.
#'
#' @return A list with:
#' \describe{
#'   \item{passed}{`TRUE` if all phenomenon edges are represented.}
#'   \item{message}{`NULL` on success; otherwise a description of
#'     the missing edges or paths.}
#'   \item{details}{A data frame with columns `from`, `to`, and
#'     `consistent`, containing the result for each phenomenon edge.}
#' }
#'
#' @examples
#' phenomenon <- dagitty::dagitty(
#'   "dag { event -> functional_significance ->
#'          motivation.intrinsic }"
#' )
#'
#' theory <- dagitty::dagitty(
#'   "dag { event -> functional_significance ->
#'          need_satisfaction -> motivation.intrinsic }"
#' )
#'
#' check_dag_consistency(phenomenon, theory)
#' is_dag_consistent(phenomenon, theory)
#'
#' @export
check_dag_consistency <- function(phenomenon, theory, direct = FALSE) {

  stopifnot(
    inherits(phenomenon, "dagitty"),
    inherits(theory, "dagitty"),
    is.logical(direct),
    length(direct) == 1L,
    !is.na(direct)
  )

  edges <- dagitty::edges(phenomenon)
  edges <- edges[edges$e == "->", c("v", "w"), drop = FALSE]
  names(edges) <- c("from", "to")

  theory_nodes <- dagitty::names(theory)

  if (direct) {
    theory_edges <- dagitty::edges(theory)
    theory_edges <- theory_edges[
      theory_edges$e == "->", , drop = FALSE
    ]
  }

  edges$consistent <- vapply(seq_len(nrow(edges)), function(i) {

    from <- edges$from[i]
    to <- edges$to[i]

    if (!all(c(from, to) %in% theory_nodes)) {
      return(FALSE)
    }

    if (direct) {
      return(any(
        theory_edges$v == from & theory_edges$w == to
      ))
    }

    length(dagitty::paths(
      theory, from = from, to = to, directed = TRUE
    )$paths) > 0L

  }, logical(1))

  passed <- all(edges$consistent)

  missing <- edges[!edges$consistent, , drop = FALSE]

  message <- if (passed) {
    NULL
  } else {
    paste0(
      "Missing directed ",
      if (direct) "edges" else "paths",
      ":\n",
      paste0(
        "  ", missing$from, " -> ", missing$to,
        collapse = "\n"
      )
    )
  }

  list(
    passed = passed,
    message = message,
    details = edges
  )
}
