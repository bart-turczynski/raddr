# One table of addresses, every pair of it, asked every way R has of asking
# whether two of them are the same. `==` is the definition: 128 bits and the
# family, never the zone. Base match() follows it from R 4.2 on (#32).

same_address <- function() {
  v4 <- "10.0.0.1"
  x <- c(
    addr_pton(c(
      v4, v4, "0.0.0.0", "128.0.0.0", "::", "::1", "::10.0.0.1",
      "::ffff:10.0.0.1", "::ffff:10.0.0.1%en0", "fe80::1", "fe80::1%en0",
      "fe80::1%lo0", "fe80::1%", "fe80::2%en0", "2001:db8::1", NA
    )),
    addr_getaddrinfo(c("fe80:1::1", "0177.0.0.1")),
    addr_strict(c("10.0.0.1", "::ffff:a00:1", NA))
  )
  list(
    x = x,
    # The answer, written down without asking the package.
    id = c(
      "a", "a", "zero", "128", "::", "::1", "compat", "mapped", "mapped",
      "ll", "ll", "ll", "ll", "ll2", "doc", NA, "ll", "177", "a", "mapped", NA
    )
  )
}

test_that("==, unique() and duplicated() agree about every pair", {
  same <- same_address()
  n <- length(same$x)
  i <- rep(seq_len(n), n)
  j <- rep(seq_len(n), each = n)
  expect_identical(same$x[i] == same$x[j], same$id[i] == same$id[j])
  expect_identical(duplicated(same$x), duplicated(same$id))
  expect_length(unique(same$x), length(unique(same$id)))
  expect_identical(vctrs::vec_match(same$x, same$x), match(same$id, same$id))
  expect_identical(
    vctrs::vec_group_id(same$x), vctrs::vec_group_id(same$id)
  )
})

test_that("base matching agrees with ==, on either side", {
  skip_if(getRversion() < "4.2.0", "base match() has no method to ask")
  same <- same_address()
  x <- same$x
  id <- same$id
  expect_identical(match(x, x), match(id, id))
  for (i in seq_along(x)) {
    expect_identical(x %in% x[i], id %in% id[i], info = id[i])
    expect_false(is.na(match(x[i], x)), info = id[i])
    expect_identical(x[i] %in% x[-i], id[i] %in% id[-i], info = id[i])
    expect_identical(match(x[i], x), match(id[i], id), info = id[i])
  }
  left <- seq(1L, length(x), 2L)
  right <- seq(2L, length(x), 2L)
  expect_identical(
    x[left] %in% x[right], vctrs::vec_in(x[left], x[right])
  )
  expect_length(
    setdiff(x[left], x[right]), length(setdiff(id[left], id[right]))
  )
  expect_length(
    intersect(x[left], x[right]), length(intersect(id[left], id[right]))
  )
  expect_identical(
    nrow(merge(
      data.frame(ip = x[left]), data.frame(ip = x[right]),
      by = "ip"
    )),
    nrow(merge(data.frame(ip = id[left]), data.frame(ip = id[right])))
  )
})

test_that("an address matches text by its canonical spelling, without a zone", {
  skip_if(getRversion() < "4.2.0", "base match() has no method to ask")
  x <- addr_pton(c("10.0.0.1", "fe80::1%en0", "::ffff:a00:1", NA))
  text <- c("fe80::1", "::ffff:10.0.0.1", "10.0.0.1", NA)
  expect_identical(match(x, text), c(3L, 1L, 2L, 4L))
  expect_identical(text %in% x, rep(TRUE, 4L))
  expect_identical(match(x[2], "fe80::1%en0"), NA_integer_)
  # as.character() and format() keep the zone.
  expect_identical(as.character(x)[[2]], "fe80::1%en0")
})

test_that("grouping by the text is what the help says it is (#38)", {
  df <- data.frame(n = c(1, 10, 100, 1000))
  df$ip <- addr_strict(c("1.1.1.1", "2.2.2.2", "1.1.1.1", NA))
  key <- format(df$ip)
  expect_identical(
    lapply(split(df$n, key), sum), list(`1.1.1.1` = 101, `2.2.2.2` = 10)
  )
  expect_identical(nrow(split(df, key)[[1L]]), 2L)
  expect_identical(as.integer(table(key)), c(2L, 1L))
  expect_identical(ave(df$n[-4L], key[-4L], FUN = sum), c(101, 10, 101))
  expect_identical(vctrs::vec_rbind(df, df)$ip, c(df$ip, df$ip))
  # Two zones are two texts and one address.
  zoned <- addr_pton(c("fe80::1%lo0", "fe80::1%en0", "fe80::2"))
  expect_length(split(1:3, format(zoned)), 3L)
  expect_identical(as.integer(vctrs::vec_group_id(zoned)), c(1L, 1L, 2L))
})
