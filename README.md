# publigraphics

<!-- badges: start -->
[![R-CMD-check](https://github.com/Paul1991-ux/publigraphics/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/Paul1991-ux/publigraphics/actions/workflows/R-CMD-check.yaml)
[![Lifecycle: experimental](https://img.shields.io/badge/lifecycle-experimental-orange.svg)](https://lifecycle.r-lib.org/articles/stages.html#experimental)
<!-- badges: end -->

**Publication-ready academic portfolio notebooks and illustrated research
graphics, generated from bibliographic data, entirely within R.**

`publigraphics` parses BibTeX/RIS/CSV files, classifies productions into 12
types, and generates word clouds (TF-IDF + LDA), co-authorship networks,
geographic maps, Gantt charts, a Scientific Influence Index, extractive
narrative summaries and premium HTML/PDF notebooks. Bilingual FR/EN.

**Autonomous by design:** every text the package produces is computed locally
in R. No external AI service and no API key are needed. Narrative summaries
quote sentences from each abstract verbatim, so nothing is invented.

**Author:** Paul Wambo -- Universite de Dschang
([ORCID: 0009-0005-6062-9227](https://orcid.org/0009-0005-6062-9227))

## Installation

```r
# install.packages("remotes")
remotes::install_github("Paul1991-ux/publigraphics", subdir = "r-package")
```

## Quick example

```r
library(publigraphics)

# Full notebook from the bundled demo data (Esther Duflo bibliography)
generate_publigraphics(
  author_name    = "Esther Duflo",
  bib_file       = pg_example("duflo_articles.bib"),
  extra_data     = pg_example("duflo_extra.csv"),
  affiliation    = "Massachusetts Institute of Technology",
  output_formats = "html",
  language       = "en"
)

# Or step by step
articles   <- pg_read_bib(pg_example("duflo_articles.bib"))
classified <- pg_classify(articles)
narratives <- pg_run_all_narratives(classified, lang = "en", max_items = 5)
pg_card_article(narratives[1, ])
```

`pg_example()` with no argument lists the bundled demo files.

## Main features

- **Data import** -- BibTeX, RIS and CSV parsing with automatic field mapping
- **Classification** -- 12 academic production types (articles, books, chapters, theses, seminars, projects, awards, expertise, media, etc.)
- **Thematic analysis** -- TF-IDF word clouds and LDA topic modelling
- **Co-authorship networks** and **geographic mapping** of seminars
- **Timeline & Gantt** -- publication timelines and project Gantt charts
- **Scientific Influence Index** -- six-dimension score with radar chart
- **Offline narratives** -- problem, key result, relevance and open question, extracted verbatim from abstracts
- **Premium notebooks** -- styled HTML and PDF output with cover page
- **Bilingual** -- full French/English interface

## Documentation

- [Getting started vignette](https://paul1991-ux.github.io/publigraphics/articles/introduction.html)
- [Advanced customization](https://paul1991-ux.github.io/publigraphics/articles/advanced-customization.html)
- [Function reference](https://paul1991-ux.github.io/publigraphics/reference/index.html)

## Demo data

The package ships with a curated subset of Esther Duflo's bibliography for
demonstration and testing purposes (`pg_example()`).

## License

MIT (c) 2025 Paul Wambo
