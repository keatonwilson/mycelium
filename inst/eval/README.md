# Evaluation

`run.R` compiles a corpus into a graph, scores it against a hand-checked answer key,
then asks questions twice: with ragnar's retrieval tool alone, and with ragnar plus
mycelium's tools. A model grades the answers (vitals, partial credit counts half).

```sh
Rscript inst/eval/run.R inst/eval/results/run1                 # the 20-note corpus
Rscript inst/eval/make-hard.R                                  # generate the harder corpus
MYC_EVAL_SET=hard Rscript inst/eval/run.R inst/eval/results/hard
```

Needs `ANTHROPIC_API_KEY` and a running Ollama with ragnar's default embedding model.
`MYC_EVAL_MODEL`, `MYC_EVAL_EFFORT`, `MYC_RESOLVE_LOW` and `MYC_RESOLVE_HIGH` change the settings.

- `corpus/`, `golden-*.csv`, `questions.csv`: 20 hand-written notes about four clients,
  with aliases, contact changes, pauses, older news that arrives late, and a confusable
  vendor name.
- `make-hard.R`: a seeded generator for 114 notes about 12 clients, 69 entities and 133
  facts, with confusable client names, repeated changes and late news. Its answer key
  is built from the same timeline.

## Results, December 2026

Claude Opus 5.5 at low effort, embeddings from Ollama (`embeddinggemma-2:270m`).

| Corpus | Embedding-only merges | Entities found, wrong merges | Fact F1 | Dates right | Q&A: ragnar | Q&A: + mycelium | Cost |
|---|---|---|---|---|---|---|---|
| 20 notes | on (0.92) | 22/22, 0 | 1.00 | 100% | 100% | 100% | ~$1.30 + compile |
| 114 notes | on (0.92) | 69/69, 3 | 0.82 | 82% | 98.75% | 100% | $4.65 |
| 114 notes | off | 69/69, 0 | 1.00 | 99.4% | 98.75% | 100% | $4.67 |

What this shows:

- Extraction and the temporal rules are accurate on clean notes.
- Embedding scores alone can't decide whether two names are the same entity:
  different studies scored 0.96 and true aliases 0.94. Matching on embeddings alone is
  now off by default, which fixed all three wrong merges without extra cost.
- On these corpora a strong model with ragnar retrieval already answers nearly every
  question, so mycelium adds little to answer accuracy here. The notes are short and
  state each change explicitly; the corpora don't yet test where the graph should
  matter more (long documents, many more notes than a search returns, contradictions
  between sources, and agent memory).

The first runs found two problems in the harness: ragnar's retrieval tool keeps a list
of chunks it has returned, and copies made by `ellmer::parallel_chat()` share it, so
`run.R` uses a fresh chat for every question.
