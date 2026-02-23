# Supplier Scraper — Project Intelligence

## Purpose
Agentic pipeline: supplier website URL → structured Neo4j knowledge graph.
Extracts products, specifications, certifications, standards from any 
industrial/chemical/biomedical/materials supplier website.

## SCHEMA CONTRACT — READ THIS FIRST EVERY SESSION
The canonical Neo4j graph schema lives at:
  ./schema/supplier_graph_schema.json
  ./schema/materials_graph_schema.json

Before writing ANY extraction or graph-loading code, read this file in full.
ALL node labels, relationship types, and property names in generated code 
MUST match this schema exactly. Do not invent node labels or relationships
not defined there. If the schema is ambiguous for a new data type encountered,
flag it and ask — never silently deviate.

## Stack
- Python 3.11+
- Firecrawl MCP — ALL web fetching goes through this. Never use requests, 
  httpx, or BeautifulSoup directly.
- LiteLLM — ALL LLM calls go through litellm.completion(). 
  Never import anthropic or google.generativeai directly.
- Neo4j (python driver) — graph storage
- JSONL files — ground truth extraction cache

## Model Routing Rules (in llm_router.py)
SCHEMA_INFERENCE_MODEL = "claude-sonnet-4-5"     # multi-page reasoning
BULK_EXTRACTION_MODEL  = "gemini/gemini-2.0-flash" # high-volume pages
PDF_EXTRACTION_MODEL   = "claude-sonnet-4-5"       # complex layout docs
CLASSIFICATION_MODEL   = "gemini/gemini-2.0-flash" # cheap URL tagging
Override via CLI: --model claude | --model gemini | --model auto (default)

## Extraction Rules — NEVER VIOLATE
1. Never invent a spec value. If not in scraped text, omit it.
2. Always preserve verbatim source text in the "raw" field.
3. Value ranges (e.g. "40–60") stored as-is — never pick one end.
4. Same property under multiple conditions = multiple spec objects.
5. Unit ambiguity → store entry anyway, set unit to null.

## State Management
- Checkpoint: ./data/state/{domain}_progress.json
- On startup: skip URLs already in urls_completed
- All failures: ./data/logs/errors.jsonl with reason

## Cost Guardrails
- Default MAX_PAGES = 200 (CLI override: --max-pages N)
- 1.5s sleep between all Firecrawl scrape calls
- Parse /robots.txt on startup — skip Disallow paths
- Print running token/credit estimate to console after each page