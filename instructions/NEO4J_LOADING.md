# Neo4j Loading — load_to_neo4j.py

## Before Writing Any Code
Read ID_MANAGEMENT.md in full. All ID resolution logic,
normalization functions, MERGE strategies, relationship
Cypher, and index definitions are specified there.
Do not deviate from those specifications.

## Environment
The loader runs in the same Cloud Run container as the scraper.
It connects to Neo4j via the NEO4J_URI, NEO4J_USER, NEO4J_PASSWORD
environment variables. These are injected at Cloud Run deploy time
from Secret Manager — never hardcoded.

## Startup Sequence — init() — run once per container cold start
  1. Call init_neo4j(): create all constraints and indexes
     from ID_MANAGEMENT.md. Uses IF NOT EXISTS — safe to re-run.
  2. Call seed_compliance_nodes(): read ./data/seeds/compliance_seeds.json
     and MERGE each entry using resolve_compliance_id().
     Log counts: created vs already existed.

## Processing Order
Process files in this order to ensure foreign keys resolve correctly:
  1. Supplier records     → creates Supplier nodes
  2. Material records     → creates Material nodes + [:SUPPLIES] edges
                            + [:VARIANT_OF] edges
  3. Compliance records   → creates ComplianceEntity nodes
                            + all compliance relationship edges

## Loading Logic Per Record Type

### Supplier Record
  1. resolve_supplier_id(record) → supplier_id
  2. normalize_canonical_name(company_name) → canonical_name
  3. MERGE Supplier node on supplier_id
  4. For each item in certification_references:
       resolve_compliance_id(entity_name, "certification") → compliance_id
       MERGE Certification node
       MERGE [:HOLDS_CERTIFICATION] edge with relationship properties
  5. For each item in regulation_references:
       resolve_compliance_id(entity_name, "regulation") → compliance_id
       MERGE Regulation node
       MERGE [:CLAIMS_COMPLIANCE] edge with relationship properties
  6. Cache products_offered for [:SUPPLIES] edge creation after
     material records are loaded

### Material Record
  1. resolve_material_id(record) → material_id
  2. normalize_canonical_name(material_name) → canonical_name
  3. MERGE Material node on material_id
  4. Resolve supplier_id from supplier_context.supplier_canonical_name
  5. MERGE [:SUPPLIES] edge from Supplier to Material
  6. If is_variant = true AND base_material_canonical_name is populated:
       resolve base material node (create stub if missing)
       MERGE [:VARIANT_OF] edge
  7. For each item in standards_referenced:
       resolve_compliance_id(standard_name, "standard") → compliance_id
       MERGE Standard node
       MERGE [:TESTED_AGAINST] edge
  8. For each item in compliance_references:
       resolve_compliance_id(entity_name, compliance_entity_type) → id
       MERGE ComplianceEntity node with correct type label
       MERGE appropriate relationship edge based on compliance_entity_type:
         regulation    → [:HAS_COMPLIANCE_STATUS]
         standard      → [:TESTED_AGAINST]
         certification → [:HOLDS_CERTIFICATION]

### Compliance Record
  1. Resolve supplier_id from context.supplier_canonical_name
  2. Resolve material_id from context.material_canonical_name (if present)
  3. For each item in compliance_records:
       resolve_compliance_id(entity_name, compliance_entity_type) → id
       MERGE ComplianceEntity node with correct type label and all fields
       MERGE relationship edge based on claim_level and compliance_entity_type:
         claim_level=company + regulation    → Supplier [:CLAIMS_COMPLIANCE] → Regulation
         claim_level=company + certification → Supplier [:HOLDS_CERTIFICATION] → Certification
         claim_level=material + regulation   → Material [:HAS_COMPLIANCE_STATUS] → Regulation
         claim_level=material + standard     → Material [:TESTED_AGAINST] → Standard
         claim_level=material + certification→ Material [:HOLDS_CERTIFICATION] → Certification
         claim_level=site + certification    → Supplier [:HOLDS_CERTIFICATION] → Certification
       If certification_fields.underlying_standard is populated:
         resolve Standard node for underlying_standard
         MERGE [:ATTESTS_TO] edge from Certification to Standard

## Error Handling
  - Never raise on a single record failure. Log and continue.
  - Failed records go to dead-letter storage:
    LOCAL DEV: ./logs/load_errors.log
    GCP:       gs://{BUCKET}/failed/{timestamp}_{record_id}.json
               + structured log entry to Cloud Logging

## Logging
  All log output uses Python's standard logging module at INFO level.
  LOCAL DEV: StreamHandler to stdout, FileHandler to ./logs/
  GCP:       StreamHandler to stdout only — Cloud Run captures stdout
             into Cloud Logging automatically. No file writes on GCP.
  Set LOG_DESTINATION env var: "local" | "gcp"

## Verification Queries — run after each load batch
Log output of these queries to confirm correctness:

  // Node counts
  MATCH (m:Material) RETURN count(m) AS materials;
  MATCH (s:Supplier) RETURN count(s) AS suppliers;
  MATCH (c:ComplianceEntity) RETURN count(c) AS compliance_entities;
  MATCH (r:Regulation) RETURN count(r) AS regulations;
  MATCH (s:Standard) RETURN count(s) AS standards;
  MATCH (c:Certification) RETURN count(c) AS certifications;

  // Relationship counts
  MATCH ()-[r:SUPPLIES]->() RETURN count(r) AS supplies_edges;
  MATCH ()-[r:VARIANT_OF]->() RETURN count(r) AS variant_edges;
  MATCH ()-[r:HOLDS_CERTIFICATION]->() RETURN count(r) AS cert_edges;
  MATCH ()-[r:HAS_COMPLIANCE_STATUS]->() RETURN count(r) AS compliance_edges;
  MATCH ()-[r:TESTED_AGAINST]->() RETURN count(r) AS tested_edges;
  MATCH ()-[r:ATTESTS_TO]->() RETURN count(r) AS attests_edges;

  // Orphan checks
  MATCH (m:Material) WHERE NOT (m)<-[:SUPPLIES]-() RETURN count(m) AS orphan_materials;
  MATCH (s:Supplier) WHERE NOT (s)-[:SUPPLIES]->() RETURN count(s) AS empty_suppliers;

  // Stub nodes (base materials created without full data)
  MATCH (m:Material {is_stub: true}) RETURN m.canonical_name, m.material_id;

### GCP Architecture Note
On Cloud Run, the container filesystem is ephemeral.
- No persistent file writes except to GCS
- Discovery and classification JSON stored in GCS
- Extracted records passed in-memory to loader — not written to disk unless DEBUG_WRITE_EXTRACTED=true (local dev only)
- All logs go to stdout → Cloud Logging
- Seed file (./data/seeds/compliance_seeds.json) is bundled in the container image at build time — it is a committed repo file, not runtime-generated