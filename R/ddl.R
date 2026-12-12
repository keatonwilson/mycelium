schema_version <- 2L

ddl <- c(
  "CREATE TABLE myc_meta (key TEXT PRIMARY KEY, value JSON)",
  "CREATE TABLE myc_episodes (
    episode_id TEXT PRIMARY KEY, kind TEXT NOT NULL, content TEXT NOT NULL, context TEXT,
    content_hash TEXT NOT NULL, source TEXT NOT NULL, source_type TEXT NOT NULL,
    actor TEXT NOT NULL, chunk_ref TEXT, episode_time TIMESTAMP NOT NULL,
    time_basis TEXT NOT NULL, ontology_hash TEXT NOT NULL, ingested_at TIMESTAMP NOT NULL,
    status TEXT NOT NULL, error TEXT)",
  "CREATE INDEX myc_episodes_hash ON myc_episodes (content_hash)",
  "CREATE TABLE myc_entities (
    entity_id TEXT PRIMARY KEY, type TEXT NOT NULL, name TEXT NOT NULL, name_norm TEXT NOT NULL,
    summary TEXT, merged_into TEXT,
    created_at TIMESTAMP NOT NULL, updated_at TIMESTAMP NOT NULL)",
  "CREATE TABLE myc_attributes (
    attribute_id TEXT PRIMARY KEY, entity_id TEXT NOT NULL, mention TEXT NOT NULL, key TEXT NOT NULL,
    value JSON NOT NULL, episode_id TEXT NOT NULL, source_tier TEXT NOT NULL,
    valid_from TIMESTAMP NOT NULL, recorded_at TIMESTAMP NOT NULL, expired_at TIMESTAMP)",
  "CREATE TABLE myc_aliases (
    alias TEXT NOT NULL, alias_norm TEXT NOT NULL, entity_id TEXT NOT NULL,
    episode_id TEXT NOT NULL, method TEXT NOT NULL, score DOUBLE,
    PRIMARY KEY (alias_norm, entity_id, episode_id))",
  "CREATE TABLE myc_edges (
    edge_id TEXT PRIMARY KEY, relation TEXT NOT NULL, from_id TEXT NOT NULL, to_id TEXT NOT NULL,
    fact TEXT NOT NULL, attributes JSON, valid_from TIMESTAMP NOT NULL, valid_to TIMESTAMP,
    recorded_at TIMESTAMP NOT NULL, closed_at TIMESTAMP, expired_at TIMESTAMP,
    invalidated_by TEXT, episode_id TEXT NOT NULL, source_tier TEXT NOT NULL,
    contested BOOLEAN NOT NULL DEFAULT FALSE,
    own_valid_to TIMESTAMP, stance TEXT NOT NULL DEFAULT 'stated')",
  "CREATE TABLE myc_edge_support (
    edge_id TEXT NOT NULL, episode_id TEXT NOT NULL, evidence TEXT, grounded BOOLEAN NOT NULL,
    from_mention TEXT NOT NULL, to_mention TEXT NOT NULL, stance TEXT NOT NULL DEFAULT 'stated',
    said_by TEXT, PRIMARY KEY (edge_id, episode_id))",
  "CREATE TABLE myc_curation_log (
    action_id TEXT PRIMARY KEY, action TEXT NOT NULL, target_type TEXT NOT NULL,
    target_ids JSON NOT NULL, payload JSON NOT NULL, actor TEXT NOT NULL, reason TEXT,
    state TEXT NOT NULL, created_at TIMESTAMP NOT NULL, decided_at TIMESTAMP, decided_by TEXT)",
  "CREATE TABLE myc_embeddings (
    object_type TEXT NOT NULL, object_id TEXT NOT NULL, text_hash TEXT NOT NULL,
    embedding FLOAT[] NOT NULL, PRIMARY KEY (object_type, object_id))"
)

# Format 1 to 2: who said a fact and whether it was a proposal (stance).
migrate_v1 <- c(
  "ALTER TABLE myc_edges ADD COLUMN stance TEXT NOT NULL DEFAULT 'stated'",
  "ALTER TABLE myc_edge_support ADD COLUMN stance TEXT NOT NULL DEFAULT 'stated'",
  "ALTER TABLE myc_edge_support ADD COLUMN said_by TEXT"
)

meta_get <- function(con, key) {
  x <- DBI::dbGetQuery(con, "SELECT value FROM myc_meta WHERE key = ?", params = list(key))$value
  if (length(x) == 0) NULL else from_json(x)
}

meta_set <- function(con, key, value) {
  DBI::dbExecute(
    con,
    "INSERT INTO myc_meta VALUES (?, ?) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
    params = list(key, to_json(value))
  )
  invisible()
}
