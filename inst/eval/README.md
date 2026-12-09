# Evaluation

`run.R` compiles a corpus into a graph, scores it against a hand-checked answer key,
then asks questions twice: with ragnar's retrieval tool alone, and with ragnar plus
mycelium's tools. A model grades the answers (vitals, partial credit counts half).

```sh
Rscript inst/eval/run.R inst/eval/results/run1                 # the 20-note corpus
Rscript inst/eval/make-hard.R                                  # generate the harder corpus
MYC_EVAL_SET=hard Rscript inst/eval/run.R inst/eval/results/hard
Rscript inst/eval/make-graph.R                                 # generate the graph corpus
MYC_EVAL_SET=graph MYC_EVAL_DRY=1 Rscript inst/eval/run.R /tmp/dry   # free: calls and tokens
MYC_EVAL_SET=graph Rscript inst/eval/run.R inst/eval/results/graph
```

Needs `ANTHROPIC_API_KEY` and a running Ollama with ragnar's default embedding model.
`MYC_EVAL_MODEL` (extraction), `MYC_EVAL_QA_MODEL` and `MYC_EVAL_GRADER_MODEL` (default: the
extraction model), `MYC_EVAL_EFFORT`, `MYC_RESOLVE_LOW` and `MYC_RESOLVE_HIGH` change the settings.

- `corpus/`, `golden-*.csv`, `questions.csv`: 20 hand-written notes about four clients,
  with aliases, contact changes, pauses, older news that arrives late, and a confusable
  vendor name.
- `make-hard.R`: a seeded generator for 114 notes about 12 clients, 69 entities and 133
  facts, with confusable client names, repeated changes and late news. Its answer key
  is built from the same timeline.
- `make-graph.R`: a seeded generator for the cases where the graph should change the
  answer. It writes 161 notes and 6 memory notes about 20 clients (313 facts) and 63
  questions, each tagged with a `kind` and scored separately:
  - `count`, `list` and `hop` need more notes than a search returns. Besides the
    grader's verdict, `list` and `hop` answers get `list_overlap`, an F1 over the
    entities named, because the grader gives a 14-item list with one wrong item the same
    half credit as one with seven.
  - `long` facts appear only in quarterly reviews of about 2,000 words, under a client
    heading, with "they" instead of the client's name.
  - `stale` questions are about clients that a late planning document still lists with
    their January contacts.
  - `memory_user` questions expect a user's newer correction as the answer, although
    mycelium trusts documents more and holds the note for review, so they show whether
    that rule costs answers. `memory_agent` questions expect the documented contact
    over an agent's wrong guess.
  
  Memory goes to both arms: to the graph through `myc_add_episode()`, and to the ragnar
  store as notes that say who wrote them. The dry run counts 205 extraction calls and
  about 120k input tokens, but extraction is a small part of the bill: entity and fact
  judgements, answering and grading bring a full run to about 2 million input tokens.
  Measured in December 2026, a run costs about $6.60 on Sonnet 5.5 and $0.35 on Haiku
  5.5; expect roughly twice the Sonnet cost on Opus 5.5.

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

### Graph corpus (`MYC_EVAL_SET=graph`)

161 notes and quarterly reviews, 6 memory notes, 63 questions. The same model extracts,
answers and grades.

| Model | Entities | Fact F1 | Dates right | Q&A: ragnar | Q&A: + mycelium | Cost |
|---|---|---|---|---|---|---|
| Haiku 5.5 | 138/140 | 0.95 | 84% | 85.7% | 88.9% | $0.35 |
| Sonnet 5.5 | 139/140 | 1.00 | 93% | 87.3% | 92.9% | $6.57 |

On Sonnet every remaining miss was a `list` or `hop` question with 8 to 12 answers:
search returns a ranked handful, so the lists came back short. `myc_list` (every fact of
a relation, optionally for one entity) was added for these; it is not in these numbers.
With it (Haiku, run 5's graph) the lists came back complete, and every list and hop miss
was one or two items off, from errors in the graph (overlap 0.76 to 0.97); the grader's
score didn't move.

Haiku graphs vary from run to run with no change to extraction: fact F1 0.95, 0.99 and
0.97 and dates right 84%, 91% and 87% over runs 4 to 6 (run 6, 8 December, had the
rule that contests facts naming something their text doesn't mention, and lost 8
chunks to network timeouts). Q&A on run 6 didn't finish: answering stalled for hours
on an unstable connection, and one request waited 16 minutes despite
`MYC_EVAL_TIMEOUT`.

The first runs found two problems in the harness: ragnar's retrieval tool keeps a list
of chunks it has returned, and copies made by `ellmer::parallel_chat()` share it, so
`run.R` uses a fresh chat for every question.
