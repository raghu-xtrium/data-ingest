# Phase 3 — Data Extraction

## Objective
Extract structured data from each classified page using the appropriate
schema(s) in ./schema/. Produce valid JSON that conforms exactly to the schema.

## Schema Loading
Never hardcode schemas into prompts. Always load dynamically:

```python
import json
from pathlib import Path

def load_schema(schema_name: str) -> str:
    path = Path("schema") / schema_name
    return json.dumps(json.loads(path.read_text()), indent=2)
```
Inject into prompts as:
schema_text = load_schema("materials_graph_schema.json")
user_prompt = f"...\n\nSCHEMA:\n{schema_text}\n\nCONTENT:\n{markdown}"

## LLM Routing
  Schema: supplier_graph_schema      → Use Gemini Flash  (task_type="bulk_extraction")
  Schema: materials_graph_schema     → Use Claude Sonnet (task_type="schema_inference")
  Schema: compliance_graph_schema   → Use Claude Sonnet (task_type="schema_inference")
  PDF datasheet branch               → Use Claude Sonnet (task_type="pdf_extraction")

Rationale: supplier pages are structurally simple (company info).
Material property extraction and compliance reasoning require Claude's
multi-step coherence.

## Tool
Firecrawl scrape() with formats: ["markdown", "links"]
For PDFs: Firecrawl scrape() with formats: ["markdown"] on the PDF URL directly.

## Core Extraction Rules (include verbatim in every extraction prompt)

1. Populate only fields where the source text provides explicit evidence.
   Leave all other fields null.
   A sparse but accurate record is always preferred over a complete
   but partially inferred one.

2. The "raw" field on every property object is mandatory and must never
   be null. Copy the verbatim sentence, table row, or text fragment
   exactly as it appeared. Never paraphrase or summarize.

3. For material properties: if the same property appears under multiple
   conditions (e.g. dry vs wet, 23°C vs 80°C, 1Hz vs 10Hz), create a
   separate property object for each condition.

4. For value fields: always use a string. Preserve ranges ("40-60"),
   qualitative values ("Excellent"), and conditionals ("> 200").
   Never pick one end of a range.

5. For numeric_value: populate only when value is a single unambiguous
   number. Must be null for ranges, qualitative, or conditional values.

6. For units: null if genuinely unknown. Do not guess.

7. For compliance_references and certification_references: extract the
   entity name exactly as it appears. Do not normalize or interpret.
   The loader handles normalization.

8. For canonical_name fields: leave null during extraction.
   The loader assigns and normalizes all canonical names.

9. For all ID fields (material_id, supplier_id, compliance_id,
   cross_graph_material_id): leave null during extraction.
   The loader assigns all IDs.

10. Do not infer hazard_flags, compliance status, or restriction details
    that are not explicitly stated on the page.

## Supplier Extraction Prompt

SYSTEM:
You are extracting structured data from a materials supplier website.
You must respond with valid JSON only that conforms exactly to the
provided schema. No explanation, no markdown code blocks, raw JSON only.

Apply these rules:
{CORE_EXTRACTION_RULES}

USER:
Extract all supplier information from the page below.

SCHEMA:
{load_schema("supplier_graph_schema.json")}

Page URL: {url}
Page content:
{markdown_content}

## Materials Extraction Prompt

SYSTEM:
You are extracting structured material property data from a supplier
product page. You must respond with valid JSON only that conforms
exactly to the provided schema. No explanation, no markdown, raw JSON.

Apply these rules:
{CORE_EXTRACTION_RULES}

USER:
Extract all material data from the page below.

SCHEMA:
{load_schema("materials_graph_schema.json")}

Page URL: {url}
Supplier: {supplier_canonical_name}
Page content:
{markdown_content}

## Compliance Extraction Prompt

SYSTEM:
You are extracting regulatory compliance, standards, and certification
data from a materials supplier website. You must respond with valid
JSON only that conforms exactly to the provided schema.
No explanation, no markdown, raw JSON only.

Apply these rules:
{CORE_EXTRACTION_RULES}

Additional compliance rules:

- compliance_entity_type must be assigned for every record:
    regulation = legal instrument imposed by a government body
    standard   = technical document published by a standards body
    certification = third-party attestation held by supplier or product
- Do not evaluate or verify compliance claims. Extract only what the page explicitly asserts.

USER:
Extract all compliance data from the page below.

SCHEMA:
{load_schema("compliance_graph_schema.json")}

Page URL: {url}
Page type: {page_type}
Supplier canonical name: {supplier_canonical_name}
Material canonical name: {material_canonical_name or "null"}
Page content:
{markdown_content}

## PDF Datasheet Branch
When page_type = "pdf_datasheet":
1. Scrape PDF URL via Firecrawl scrape() with formats: ["markdown"]
2. Use Claude Sonnet with task_type="pdf_extraction"
3. Extract both materials and compliance schemas in one call:
Return JSON with two keys:
{
"material_record": { ...conforms to materials_graph_schema... },
"compliance_record": { ...conforms to regulations_graph_schema... }
}
4. Apply all core extraction rules

Storage
Extracted records are not written to files. They are passed directly
to the Neo4j loader function in the same pipeline execution.

LOCAL DEV ONLY: Optionally write a debug copy to
./data/extracted/suppliers/{supplier_canonical_name}supplier.json
./data/extracted/materials/{supplier_canonical_name}{url_slug}.json
./data/extracted/compliance/{supplier_canonical_name}_{url_slug}.json
Controlled by DEBUG_WRITE_EXTRACTED=true env var.

GCP: Extracted JSON is passed in-memory to load_to_neo4j().
If a dead-letter queue is needed for failed loads, write to
gs://{BUCKET}/failed/{timestamp}_{url_slug}.json