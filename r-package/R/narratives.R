# ── narratives.R ──────────────────────────────────────────────────────────────
# Offline, deterministic narrative summaries. No external service is called:
# publigraphics runs entirely inside R / RStudio.
#
# Article narratives are *extractive*: every sentence shown is copied verbatim
# from the abstract, selected with bilingual (FR / EN) rhetorical cue lexicons.
# This guarantees that the text displayed can always be traced to the source.
#
# Exported: pg_narrative_article, pg_narrative_seminar, pg_run_all_narratives.
# ──────────────────────────────────────────────────────────────────────────────


# ── Internal: cue lexicons ───────────────────────────────────────────────────

#' Rhetorical cue patterns (lower-case regular expressions, FR + EN)
#' @noRd
pg_narrative_cues <- function() {
  list(
    problematique = c(
      "\\b(this|the present|our) (paper|article|study|chapter|note|research|work)\\b",
      "\\bwe (study|examine|investigate|analy[sz]e|ask|explore|assess|evaluate|test|propose|develop|revisit)\\b",
      "\\b(aim|purpose|objective|goal)s? (of|is|was|are)\\b",
      "\\bresearch question\\b",
      "\\b(cet|cette|le pr\u00e9sent|notre) (article|\u00e9tude|papier|travail|recherche|chapitre)\\b",
      "\\bnous (\u00e9tudions|examinons|analysons|\u00e9valuons|proposons|explorons|interrogeons)\\b",
      "\\b(l'objectif|le but|la question)\\b"
    ),
    resultat = c(
      "\\bwe (find|show|document|demonstrate|observe|obtain)\\b",
      "\\b(results?|findings?|estimates?|evidence|analysis) (show|shows|suggest|suggests|indicate|indicates|reveal|reveals|imply|implies|confirm|confirms)\\b",
      "\\bfinds? that\\b",
      "\\b(finding|found|showing|revealing|demonstrating|documenting) that\\b",
      "\\b(montrant|r\u00e9v\u00e9lant|constatant|d\u00e9montrant) que\\b",
      "\\b(significant(ly)?|robust)\\b",
      "\\b(increase[sd]?|decrease[sd]?|reduce[sd]?|raise[sd]?|improve[sd]?|lower(s|ed)?)\\b",
      "[0-9]+([.,][0-9]+)? ?(%|percent|per cent|percentage points?|points de pourcentage)",
      "\\bnous (trouvons|montrons|constatons|observons|obtenons)\\b",
      "\\b(les )?r\u00e9sultats (montrent|indiquent|sugg\u00e8rent|r\u00e9v\u00e8lent|confirment)\\b",
      "\\bsignificati(f|ve|vement)\\b",
      "\\b(hausse|baisse|augmente|r\u00e9duit|diminue|am\u00e9liore)\\b"
    ),
    pertinence = c(
      "\\b(important|importance|crucial|critical|central|major|key)\\b",
      "\\b(policy|policies|policymakers?|governments?|public)\\b",
      "\\b(little is known|despite|although|whereas|remains? (poorly|largely))\\b",
      "\\b(growing|increasing|widespread|persistent)\\b",
      "\\b(enjeu|crucial|majeur|politiques? publiques?|d\u00e9cideurs?)\\b",
      "\\b(malgr\u00e9|pourtant|alors que|peu connu)\\b"
    ),
    question_ouverte = c(
      "\\b(future|further|more) research\\b",
      "\\b(remains?|remain) (unclear|open|unknown|to be)\\b",
      "\\b(open question|implications?|limitations?|caveats?)\\b",
      "\\b(recherches? futures?|reste \u00e0|implications?|limites?|question ouverte)\\b"
    )
  )
}


# ── Internal: sentence splitting ─────────────────────────────────────────────

#' Split an abstract into sentences
#'
#' Splits after `.`, `!` or `?` followed by whitespace and an upper-case
#' letter, digit or opening quote, which keeps abbreviations such as
#' "e.g. the" in one sentence.
#'
#' @param text Character(1).
#' @return Character vector of trimmed sentences (at least 20 characters).
#' @noRd
pg_split_sentences <- function(text) {
  if (length(text) == 0L || is.na(text) || !nzchar(str_trim(text))) {
    return(character(0L))
  }
  text <- str_squish(text)
  parts <- unlist(strsplit(
    text,
    "(?<=[.!?])\\s+(?=[A-Z\u00c0-\u00dd0-9\"\u201c\u00ab(])",
    perl = TRUE
  ))
  parts <- str_trim(parts)
  parts[nchar(parts) >= 20L]
}


# ── Internal: deprecated arguments ───────────────────────────────────────────

#' Warn once about arguments of the former API-based implementation
#' @noRd
pg_warn_removed_api_args <- function(dots, fn) {
  removed <- intersect(names(dots), c("api_key", "cache_dir", "api_key_claude"))
  if (length(removed) > 0L) {
    args <- paste(removed, collapse = ", ")
    warning(
      glue("{fn}() : argument(s) {args} ignor\u00e9(s) ; publigraphics ",
           "fonctionne d\u00e9sormais sans API. | {fn}(): argument(s) {args} ",
           "ignored; publigraphics now runs without any API."),
      call. = FALSE
    )
  }
  invisible(removed)
}

#' Validate the language code
#' @noRd
pg_check_lang <- function(lang) {
  if (length(lang) != 1L || is.na(lang) || !lang %in% c("fr", "en")) {
    pg_msg("warn",
           "Langue non reconnue, utilisation de 'fr'.",
           "Language not recognised, defaulting to 'fr'.")
    return("fr")
  }
  lang
}


# ── 1. Article narrative (extractive) ────────────────────────────────────────

#' Extractive Narrative Summary for One Article
#'
#' Builds a four-part narrative summary of an article **offline**, without
#' any external service. Each part is a sentence copied verbatim from the
#' abstract, selected with bilingual (French / English) rhetorical cues:
#'
#' * `problematique` -- the research question ("this paper examines...",
#'   "nous analysons...");
#' * `pertinence` -- why it matters (policy relevance, knowledge gap);
#' * `resultat` -- the main finding ("we find...", "results show...",
#'   effect sizes);
#' * `question_ouverte` -- implications, limits or avenues for research.
#'
#' Because sentences are extracted rather than generated, the summary is
#' reproducible and every statement can be traced back to the abstract. The
#' text is therefore in the language of the abstract; `lang` controls the
#' messages and labels only.
#'
#' @param article_row A one-row data frame with at least `title` and,
#'   ideally, `abstract`.
#' @param lang Character. Language of messages: `"fr"` (default) or `"en"`.
#' @param ... Ignored. Arguments of the former API-based implementation
#'   (`api_key`) are accepted with a warning for backward compatibility.
#'
#' @return A one-row [tibble::tibble()] with columns `problematique`,
#'   `pertinence`, `resultat`, `question_ouverte` (character, `NA` when no
#'   suitable sentence exists) and `method` (`"extractive"` or `"none"` when
#'   the abstract is missing).
#'
#' @examples
#' article <- tibble::tibble(
#'   title    = "Schooling and labor market consequences",
#'   abstract = paste(
#'     "This paper evaluates a large school construction program in Indonesia.",
#'     "Little is known about the long-run effects of such programs.",
#'     "We find that each school built led to an increase of 0.12 to 0.19",
#'     "years of education.",
#'     "Further research should examine general equilibrium effects."
#'   )
#' )
#' pg_narrative_article(article)
#'
#' @export
pg_narrative_article <- function(article_row, lang = "fr", ...) {

  pg_warn_removed_api_args(list(...), "pg_narrative_article")
  lang <- pg_check_lang(lang)

  empty <- tibble(
    problematique    = NA_character_,
    pertinence       = NA_character_,
    resultat         = NA_character_,
    question_ouverte = NA_character_,
    method           = "none"
  )

  abstract  <- pg_field(article_row, "abstract", NA_character_)
  sentences <- pg_split_sentences(abstract)
  n <- length(sentences)
  if (n == 0L) return(empty)

  # ── Score every sentence against every cue family ──────────────────────────
  cues  <- pg_narrative_cues()
  lower <- str_to_lower(sentences)
  score <- vapply(
    cues,
    function(patterns) {
      vapply(lower, function(s) sum(str_detect(s, patterns)), numeric(1L))
    },
    numeric(n)
  )
  if (n == 1L) score <- matrix(score, nrow = 1L, dimnames = list(NULL, names(cues)))
  position <- seq_len(n) / n   # 0 = start, 1 = end of the abstract

  used <- logical(n)
  pick <- function(category, prefer_late = FALSE) {
    s <- score[, category]
    s[used] <- -Inf
    if (!any(s > 0)) return(NA_integer_)
    # Tie-break on position: early sentences for the question, late for
    # findings and open questions.
    tie <- if (prefer_late) position else -position
    best <- order(-s, -tie)[1L]
    used[best] <<- TRUE
    best
  }

  # The finding matters most, so it is chosen first.
  i_res  <- pick("resultat", prefer_late = TRUE)
  i_prob <- pick("problematique")
  i_open <- pick("question_ouverte", prefer_late = TRUE)
  i_pert <- pick("pertinence")

  # ── Positional fallbacks (still verbatim sentences) ────────────────────────
  if (is.na(i_prob) && !used[1L]) {
    i_prob <- 1L
    used[1L] <- TRUE
  }
  if (is.na(i_res)) {
    with_number <- which(!used & str_detect(sentences, "[0-9]"))
    if (length(with_number) > 0L) {
      i_res <- with_number[1L]
      used[i_res] <- TRUE
    }
  }

  take <- function(i) if (is.na(i)) NA_character_ else sentences[i]

  tibble(
    problematique    = take(i_prob),
    pertinence       = take(i_pert),
    resultat         = take(i_res),
    question_ouverte = take(i_open),
    method           = "extractive"
  )
}


# ── 2. Seminar narrative (template) ──────────────────────────────────────────

#' Narrative Summary for One Seminar or Conference
#'
#' Builds a four-part summary of a seminar or conference intervention
#' **offline**, from its own metadata only (title, venue, place, year,
#' keywords, note). Nothing is invented: missing fields give `NA`.
#'
#' @param seminar_row A one-row data frame with at least `title`. The fields
#'   `journal_or_venue`, `city`, `country`, `year`, `keywords` and `note` are
#'   used when available.
#' @param lang Character. Language of the template sentences: `"fr"`
#'   (default) or `"en"`.
#' @param ... Ignored. Arguments of the former API-based implementation
#'   (`api_key`) are accepted with a warning for backward compatibility.
#'
#' @return A one-row [tibble::tibble()] with columns `question_centrale`,
#'   `audience_ciblee`, `positionnement_debat`, `apport_original` and
#'   `method` (`"template"`).
#'
#' @examples
#' seminar <- tibble::tibble(
#'   title = "Spatial spillovers of road investment in Central Africa",
#'   journal_or_venue = "AERC Biannual Workshop",
#'   city = "Nairobi", country = "Kenya", year = 2025L,
#'   keywords = "spatial econometrics, infrastructure"
#' )
#' pg_narrative_seminar(seminar, lang = "fr")
#'
#' @export
pg_narrative_seminar <- function(seminar_row, lang = "fr", ...) {

  pg_warn_removed_api_args(list(...), "pg_narrative_seminar")
  lang <- pg_check_lang(lang)

  title    <- pg_field(seminar_row, "title", NA_character_)
  venue    <- pg_field(seminar_row, c("journal_or_venue", "institution"), NA_character_)
  city     <- pg_field(seminar_row, "city", NA_character_)
  country  <- pg_field(seminar_row, "country", NA_character_)
  year     <- pg_field(seminar_row, "year", NA_character_)
  keywords <- pg_field(seminar_row, "keywords", NA_character_)
  note     <- pg_field(seminar_row, "note", NA_character_)

  place <- paste(stats::na.omit(c(city, country)), collapse = ", ")
  where <- paste(stats::na.omit(c(venue, if (nzchar(place)) place else NA)),
                 collapse = ", ")

  audience <- if (nzchar(where)) {
    yr <- if (is.na(year)) "" else paste0(" (", year, ")")
    if (lang == "fr") {
      paste0("Intervention pr\u00e9sent\u00e9e \u00e0 ", where, yr, ".")
    } else {
      paste0("Presentation given at ", where, yr, ".")
    }
  } else {
    NA_character_
  }

  themes <- if (!is.na(keywords)) {
    if (lang == "fr") paste0("Th\u00e8mes abord\u00e9s : ", keywords, ".")
    else paste0("Topics covered: ", keywords, ".")
  } else {
    NA_character_
  }

  tibble(
    question_centrale    = title,
    audience_ciblee      = audience,
    positionnement_debat = themes,
    apport_original      = note,
    method               = "template"
  )
}


# ── 3. Batch orchestration ───────────────────────────────────────────────────

#' Generate Narrative Summaries for All Productions
#'
#' Applies [pg_narrative_article()] to articles and books and
#' [pg_narrative_seminar()] to seminars, then merges the results into the
#' input tibble. Everything runs offline and deterministically: no API key,
#' no network access, no cost.
#'
#' @param data A tibble produced by [pg_classify()]. Must contain at least the
#'   columns `pg_id`, `type_classified` and `title`.
#' @param lang Character. `"fr"` (default) or `"en"`.
#' @param types_to_process Character vector. Production types to process.
#'   Defaults to `c("article", "seminar", "book")`.
#' @param max_items Numeric. Maximum number of items to process (default
#'   `Inf`).
#' @param ... Ignored. Arguments of the former API-based implementation
#'   (`api_key`, `cache_dir`) are accepted with a warning.
#'
#' @return The input `data` augmented with the columns
#'   `narrative_problematique`, `narrative_pertinence`, `narrative_resultat`,
#'   `narrative_question_ouverte`, `narrative_lang` and `narrative_method`.
#'   For seminars, the four seminar keys are mapped onto the same columns.
#'   Rows that are not processed receive `NA`.
#'
#' @examples
#' bib <- pg_read_bib(pg_example("duflo_articles.bib")) |> pg_classify()
#' enriched <- pg_run_all_narratives(bib, max_items = 3)
#' enriched$narrative_resultat[1:3]
#'
#' @export
pg_run_all_narratives <- function(data,
                                  lang = "fr",
                                  types_to_process = NULL,
                                  max_items = Inf,
                                  ...) {

  pg_warn_removed_api_args(list(...), "pg_run_all_narratives")
  lang <- pg_check_lang(lang)
  if (is.null(types_to_process)) {
    types_to_process <- c("article", "seminar", "book")
  }

  if (!inherits(data, "data.frame")) {
    pg_msg("error",
           "L'argument 'data' doit etre un data.frame ou un tibble.",
           "Argument 'data' must be a data.frame or tibble.")
    stop("pg_run_all_narratives: invalid input type.", call. = FALSE)
  }
  missing_cols <- setdiff(c("pg_id", "type_classified", "title"), names(data))
  if (length(missing_cols) > 0L) {
    pg_msg("error",
           glue("Colonnes manquantes : {paste(missing_cols, collapse = ', ')}."),
           glue("Missing columns: {paste(missing_cols, collapse = ', ')}."))
    stop(glue("pg_run_all_narratives: missing columns: ",
              "{paste(missing_cols, collapse = ', ')}."), call. = FALSE)
  }

  out_cols <- c("narrative_problematique", "narrative_pertinence",
                "narrative_resultat", "narrative_question_ouverte",
                "narrative_lang", "narrative_method")
  for (col in out_cols) data[[col]] <- NA_character_

  eligible <- which(data[["type_classified"]] %in% types_to_process)
  if (is.finite(max_items) && max_items >= 0) {
    eligible <- utils::head(eligible, as.integer(max_items))
  }
  if (length(eligible) == 0L) {
    pg_msg("warn",
           "Aucune production eligible pour la narration.",
           "No eligible productions for narrative generation.")
    return(data)
  }

  n_filled <- 0L
  for (i in eligible) {
    row_i <- data[i, ]
    if (identical(row_i[["type_classified"]], "seminar")) {
      narr <- pg_narrative_seminar(row_i, lang = lang)
      vals <- c(narr$question_centrale, narr$audience_ciblee,
                narr$positionnement_debat, narr$apport_original)
    } else {
      narr <- pg_narrative_article(row_i, lang = lang)
      vals <- c(narr$problematique, narr$pertinence,
                narr$resultat, narr$question_ouverte)
    }
    data[["narrative_problematique"]][i]    <- vals[1L]
    data[["narrative_pertinence"]][i]       <- vals[2L]
    data[["narrative_resultat"]][i]         <- vals[3L]
    data[["narrative_question_ouverte"]][i] <- vals[4L]
    data[["narrative_lang"]][i]             <- lang
    data[["narrative_method"]][i]           <- narr$method
    if (any(!is.na(vals))) n_filled <- n_filled + 1L
  }

  pg_msg("success",
         glue("{n_filled}/{length(eligible)} narration(s) produite(s) hors ligne."),
         glue("{n_filled}/{length(eligible)} narrative(s) produced offline."))
  data
}
