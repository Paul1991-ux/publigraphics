# publigraphics 0.3.0

## Breaking changes

* publigraphics no longer calls any external AI service. The package runs
  autonomously in R: no API key, no network call for text generation.
  `pg_check_api_key()` is removed. The arguments `api_key` / `cache_dir`
  (narrative functions) and `api_key_claude` (`generate_publigraphics()`) are
  still accepted but ignored, with a warning.
* `pg_run_all_narratives()` no longer returns `narrative_cached`; it returns
  `narrative_method` (`"extractive"`, `"template"` or `NA`).

## New features

* Offline extractive narratives: `pg_narrative_article()` selects the problem,
  key result, relevance and open question from the abstract using bilingual
  (FR/EN) cue lexicons. Every sentence is quoted verbatim, so nothing is
  invented. `pg_narrative_seminar()` builds a template from metadata.
* The HTML notebook now shows these narratives in the Top-5 article cards,
  with a note explaining how they were produced.
* `pg_example()` lists or locates the bundled demo files.
* `pg_card_article()`: the `narrative` argument is now optional. It reuses
  the `narrative_*` columns of `pg_run_all_narratives()` or extracts the
  narrative on the fly.
* Journal prestige in the Scientific Influence Index now uses the bundled
  `journal_rankings.csv` table (SJR quartiles) and an exact list of
  well-known journals, including regional and urban economics journals.
  Unknown journals receive a neutral score instead of being guessed from
  words such as "science" or "review" in their name.
* `generate_publigraphics(use_cache = TRUE)` keeps a geocoding cache in
  `output_dir`, so re-runs need no network access for known places.

## Bug fixes

* `pg_classify()` now classifies rows read by `pg_read_extra()` (their
  category is stored in `type_raw`): seminars, projects, awards, expertise
  and media from the supplementary CSV were all classified as `"other"`, so
  three of the six SII dimensions scored 0. Supervised theses are also
  recognised from the note field ("role:supervisor", "supervised by").
  On the Duflo demo data the SII goes from 35.8 to 67.9.
* `pg_score_articles()` no longer fails on the canonical `authors`
  list-column (author position and collaboration scores).

* Radar charts (`pg_radar_productions()`, `pg_sii_radar()`) are drawn with
  straight edges; `coord_polar()` used to bend them into arcs.
* `pg_card_article()` and the notebook cards escape HTML, read
  `journal_or_venue` and collapse author lists correctly.
* `pg_timeline_articles()` colours by venue by default, hides unreadable
  legends and no longer clips labels at the plot edges.
* LDA keyword extraction keeps a single term per topic on ties.
* `stopwords` is now declared in Imports (needed by `tidytext::get_stopwords()`).
* The Duflo replication script saves the word cloud correctly.

## Maintenance

* Maintainer e-mail updated to paulwambo02@gmail.com.
* GitHub Actions workflow for R CMD check (Ubuntu and Windows).

# publigraphics 0.2.0

* Scientific Influence Index (SII) and replication script.
# publigraphics 0.1.0

* Initial release.
* BibTeX/RIS/CSV parsing with standardised schema.
* Automatic classification into 12 canonical production types.
* Thematic word clouds (TF-IDF + LDA topic modelling).
* Co-authorship network visualisation.
* Geographic mapping of seminar interventions.
* Gantt charts for funded research projects.
* AI-generated narrative summaries via Anthropic Claude API.
* Premium HTML and PDF notebook generation.
* Bilingual interface (French / English).
* Demo data: Esther Duflo (MIT, Nobel Prize 2019).
