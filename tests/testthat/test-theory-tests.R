testthat::test_that("suite collects lazy evaluations and errors", {
  n <- 0
  x <- test_theory("Example", {
    expect_phenomenon("pass", { n <<- n + 1; TRUE })
    expect_phenomenon("fail", FALSE)
    expect_phenomenon("error", stop("boom"))
    expect_phenomenon("after error", TRUE)
  })
  testthat::expect_equal(n, 1)
  testthat::expect_equal(vapply(x$results, `[[`, "", "status"),
                         c("pass", "fail", "error", "pass"))
  testthat::expect_match(x$results[[3]]$message, "boom")
})
