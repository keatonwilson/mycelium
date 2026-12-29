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

### On a Claude subscription instead of API credit

`MYC_EVAL_BACKEND=cli` sends every model call through `claude -p` (Claude Code), so a run
uses a Claude subscription's limits rather than API credit (`inst/eval/cli.R`; self-check:
`Rscript inst/eval/test-cli.R`). Extraction and judgements are structured `--json-schema`
calls; Q&A gives `claude -p` the store (`ragnar::mcp_serve_store()`) and, for the mycelium
arm, the graph (`myc_mcp_server()`) as MCP tools; grading is one structured call per answer.
Each call skips plugins, MCP servers, skills and hooks (about 1k tokens of overhead instead of
354k) and drops `ANTHROPIC_API_KEY` from its environment, which would otherwise bill the API.
`MYC_EVAL_CLI_JOBS` (default 4) sets how many calls run at once. Results aren't comparable with
API runs (different system prompt and effort), so compare the two arms within one backend.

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

### AMI meetings (`MYC_EVAL_SET=ami`)

Twelve real meeting transcripts from the AMI Meeting Corpus (CC BY 4.0, see
`ami/NOTICE.md`): three teams, four meetings each, designing a TV remote. Plans change
across a series, people take on tasks, and some ideas are proposed and dropped.
`make-ami.R` builds the transcripts (speaker turns labelled by team colour and role, as
"Red Project Manager"; synthetic dates a week apart, since AMI meetings have none).
The 32 questions and the answer key were written by hand from the transcripts and checked
against AMI's own summaries, which are sometimes wrong: Red's final meeting puts an LCD back
and drops it again, and Red's kinetic battery came with a battery backup.

```sh
Rscript inst/eval/make-ami.R                     # already run; output committed
MYC_EVAL_SET=ami MYC_EVAL_CHUNK_SIZE=8000 Rscript inst/eval/run.R inst/eval/results/ami
```

Questions are tagged `decision`, `owner`, `change`, `proposal` and `preference`. The schema
(`ami/schema.R`) uses only what mycelium has today, so proposals and decisions both land as
facts. The answer key holds only 11 clear-cut facts (power sources, exclusions), so edge
precision undercounts; read recall and dates. `MYC_EVAL_CHUNK_SIZE=8000` makes 108
extraction calls instead of 556 at ragnar's default, and gives each chunk several turns of
context.

| Extraction | Q&A and grading | Entities | Edge recall | Dates right | Q&A: ragnar | Q&A: + mycelium | Cost |
|---|---|---|---|---|---|---|---|
| Haiku 5.5 | Haiku 5.5 | 21/22 | 0.82 | 77% | 85.9% | 67.2% | $0.50 |
| Sonnet 5.5 | (not run: API credit ran out) | 20/22 | 0.82 | 77% | | | about $10 |

By kind (Haiku), ragnar against + mycelium: change 0.81 / 0.38, decision 0.81 / 0.62,
proposal 0.80 / 0.60, owner 1.00 / 1.00, preference 0.92 / 0.92. Two of the Haiku run's
108 chunks failed on a fact with a blank endpoint (fixed since).

**On meetings, mycelium makes answers worse.** Where it loses:

1. **A stale "current" fact beats the transcript.** Haiku never extracted Red's switch back
   to batteries ("Do we have kinetic as well? No. Okay, just battery."), so "kinetic" stayed
   current, and the agent answered from it with confidence: "the records show no change".
   Every `change` question lost this way. A wrong current fact costs more than a missing one.
2. **The name rule blocks real changes in conversation.** Sonnet did extract that switch,
   but neither "Red remote" nor "regular battery" appears in its chunk, so the rule that a
   fact naming something its text doesn't mention can't end other facts made it a contest.
   Meetings rarely repeat full names. Sonnet's graph has 35 contested facts, Haiku's 19.
3. **Proposals are stored as facts and contest decisions.** "The Green remote is proposed to
   be powered by a rechargeable battery" contested the decided battery fact. The Sonnet graph
   queued 24 proposals of this kind for review.
4. **A change within one meeting can't be ordered.** Red's last meeting adds an LCD and then
   drops it; both facts carry the meeting's date, so they contest each other.
5. **Agents ask about teams, which aren't entities.** `myc_history("Team Red")` and
   `myc_list` failed with "No entity called" and the agent fell back on guesses.
6. **A sixth relation broke extraction outright.** With 6 entity types and 6 relations,
   every call failed with "compiled grammar is too large"; the schema went down to 5
   relations. A user's or a suggested schema can easily reach that size.

Owners and preferences were unaffected (both arms equal). Items 1 to 4 are what stance and
attribution (proposals that never close facts, speakers on facts, order within an episode)
are meant to fix; item 6 limits steering, which must split large schemas across calls.

#### Stance and attribution (December 2026), on the subscription backend

Facts now carry a stance (`stated`, `proposed`, `decided`) and who said them; proposals never
close or contest facts, later decisions adopt or reject them, a later statement in the same
chunk wins, and the name rule no longer needs the type's own word or the whole name of a
one-at-a-time value. Both graphs built through `claude -p` with Haiku 5.5:

| Graph | Entities | Edge recall | Dates right | Contested |
|---|---|---|---|---|
| Before stance | 21/22 | 0.91 | 77% | 27 of 345 facts (7.8%) |
| With stance | 22/22 | 0.91 | 85% | 22 of 500 facts (4.4%) |

- Red's final "Okay, just battery." now closes the earlier plan instead of being contested.
- 189 of 500 facts are proposals ("may run on", "could be powered by"); before, all were facts.
- The stance prompt leans cautious: Red's 19 January move to kinetic ("I really like this
  kinetic thing … what does anybody think?") and Blue's kinetic choice at its third meeting came
  out as proposals, so the graph misses kinetic as Red's plan in between.

**Q&A on the subscription backend isn't reliable yet**, so there are no answer scores here.
Through `claude -p` the ragnar arm scored 22% to 55% across attempts, against 85.9% for the same
tool and store through the API: its answers often said the store held only Team Red's
meetings, though a direct search returns the right ones. Measure answers through the API
(`MYC_EVAL_BACKEND` unset) with `run.R <dir> qa` on an existing graph.

Both graphs answered through the API (29 December 2026, Haiku 5.5, one run each, $0.57):

| Graph | Q&A: ragnar | Q&A: + mycelium | change | decision | proposal |
|---|---|---|---|---|---|
| Before stance | 81% | 73% | 0.63 / 0.75 | 0.81 / 0.63 | 0.70 / 0.40 |
| With stance | 77% | 77% | 0.56 / 0.56 | 0.75 / 0.81 | 0.60 / 0.60 |

By kind: ragnar / + mycelium. The ragnar arm is the same setup in both rows and moved 5 points,
so differences of that size are noise. With stance, mycelium no longer does worse than ragnar
on meetings, but doesn't do better either. It still misses Red's kinetic plan of 19 January
(extracted as a proposal), and agents still ask `myc_list` about teams, which aren't entities.
