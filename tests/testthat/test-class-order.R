# Equality, order and missingness of a `raddr_class`: one key answers all of
# them, so they have to agree with each other (#33).

class_rows <- function() {
  addr_classify(addr_pton(c(
    "8.8.8.8", NA, "10.0.0.1", "8.8.4.4", "10.9.9.9", NA,
    # One block, and different codes, embeddings or both.
    "2002:a00:1::", "2002:a00:2::", "2002:808:808::", "2002:a00:1::1",
    # Two embeddings in one row.
    "2001:0:102:304::f5ff:fffe", "2001:0:102:304::f7f7:f7f7",
    "64:ff9b:1::1", "64:ff9b:1:0:100::1", "febf::1", "fe80::1"
  )))
}

# What the rows are, written down without the key: the block, the codes and the
# embedded addresses.
class_ids <- function(cl) {
  id <- paste(
    field(cl, "block"),
    vapply(field(cl, "codes"), toString, character(1L)),
    vapply(field(cl, "embeddings"), function(e) {
      toString(addr_format(field(e, "address")))
    }, character(1L))
  )
  id[is.na(field(cl, "block"))] <- NA
  id
}

test_that("a missing address is a missing classification, and no other is", {
  cl <- class_rows()
  absent <- is.na(field(cl, "block"))
  expect_identical(sum(absent), 2L)
  expect_identical(is.na(cl), absent)
  expect_true(anyNA(cl))
  expect_false(anyNA(cl[!absent]))
  expect_identical(vctrs::vec_detect_missing(cl), absent)
  # Every block of the registry, most of which leave some field empty.
  blocks <- addr_registry()$block
  expect_false(anyNA(addr_classify(addr_strict(sub("/.*", "", blocks)))))
})

test_that("==, unique(), duplicated() and match() agree about every pair", {
  cl <- class_rows()
  id <- class_ids(cl)
  n <- length(cl)
  i <- rep(seq_len(n), n)
  j <- rep(seq_len(n), each = n)
  expect_identical(cl[i] == cl[j], id[i] == id[j])
  expect_identical(duplicated(cl), duplicated(id))
  expect_length(unique(cl), length(unique(id)))
  expect_identical(vctrs::vec_match(cl, cl), match(id, id))
  skip_if(getRversion() < "4.2.0", "base match() has no method to ask")
  expect_identical(match(cl, cl), match(id, id))
  expect_identical(cl %in% cl[3:7], id %in% id[3:7])
})

test_that("rows that differ in one field are not equal", {
  cl <- addr_classify(addr_pton("8.8.8.8"))
  other <- cl
  field(other, "registry_version") <- "2000-01-01"
  expect_false(cl == other)
  other <- cl
  field(other, "forwardable") <- FALSE
  expect_false(cl == other)
  other <- cl
  field(other, "codes")[[1L]] <- "ula_l_bit_unset"
  expect_false(cl == other)
})

test_that("sort() and order() keep the rows and put equal ones together", {
  cl <- class_rows()
  id <- class_ids(cl)
  sorted <- sort(cl)
  expect_length(sorted, length(cl))
  expect_identical(which(is.na(sorted)), length(cl) - 1:0)
  expect_identical(sorted, cl[order(cl)]) # nolint: sort_linter. Compares both.
  expect_length(sort(cl, na.last = NA), length(cl) - 2L)
  expect_length(rle(class_ids(sorted)[1:14])$lengths, length(unique(id)) - 1L)

  known <- cl[!is.na(cl)]
  at <- order(known)
  expect_identical(at, vctrs::vec_order(known))
  up <- known[at]
  expect_true(all(up[-1] >= up[-length(up)]))
  expect_identical(cl[1] < cl[3], cl[3] > cl[1])
  expect_identical(sort(known, decreasing = TRUE)[1], up[length(up)])
})

test_that("an empty classification has an empty answer", {
  none <- class_rows()[0]
  expect_identical(is.na(none), logical())
  expect_identical(none == none, logical())
  expect_length(sort(none), 0L)
})

test_that("one embedding among many rows costs little", {
  skip_on_cran()
  skip_on_covr()
  # Combining the embeddings through vctrs was a method call per row, empty ones
  # included: over 15 seconds for each of these.
  x <- rep(addr_strict("8.8.8.8"), 20000L)
  one <- addr_classify(vctrs::vec_assign(x, 1L, addr_strict("64:ff9b::a00:1")))
  all <- addr_classify(rep(addr_strict("64:ff9b::a00:1"), 20000L))
  expect_lt(system.time(is.na(one))[["user.self"]], 3)
  expect_lt(system.time(is.na(all))[["user.self"]], 5)
})
