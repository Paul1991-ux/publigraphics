# ── viz_seminars.R ────────────────────────────────────────────────────────────
# Visualisation functions for seminars and conferences.
# Exported: pg_map_seminars, pg_network_seminars.
# (pg_narrative_seminar now lives in narratives.R.)
# ──────────────────────────────────────────────────────────────────────────────

# ── Geocoding cache (module-level environment) ───────────────────────────────

.geocode_env <- new.env(parent = emptyenv())
.geocode_env$cache_path <- NULL

#' Retrieve or initialise the geocoding cache file path
#'
#' By default the cache lives in a session temporary file. A persistent
#' location can be set with `pg_set_geocode_cache()` (used by
#' [generate_publigraphics()] when `use_cache = TRUE`).
#'
#' @return Character. Path to the RDS cache file (it may not exist yet).
#' @noRd
pg_geocode_cache_path <- function() {
  if (is.null(.geocode_env$cache_path)) {
    .geocode_env$cache_path <- tempfile(
      pattern = "pg_geocode_", fileext = ".rds"
    )
  }
  .geocode_env$cache_path
}

#' Set (or reset with `NULL`) the geocoding cache file path
#' @param path Character(1) or `NULL`.
#' @return The previous path, invisibly.
#' @noRd
pg_set_geocode_cache <- function(path) {
  old <- .geocode_env$cache_path
  .geocode_env$cache_path <- path
  invisible(old)
}

#' Geocode locations with caching
#'
#' Geocodes a tibble of unique city+country pairs using
#' `tidygeocoder::geo(method = "osm")`. Results are cached in
#' a temporary RDS file to avoid repeated API calls within the
#' same session.
#'
#' @param locations_df A tibble with columns `city` and `country`.
#'
#' @return A tibble with columns `city`, `country`, `lat`, `long`.
#' @noRd
pg_geocode_cached <- function(locations_df) {

  cache_file <- pg_geocode_cache_path()

  # Load existing cache if available

  cached <- tryCatch({
    if (file.exists(cache_file)) {
      readRDS(cache_file)
    } else {
      tibble(city = character(0L), country = character(0L),
             lat = numeric(0L), long = numeric(0L))
    }
  }, error = function(e) {
    tibble(city = character(0L), country = character(0L),
           lat = numeric(0L), long = numeric(0L))
  })

  # Identify locations not yet cached
  locations_df <- locations_df |>
    distinct(.data$city, .data$country)

  already_cached <- locations_df |>
    dplyr::semi_join(cached, by = c("city", "country"))

  to_geocode <- locations_df |>
    dplyr::anti_join(cached, by = c("city", "country"))

  if (nrow(to_geocode) > 0L) {
    pg_msg("info",
           glue("{nrow(to_geocode)} lieu(x) \u00e0 g\u00e9ocoder via OpenStreetMap."),
           glue("{nrow(to_geocode)} location(s) to geocode via OpenStreetMap."))

    # Build a combined address string for geocoding
    new_geocoded <- tryCatch({
      to_geocode |>
        mutate(
          address = paste(
            tidyr::replace_na(.data$city, ""),
            tidyr::replace_na(.data$country, ""),
            sep = ", "
          )
        ) |>
        tidygeocoder::geocode(
          address = "address",
          method  = "osm",
          quiet   = TRUE
        ) |>
        select("city", "country", "lat", "long")
    }, error = function(e) {
      pg_msg("warn",
             glue("Erreur de g\u00e9ocodage : {conditionMessage(e)}"),
             glue("Geocoding error: {conditionMessage(e)}"))
      to_geocode |>
        mutate(lat = NA_real_, long = NA_real_)
    })

    # Update cache
    cached <- bind_rows(cached, new_geocoded)
    tryCatch(
      saveRDS(cached, cache_file),
      error = function(e) {
        pg_msg("warn",
               "Impossible de sauvegarder le cache de g\u00e9ocodage.",
               "Unable to save geocoding cache.")
      }
    )
  }

  # Return geocoded results for the requested locations
  locations_df |>
    left_join(cached, by = c("city", "country"))
}


# ── 1. Geographic Map of Seminars ────────────────────────────────────────────

#' Geographic Map of Seminar and Conference Interventions
#'
#' Creates an interactive Leaflet map and/or a static ggplot2 map showing
#' the geographic distribution of seminars and conferences. Each location
#' is represented by a proportional circle whose radius encodes the number
#' of interventions.
#'
#' @param data A data frame (typically from [pg_classify()]) containing at
#'   least `type_classified`, `title`, `city`, and `country` columns.
#' @param output_type Character. Type of output to generate: `"both"`
#'   (default), `"interactive"`, or `"static"`.
#' @param theme_color Character. Base hex colour for markers and points
#'   (default `"#1B4F72"`).
#'
#' @return A named list with two elements:
#'   \describe{
#'     \item{interactive}{A `leaflet` htmlwidget (or `NULL` if
#'       `output_type = "static"`).}
#'     \item{static}{A `ggplot` object (or `NULL` if
#'       `output_type = "interactive"`).}
#'   }
#'
#' @details
#' Locations are geocoded using [tidygeocoder::geo()] with the
#' OpenStreetMap (`"osm"`) method. Results are cached in a temporary file
#' for the duration of the R session to avoid repeated API calls.
#'
#' The **interactive** version uses [leaflet::leaflet()] with
#' `CartoDB.Positron` tiles and circle markers with HTML popups listing
#' intervention titles.
#'
#' The **static** version uses [rnaturalearth::ne_countries()] for the
#' basemap and [ggplot2::geom_point()] for proportional symbols, styled
#' with [pg_theme()].
#'
#' @examples
#' \dontrun{
#' bib   <- pg_read_bib("references.bib")
#' extra <- pg_read_extra("extra.csv")
#' data  <- pg_merge_inputs(bib, extra) |> pg_classify()
#' maps  <- pg_map_seminars(data)
#' maps$interactive         # open in viewer
#' print(maps$static)       # static PDF-ready
#' }
#'
#' @export
pg_map_seminars <- function(data,
                            output_type = "both",
                            theme_color = "#1B4F72") {

  set.seed(2024L)

  # ── Validate inputs ──────────────────────────────────────────────────────
  if (!is.data.frame(data)) {
    pg_msg("error",
           "L'argument 'data' doit \u00eatre un data.frame.",
           "Argument 'data' must be a data.frame.")
    stop("Invalid 'data' argument.", call. = FALSE)
  }

  output_type <- match.arg(output_type, c("both", "interactive", "static"))

  required_cols <- c("type_classified", "title")
  missing_cols  <- setdiff(required_cols, names(data))
  if (length(missing_cols) > 0L) {
    pg_msg("error",
           paste0("Colonnes manquantes : ", paste(missing_cols, collapse = ", ")),
           paste0("Missing columns: ", paste(missing_cols, collapse = ", ")))
    stop("Missing required columns.", call. = FALSE)
  }

  if (!pg_hex_valid(theme_color)) {
    pg_msg("warn",
           "Couleur invalide, utilisation de #1B4F72.",
           "Invalid colour, falling back to #1B4F72.")
    theme_color <- "#1B4F72"
  }

  # ── Filter seminars and conferences ──────────────────────────────────────
  seminars <- data |>
    filter(.data$type_classified %in% c("seminar", "conference"))

  if (nrow(seminars) == 0L) {
    pg_msg("warn",
           "Aucun s\u00e9minaire ou conf\u00e9rence trouv\u00e9 dans les donn\u00e9es.",
           "No seminars or conferences found in the data.")
    return(list(interactive = NULL, static = NULL))
  }

  pg_msg("info",
         glue("{nrow(seminars)} s\u00e9minaires/conf\u00e9rences trouv\u00e9(e)s."),
         glue("{nrow(seminars)} seminars/conferences found."))

  # ── Extract and clean city + country ─────────────────────────────────────
  seminars <- seminars |>
    mutate(
      city_clean    = tidyr::replace_na(
        if ("city" %in% names(seminars)) .data$city else NA_character_,
        ""
      ),
      country_clean = tidyr::replace_na(
        if ("country" %in% names(seminars)) .data$country else NA_character_,
        ""
      )
    ) |>
    filter(
      nchar(str_trim(.data$city_clean)) > 0L |
        nchar(str_trim(.data$country_clean)) > 0L
    )

  if (nrow(seminars) == 0L) {
    pg_msg("warn",
           "Aucune localisation (ville/pays) disponible pour la carte.",
           "No location (city/country) available for the map.")
    return(list(interactive = NULL, static = NULL))
  }

  # ── Geocode locations ───────────────────────────────────────────────────
  locations <- seminars |>
    select(city = "city_clean", country = "country_clean") |>
    distinct()

  geocoded <- tryCatch(
    pg_geocode_cached(locations),
    error = function(e) {
      pg_msg("error",
             glue("Erreur lors du g\u00e9ocodage : {conditionMessage(e)}"),
             glue("Geocoding error: {conditionMessage(e)}"))
      locations |>
        mutate(lat = NA_real_, long = NA_real_)
    }
  )

  # Merge geocoded coordinates back
  seminars <- seminars |>
    left_join(
      geocoded,
      by = c("city_clean" = "city", "country_clean" = "country")
    ) |>
    filter(!is.na(.data$lat), !is.na(.data$long))

  if (nrow(seminars) == 0L) {
    pg_msg("warn",
           "Aucune coordonn\u00e9e valide apr\u00e8s g\u00e9ocodage.",
           "No valid coordinates after geocoding.")
    return(list(interactive = NULL, static = NULL))
  }

  pg_msg("info",
         glue("{nrow(seminars)} intervention(s) g\u00e9olocalis\u00e9e(s)."),
         glue("{nrow(seminars)} intervention(s) geolocated."))

  # ── Aggregate by coordinates ─────────────────────────────────────────────
  map_data <- seminars |>
    group_by(.data$lat, .data$long, .data$city_clean, .data$country_clean) |>
    summarise(
      n      = n(),
      titles = list(.data$title),
      .groups = "drop"
    )

  # ── INTERACTIVE version (leaflet) ─────────────────────────────────────────
  leaflet_obj <- NULL
  if (output_type %in% c("both", "interactive")) {
    leaflet_obj <- tryCatch({
      # Build HTML popups
      popups <- purrr::map_chr(seq_len(nrow(map_data)), function(i) {
        row     <- map_data[i, ]
        loc_lbl <- paste0(row$city_clean, ", ", row$country_clean)
        ttls    <- unlist(row$titles)
        ttls    <- purrr::map_chr(ttls, ~ pg_truncate(.x, n = 60L))
        titles_html <- paste0("<li>", htmltools::htmlEscape(ttls), "</li>",
                              collapse = "")
        paste0(
          '<div style="font-family:Lato,Helvetica,sans-serif;',
          'max-width:280px;">',
          '<strong style="color:', theme_color, ';font-size:13px;">',
          htmltools::htmlEscape(loc_lbl), '</strong>',
          '<br><span style="font-size:11px;color:#666;">',
          row$n, ' intervention(s)</span>',
          '<ul style="margin:4px 0;padding-left:16px;font-size:11px;">',
          titles_html,
          '</ul></div>'
        )
      })

      leaflet::leaflet(data = map_data) |>
        leaflet::addProviderTiles("CartoDB.Positron") |>
        leaflet::addCircleMarkers(
          lng         = ~long,
          lat         = ~lat,
          radius      = ~sqrt(n) * 5,
          color       = theme_color,
          fillColor   = theme_color,
          fillOpacity = 0.65,
          weight      = 1.5,
          popup       = popups
        )
    }, error = function(e) {
      pg_msg("warn",
             glue("Carte interactive non g\u00e9n\u00e9r\u00e9e : {conditionMessage(e)}"),
             glue("Interactive map not generated: {conditionMessage(e)}"))
      NULL
    })
  }

  # ── STATIC version (ggplot2 + sf) ────────────────────────────────────────
  ggplot_obj <- NULL
  if (output_type %in% c("both", "static")) {
    ggplot_obj <- tryCatch({
      # Load world basemap
      world <- rnaturalearth::ne_countries(
        scale       = "medium",
        returnclass = "sf"
      )

      ggplot2::ggplot() +
        ggplot2::geom_sf(
          data     = world,
          fill     = "#F5F5F5",
          color    = "white",
          linewidth = 0.2
        ) +
        ggplot2::geom_point(
          data = map_data,
          ggplot2::aes(
            x    = .data$long,
            y    = .data$lat,
            size = .data$n
          ),
          color = theme_color,
          alpha = 0.8
        ) +
        ggplot2::scale_size_continuous(
          range = c(3, 12),
          name  = "Interventions"
        ) +
        ggplot2::coord_sf(expand = FALSE) +
        pg_theme(base_color = theme_color) +
        ggplot2::labs(
          title   = "Carte des s\u00e9minaires et conf\u00e9rences | Seminar & Conference Map",
          caption = "publigraphics | OpenStreetMap geocoding"
        ) +
        ggplot2::theme(
          axis.text  = ggplot2::element_blank(),
          axis.title = ggplot2::element_blank(),
          axis.ticks = ggplot2::element_blank()
        )
    }, error = function(e) {
      pg_msg("warn",
             glue("Carte statique non g\u00e9n\u00e9r\u00e9e : {conditionMessage(e)}"),
             glue("Static map not generated: {conditionMessage(e)}"))
      NULL
    })
  }

  pg_msg("success",
         "Carte des s\u00e9minaires g\u00e9n\u00e9r\u00e9e avec succ\u00e8s.",
         "Seminar map generated successfully.")

  list(interactive = leaflet_obj, static = ggplot_obj)
}


# ── 2. Keyword Network for Seminars ────────────────────────────────────────

#' Keyword Network of Seminar Interventions
#'
#' Builds a bipartite keyword network centred on the researcher, with
#' peripheral nodes representing the top keywords extracted from seminar
#' titles and keyword fields. The central node represents the author and
#' theme nodes are sized by frequency.
#'
#' @param data A data frame (typically from [pg_classify()]) containing at
#'   least `type_classified`, `title`, and optionally `keywords` columns.
#' @param author_name Character. Name of the researcher displayed as
#'   the central node.
#' @param theme_color Character. Base hex colour for the central node and
#'   palette generation (default `"#1B4F72"`).
#'
#' @return A `ggplot` object (from [ggraph]).
#'
#' @details
#' Keywords are extracted from the `title` and `keywords` columns of
#' seminars and conferences. After tokenisation and stopword removal
#' (French + English), the top 20 most frequent keywords become
#' peripheral nodes in the network.
#'
#' The network is built with [tidygraph::tbl_graph()] and laid out
#' with the `"stress"` algorithm (seed 2024). Edges connect the central
#' author node to each keyword; node sizes reflect frequency.
#'
#' @examples
#' \dontrun{
#' bib   <- pg_read_bib("references.bib")
#' extra <- pg_read_extra("extra.csv")
#' data  <- pg_merge_inputs(bib, extra) |> pg_classify()
#' net   <- pg_network_seminars(data, author_name = "Paul Wambo")
#' print(net)
#' }
#'
#' @export
pg_network_seminars <- function(data,
                                author_name,
                                theme_color = "#1B4F72") {

  set.seed(2024L)

  # ── Validate inputs ──────────────────────────────────────────────────────
  if (!is.data.frame(data)) {
    pg_msg("error",
           "L'argument 'data' doit \u00eatre un data.frame.",
           "Argument 'data' must be a data.frame.")
    stop("Invalid 'data' argument.", call. = FALSE)
  }

  if (missing(author_name) || is.null(author_name) ||
      nchar(str_trim(author_name)) == 0L) {
    pg_msg("error",
           "Le nom de l'auteur (author_name) est requis.",
           "Author name (author_name) is required.")
    stop("Missing 'author_name' argument.", call. = FALSE)
  }

  required_cols <- c("type_classified", "title")
  missing_cols  <- setdiff(required_cols, names(data))
  if (length(missing_cols) > 0L) {
    pg_msg("error",
           paste0("Colonnes manquantes : ", paste(missing_cols, collapse = ", ")),
           paste0("Missing columns: ", paste(missing_cols, collapse = ", ")))
    stop("Missing required columns.", call. = FALSE)
  }

  if (!pg_hex_valid(theme_color)) {
    pg_msg("warn",
           "Couleur invalide, utilisation de #1B4F72.",
           "Invalid colour, falling back to #1B4F72.")
    theme_color <- "#1B4F72"
  }

  # ── Filter seminars and conferences ──────────────────────────────────────
  seminars <- data |>
    filter(.data$type_classified %in% c("seminar", "conference"))

  if (nrow(seminars) == 0L) {
    pg_msg("warn",
           "Aucun s\u00e9minaire ou conf\u00e9rence trouv\u00e9.",
           "No seminars or conferences found.")
    return(ggplot2::ggplot() + ggplot2::theme_void())
  }

  pg_msg("info",
         glue("{nrow(seminars)} s\u00e9minaires/conf\u00e9rences pour le r\u00e9seau."),
         glue("{nrow(seminars)} seminars/conferences for the network."))

  # ── Build corpus from titles + keywords ─────────────────────────────────
  corpus_df <- seminars |>
    mutate(
      doc_id = row_number(),
      text   = paste(
        tidyr::replace_na(.data$title, ""),
        tidyr::replace_na(
          if ("keywords" %in% names(seminars)) {
            purrr::map_chr(.data$keywords, function(kw) {
              if (is.null(kw) || all(is.na(kw))) return("")
              paste(kw, collapse = " ")
            })
          } else {
            ""
          },
          ""
        )
      )
    ) |>
    select("doc_id", "text")

  # ── Tokenise ────────────────────────────────────────────────────────────
  tokens <- tryCatch({
    corpus_df |>
      tidytext::unnest_tokens(output = "word", input = "text")
  }, error = function(e) {
    pg_msg("error",
           "Erreur lors de la tokenisation.",
           "Error during tokenisation.")
    return(NULL)
  })

  if (is.null(tokens) || nrow(tokens) == 0L) {
    pg_msg("warn",
           "Aucun token extrait.",
           "No tokens extracted.")
    return(ggplot2::ggplot() + ggplot2::theme_void())
  }

  # ── Remove stopwords (French + English) ────────────────────────────────
  stopwords_combined <- tryCatch({
    sw <- tibble(word = character(0L))
    sw_en <- tidytext::get_stopwords(language = "en")
    sw    <- bind_rows(sw, sw_en |> select("word"))
    sw_fr <- tidytext::get_stopwords(language = "fr", source = "snowball")
    sw    <- bind_rows(sw, sw_fr |> select("word"))
    sw |> distinct()
  }, error = function(e) {
    pg_msg("warn",
           "Impossible de charger les mots vides.",
           "Unable to load stopwords.")
    tibble(word = character(0L))
  })

  tokens_clean <- tokens |>
    filter(
      !(.data$word %in% stopwords_combined$word),
      !str_detect(.data$word, "^[0-9]+$"),
      nchar(.data$word) >= 3L
    )

  if (nrow(tokens_clean) == 0L) {
    pg_msg("warn",
           "Aucun mot restant apr\u00e8s filtrage.",
           "No words remaining after filtering.")
    return(ggplot2::ggplot() + ggplot2::theme_void())
  }

  # ── Top 20 keywords by frequency ────────────────────────────────────────
  top_keywords <- tokens_clean |>
    count(.data$word, name = "freq") |>
    arrange(dplyr::desc(.data$freq)) |>
    slice_head(n = 20L)

  if (nrow(top_keywords) == 0L) {
    pg_msg("warn",
           "Pas assez de mots-cl\u00e9s pour construire le r\u00e9seau.",
           "Not enough keywords to build the network.")
    return(ggplot2::ggplot() + ggplot2::theme_void())
  }

  pg_msg("info",
         glue("{nrow(top_keywords)} mots-cl\u00e9s retenus pour le r\u00e9seau."),
         glue("{nrow(top_keywords)} keywords retained for the network."))

  # ── Build bipartite graph ──────────────────────────────────────────────
  graph <- tryCatch({
    # Nodes: central author + keyword nodes
    nodes <- tibble(
      name = c(author_name, top_keywords$word),
      type = c("author", rep("keyword", nrow(top_keywords))),
      size = c(15, scales::rescale(top_keywords$freq, to = c(4, 12)))
    )

    # Edges: author -> each keyword
    edges <- tibble(
      from = rep(author_name, nrow(top_keywords)),
      to   = top_keywords$word,
      weight = top_keywords$freq
    )

    tidygraph::tbl_graph(
      nodes = nodes,
      edges = edges,
      directed = FALSE
    )
  }, error = function(e) {
    pg_msg("error",
           glue("Erreur lors de la construction du graphe : {conditionMessage(e)}"),
           glue("Error building graph: {conditionMessage(e)}"))
    return(NULL)
  })

  if (is.null(graph)) {
    return(ggplot2::ggplot() + ggplot2::theme_void())
  }

  # ── Generate palette ───────────────────────────────────────────────────
  # Lighter shade for keyword nodes
  keyword_color <- pg_palette(theme_color, n = 3L, type = "sequential")[2L]

  # ── Plot with ggraph ───────────────────────────────────────────────────
  p <- tryCatch({
    ggraph::ggraph(graph, layout = "stress") +
      ggraph::geom_edge_link(
        ggplot2::aes(width = .data$weight),
        alpha    = 0.3,
        color    = "#AAAAAA",
        show.legend = FALSE
      ) +
      ggraph::scale_edge_width_continuous(range = c(0.5, 2.5)) +
      ggraph::geom_node_point(
        ggplot2::aes(
          size  = .data$size,
          color = .data$type
        ),
        show.legend = FALSE
      ) +
      ggplot2::scale_color_manual(
        values = c("author" = theme_color, "keyword" = keyword_color)
      ) +
      ggplot2::scale_size_identity() +
      ggraph::geom_node_text(
        ggplot2::aes(label = .data$name),
        repel      = TRUE,
        size       = 3.2,
        color      = "#333333",
        max.overlaps = 20L
      ) +
      pg_theme(base_color = theme_color) +
      ggplot2::labs(
        title   = glue("R\u00e9seau th\u00e9matique des s\u00e9minaires | Seminar Keyword Network"),
        subtitle = author_name,
        caption  = "publigraphics | Layout: stress"
      ) +
      ggplot2::theme(
        axis.text   = ggplot2::element_blank(),
        axis.title  = ggplot2::element_blank(),
        axis.ticks  = ggplot2::element_blank(),
        panel.grid  = ggplot2::element_blank()
      )
  }, error = function(e) {
    pg_msg("error",
           glue("Erreur lors de la cr\u00e9ation du graphique r\u00e9seau : {conditionMessage(e)}"),
           glue("Error creating network plot: {conditionMessage(e)}"))
    ggplot2::ggplot() + ggplot2::theme_void()
  })

  pg_msg("success",
         "R\u00e9seau th\u00e9matique des s\u00e9minaires g\u00e9n\u00e9r\u00e9.",
         "Seminar keyword network generated.")

  p
}

