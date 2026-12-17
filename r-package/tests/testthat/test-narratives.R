# ── test-narratives.R ─────────────────────────────────────────────────────────
# Offline narratives (v0.3.0), HTML escaping, journal prestige, radar geometry.
# ──────────────────────────────────────────────────────────────────────────────

abstract_en <- paste(
  "This paper evaluates a large school construction program in Indonesia.",
  "Little is known about the long-run effects of such programs on earnings.",
  "We find that each school built led to an increase of 0.12 to 0.19 years",
  "of education and 1.5 to 2.7 percent higher wages.",
  "Further research should examine the general equilibrium effects."
)

# ── 1. Article narratives ────────────────────────────────────────────────────

test_that("pg_narrative_article quotes sentences verbatim from the abstract", {
  row <- tibble::tibble(title = "School construction", abstract = abstract_en)
  narr <- pg_narrative_article(row, lang = "en")

  expect_s3_class(narr, "tbl_df")
  expect_identical(narr$method, "extractive")
  parts <- c(narr$problematique, narr$pertinence, narr$resultat,
             narr$question_ouverte)
  parts <- parts[!is.na(parts)]
  expect_gt(length(parts), 1L)
  for (p in parts) expect_true(grepl(p, abstract_en, fixed = TRUE))
  expect_false(anyDuplicated(parts) > 0L)

  expect_match(narr$resultat, "We find", fixed = TRUE)
  expect_match(narr$problematique, "This paper evaluates", fixed = TRUE)
  expect_match(narr$question_ouverte, "Further research", fixed = TRUE)
})

test_that("pg_narrative_article handles French abstracts", {
  row <- tibble::tibble(
    title = "Accès au crédit",
    abstract = paste(
      "Cet article analyse l'accès au crédit des ménages ruraux au Cameroun.",
      "Les résultats montrent que la distance à la banque réduit l'emprunt de 12 %.",
      "Ces résultats ouvrent des pistes pour les politiques d'inclusion financière."
    )
  )
  narr <- pg_narrative_article(row, lang = "fr")
  expect_match(narr$resultat, "Les résultats montrent", fixed = TRUE)
  expect_match(narr$problematique, "Cet article analyse", fixed = TRUE)
})

test_that("participial findings ('finding that') count as results", {
  row <- tibble::tibble(
    title = "Women as Policy Makers",
    abstract = paste(
      "Examines mandated political representation for women in Indian",
      "village councils, finding that women leaders invest more in public goods."
    )
  )
  narr <- pg_narrative_article(row, lang = "en")
  expect_match(narr$resultat, "finding that", fixed = TRUE)
})

test_that("pg_narrative_article returns NA fields without an abstract", {
  row <- tibble::tibble(title = "No abstract", abstract = NA_character_)
  narr <- pg_narrative_article(row)
  expect_identical(narr$method, "none")
  expect_true(all(is.na(c(narr$problematique, narr$pertinence,
                          narr$resultat, narr$question_ouverte))))
})

test_that("removed API arguments are accepted with a warning", {
  row <- tibble::tibble(title = "T", abstract = abstract_en)
  expect_warning(pg_narrative_article(row, api_key = "dummy"), "api_key")
  expect_warning(
    pg_run_all_narratives(fixture_classified, cache_dir = tempdir()),
    "cache_dir"
  )
})

# ── 2. Seminar narratives and batch processing ───────────────────────────────

test_that("pg_narrative_seminar builds a template from metadata", {
  sem <- tibble::tibble(
    title = "Spatial inequality in Central Africa",
    journal_or_venue = "University of Dschang",
    city = "Dschang", country = "Cameroon", year = 2023L
  )
  narr <- pg_narrative_seminar(sem, lang = "en")
  expect_identical(narr$method, "template")
  expect_match(narr$question_centrale, "Spatial inequality", fixed = TRUE)
})

test_that("pg_run_all_narratives adds the narrative columns", {
  out <- pg_run_all_narratives(fixture_classified, lang = "en")
  expected <- c("narrative_problematique", "narrative_pertinence",
                "narrative_resultat", "narrative_question_ouverte",
                "narrative_lang", "narrative_method")
  expect_true(all(expected %in% names(out)))
  expect_false("narrative_cached" %in% names(out))
  expect_equal(nrow(out), nrow(fixture_classified))
  is_article <- out$type_classified == "article"
  expect_true(all(out$narrative_method[is_article] == "extractive"))
})

# ── 3. HTML escaping in cards ────────────────────────────────────────────────

test_that("pg_card_article escapes HTML and reads canonical fields", {
  row <- tibble::tibble(
    title = "Growth & <script>alert(1)</script>",
    authors = list(c("Wambo, Paul", "Doe, Jane")),
    journal_or_venue = "Journal of Regional Science",
    year = 2024L,
    doi = NA_character_,
    abstract = abstract_en
  )
  html <- pg_card_article(row, lang = "en")
  expect_false(grepl("<script>", html, fixed = TRUE))
  expect_match(html, "&lt;script&gt;", fixed = TRUE)
  expect_match(html, "Growth &amp;", fixed = TRUE)
  expect_match(html, "Wambo, Paul; Doe, Jane", fixed = TRUE)
  expect_match(html, "Journal of Regional Science", fixed = TRUE)
  # narrative extracted on the fly
  expect_match(html, "We find", fixed = TRUE)
})

# ── 4. Journal prestige ──────────────────────────────────────────────────────

test_that("journal prestige uses rankings and exact names, not keywords", {
  p <- publigraphics:::pg_journal_prestige(c(
    "Science", "Journal of Political Science", "Econometrica",
    "Journal of Regional Science", "Unknown Review of Things"
  ))
  expect_equal(p[1], 10)
  expect_equal(p[2], 3)
  expect_equal(p[3], 10)
  expect_gte(p[4], 6)
  expect_equal(p[5], 3)

  # A supplied quartile wins over the name
  expect_equal(
    publigraphics:::pg_journal_prestige("Unknown Review of Things", "Q2"), 7
  )
})

# ── 5. Demo files ────────────────────────────────────────────────────────────

test_that("pg_example lists and locates bundled files", {
  files <- pg_example()
  expect_true("duflo_articles.bib" %in% files)
  expect_true(file.exists(pg_example("duflo_articles.bib")))
  expect_error(pg_example("does_not_exist.bib"))
})

# ── 6. Radar geometry ────────────────────────────────────────────────────────

test_that("radar charts use straight edges (no coord_polar)", {
  radar <- pg_radar_productions(fixture_classified)
  expect_s3_class(radar, "ggplot")
  expect_false(inherits(radar$coordinates, "CoordPolar"))

  sii <- pg_compute_sii(fixture_classified)
  sii_plot <- pg_sii_radar(sii, lang = "en")
  expect_s3_class(sii_plot, "ggplot")
  expect_false(inherits(sii_plot$coordinates, "CoordPolar"))
})
