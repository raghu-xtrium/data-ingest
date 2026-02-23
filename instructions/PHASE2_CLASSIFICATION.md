
***

## `instructions/PHASE2_CLASSIFICATION.md`

```markdown
# Phase 2 — Page Classification

## Objective
For each actionable URL from Phase 1, confirm its page type and
determine which schemas to apply in Phase 3.

## LLM
Gemini Flash via complete(task_type="classification", ...)
This step is fast and cheap — Claude is not used here.

## Tool
Firecrawl scrape() with formats: ["markdown"]
Pass only the first 2000 characters to the LLM.

## Classification Prompt

SYSTEM:
You are classifying a web page from a materials supplier website.
Respond with valid JSON only. No explanation. No markdown.

USER:
Page URL: {url}

Page content (first 2000 chars):
{content_preview}

Respond with exactly this JSON:
{
  "confirmed_page_type": "product_page|spec_sheet|pdf_datasheet|compliance_page|about_page|ignore",
  "contains_material_properties": true|false,
  "contains_certifications": true|false,
  "contains_regulations": true|false,
  "contains_company_info": true|false,
  "material_names_detected": ["up to 5 material or product names"],
  "skip_reason": "string if ignore, else null"
}

Rules:
- contains_material_properties = true only if numeric property values
  with units (MPa, °C, g/cm³, g/10min, etc.) are present in content
- contains_certifications = true if certification names are mentioned
  (ISO XXXX, IATF, AS9100, UL, USP, NADCAP, etc.)
- contains_regulations = true if regulation names are mentioned
  (RoHS, REACH, PFAS, ITAR, FDA CFR, Prop 65, etc.)
- contains_company_info = true if company name, HQ location,
  founding info, or manufacturing sites are present

## Phase 3 Routing Decision
After classification, route the page as follows:

  contains_material_properties = true  → extract with materials_graph_schema
  contains_certifications = true        → extract with regulations_graph_schema
  contains_regulations = true           → extract with regulations_graph_schema
  contains_company_info = true          → extract with supplier_graph_schema
  confirmed_page_type = "ignore"        → skip, log skip_reason
  confirmed_page_type = "pdf_datasheet" → route to PDF extraction branch

A single page can trigger multiple schemas. Run all that apply.

## Storage
LOCAL DEV:  Append to ./data/classification/{supplier_canonical_name}_classification.json
GCP:        Write to gs://{BUCKET}/classification/{supplier_canonical_name}_classification.json