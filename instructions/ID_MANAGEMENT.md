# Xtrium ID Management

## Governing Principle
Xtrium uses internal UUIDs as the ONLY Neo4j primary key and cross-graph
join key. External IDs (CAS, UNS, DUNS, ICSD, InChIKey) and canonical
names are node properties used exclusively for deduplication lookups —
never as primary keys. This protects the graph from breaking when
external ID systems change or when entities lack standard identifiers.

---

## Canonical Name Normalization
Apply this function to ALL canonical_name values before any lookup or write.
This is the single normalization rule — no exceptions.

```python
import re

def normalize_canonical_name(name: str) -> str:
    name = name.lower().strip()
    name = re.sub(r'[^a-z0-9\-]', '-', name)  # replace non-alphanumeric with hyphen
    name = re.sub(r'-+', '-', name)             # collapse multiple hyphens
    name = name.strip('-')                       # trim leading/trailing hyphens
    return name
```

Examples:
"PA-66" → "pa-66"
"Polyamide 66" → "polyamide-66"
"PTFE (Grade A)" → "ptfe-grade-a"
"Ti-6Al-4V" → "ti-6al-4v"
"ISO 9001:2015" → "iso-9001-2015"
"ISO9001" → "iso9001"
"RoHS 3" → "rohs-3"
"FDA 21 CFR 177.1520"→ "fda-21-cfr-177-1520"
"Prop 65" → "prop-65"
"Dow Chemical" → "dow-chemical"
"BASF SE" → "basf-se"

Material ID Rules
Format
mat_{12-character lowercase hex}
Example: mat_a3f8c912e4b1

Assignment — resolve_material_id()
Run in this exact priority order. Stop at first match.

cas_number present → MATCH (m:Material {cas_number: $val})

uns_number present → MATCH (m:Material {uns_number: $val})

icsd_id present → MATCH (m:Material {icsd_id: $val})

inchikey present → MATCH (m:Material {inchikey: $val})

canonical_name present → MATCH (m:Material {canonical_name: $val})
(normalize before lookup)

No match → mint new UUID: f"mat_{uuid.uuid4().hex[:12]}"

Neo4j MERGE Strategy
MERGE (m:Material {material_id: $material_id})
SET m.canonical_name = $canonical_name
SET m.material_name = $material_name
SET m.cas_number = $cas_number // only if not null
SET m.uns_number = $uns_number // only if not null
SET m.icsd_id = $icsd_id // only if not null
SET m.inchikey = $inchikey // only if not null
SET m.external_id_type = $external_id_type
// all other properties via SET

Never MERGE on canonical_name, cas_number, or any external ID.
Always MERGE on material_id only.

Variant Handling
If is_variant = true AND base_material_canonical_name is populated:
1. Normalize base_material_canonical_name
2. Run resolve_material_id() using it as canonical_name input
3. If base material node does not exist, create stub node:
MERGE (base:Material {material_id: $base_id})
SET base.canonical_name = $base_canonical_name
SET base.is_stub = true
4. Create relationship:
MATCH (variant:Material {material_id: $variant_id})
MATCH (base:Material {material_id: $base_id})
MERGE (variant)-[:VARIANT_OF]->(base)

Supplier ID Rules
Format
sup_{12-character lowercase hex}
Example: sup_7c2d18f03a9e

Assignment — resolve_supplier_id()
Run in this exact priority order. Stop at first match.

duns_number present → MATCH (s:Supplier {duns_number: $val})

website present → MATCH (s:Supplier {website: $val})

canonical_name present → MATCH (s:Supplier {canonical_name: $val})
(normalize before lookup)

No match → mint new UUID: f"sup_{uuid.uuid4().hex[:12]}"

Neo4j MERGE Strategy
MERGE (s:Supplier {supplier_id: $supplier_id})
SET s.canonical_name = $canonical_name
SET s.company_name = $company_name
SET s.duns_number = $duns_number // only if not null
SET s.website = $website // only if not null
// all other properties via SET

Never MERGE on canonical_name, duns_number, or website.
Always MERGE on supplier_id only.

Compliance ID Rules (Regulations, Standards, Certifications)
Governing Principle
Three entity types, one UUID namespace. This prevents the same real-world
entity from being created and existing as both a Regulation and a Certification node.
RoHS 3 gets one cmp_{hex} UUID. ISO 9001:2015 gets one cmp_{hex} UUID.

Exception: ISO 9001:2015 exists legitimately as BOTH a Standard node
(the document published by ISO) AND a Certification node (the
certificate issued by an accredited body after audit). These are two
distinct cmp_{hex} nodes, linked by [:ATTESTS_TO]. This is correct
and intentional — do not merge them.

Format
cmp_{12-character lowercase hex}
Example: cmp_f2a91c3b7e04

Neo4j Node Labels (dual-label pattern)
compliance_entity_type = "regulation" → (:Regulation:ComplianceEntity)
compliance_entity_type = "standard" → (:Standard:ComplianceEntity)
compliance_entity_type = "certification" → (:Certification:ComplianceEntity)

Dual labels allow both type-specific queries (:Regulation) and
unified queries (:ComplianceEntity) simultaneously.

Canonical Name Normalization for Compliance Entities
Apply normalize_canonical_name() then these domain-specific overrides:

Regulations:
"RoHS" / "EU RoHS" → "rohs" // jurisdiction captured separately
"RoHS 2" → "rohs-2"
"RoHS 3" → "rohs-3"
"REACH" → "reach"
"REACH Annex XVII" → "reach-annex-xvii"
"REACH Annex XIV" → "reach-annex-xiv"
"REACH SVHC" → "reach-svhc"
"Prop 65" / "California Prop 65" → "california-prop-65"
"FDA 21 CFR 177.1520" → "fda-21-cfr-177-1520"
"FDA 21 CFR" → "fda-21-cfr"
"ITAR" → "itar"
"EAR" → "ear"
"WEEE" → "weee"
"China RoHS" → "china-rohs"
"EU PFAS Restriction" → "eu-pfas-restriction"

Standards:
"ISO9001" / "ISO 9001" → "iso-9001"
"ISO 9001:2015" → "iso-9001-2015"
"EN ISO 10993" → "iso-10993" // strip regional prefix
"ISO 10993-1" → "iso-10993-1"
"ASTM D638-22" → "astm-d638-22"
"ASTM D638" → "astm-d638"
"IEC 60068-2-1" → "iec-60068-2-1"
"USP <661>" → "usp-661"
"USP <87>" → "usp-87"
"USP <88>" → "usp-88"

Certifications:
"ISO 9001 certified" → "iso-9001-2015" // always resolve to current version
"UL 94 V-0" → "ul-94-v0"
"UL 94 V-2" → "ul-94-v2"
"USP Class VI" → "usp-class-vi"
"IATF 16949" → "iatf-16949"
"AS9100 Rev D" / "AS9100D" → "as9100d"
"NADCAP" → "nadcap"
"CE Marking" / "CE Mark" → "ce-marking"
"FDA 510(k)" → "fda-510k"

Assignment — resolve_compliance_id()
MERGE key depends on entity type:

regulation: (entity_canonical_name, jurisdiction_normalized)
standard: (entity_canonical_name) // standards are global
certification: (entity_canonical_name, issuing_body_normalized)

If issuing_body is null → (entity_canonical_name) only.
Log warning: issuing_body missing for certification.

Jurisdiction normalization:
"EU" / "European Union" / "Europe" → "eu"
"US" / "USA" / "United States" → "us"
"US Federal" → "us"
"California" → "us-california"
"China" / "CN" → "cn"
"UK" / "United Kingdom" → "uk"
"Japan" / "JP" → "jp"
"Korea" / "KR" → "kr"
"Global" / "International" → "global"

Issuing body normalization (certifiers):
Apply normalize_canonical_name() to issuing_body value.
e.g. "TÜV Rheinland" → "tuv-rheinland"
"BSI Group" → "bsi-group"
"Bureau Veritas" → "bureau-veritas"

Neo4j MERGE Strategy
MERGE (c:ComplianceEntity {compliance_id: $compliance_id})
SET c:Regulation // OR :Standard OR :Certification — add type label
SET c.entity_canonical_name = $entity_canonical_name
SET c.entity_name = $display_name
SET c.compliance_entity_type = $compliance_entity_type
SET c.jurisdiction = $jurisdiction // if regulation
SET c.regulation_type = $regulation_type // if regulation
SET c.enforcing_body = $enforcing_body // if regulation
SET c.standards_body = $standards_body // if standard
SET c.issuing_body = $issuing_body // if certification
SET c.cert_type = $cert_type // if certification

Never MERGE on entity_canonical_name or entity_name.
Always MERGE on compliance_id only.

Relationship Creation — Full Reference
Supplier → Certification
MATCH (s:Supplier {supplier_id: $supplier_id})
MATCH (c:Certification:ComplianceEntity {compliance_id: $compliance_id})
MERGE (s)-[:HOLDS_CERTIFICATION {
cert_scope: $cert_scope,
certificate_number: $certificate_number,
certificate_url: $certificate_url,
issue_date: $issue_date,
expiry_date: $expiry_date,
evidence_level: $evidence_level,
source_url: $source_url,
raw: $raw
}]->(c)

Supplier → Regulation
MATCH (s:Supplier {supplier_id: $supplier_id})
MATCH (r:Regulation:ComplianceEntity {compliance_id: $compliance_id})
MERGE (s)-[:CLAIMS_COMPLIANCE {
compliance_status: $compliance_status,
source_url: $source_url,
raw: $raw
}]->(r)

Material → Regulation
MATCH (m:Material {material_id: $material_id})
MATCH (r:Regulation:ComplianceEntity {compliance_id: $compliance_id})
MERGE (m)-[:HAS_COMPLIANCE_STATUS {
compliance_status: $compliance_status,
is_restricted: $is_restricted,
restriction_details: $restriction_details,
effective_date: $effective_date,
substance_references: $substance_references,
evidence_level: $evidence_level,
source_url: $source_url,
raw: $raw
}]->(r)

Material → Standard
MATCH (m:Material {material_id: $material_id})
MATCH (s:Standard:ComplianceEntity {compliance_id: $compliance_id})
MERGE (m)-[:TESTED_AGAINST {
conformance_claim: $conformance_claim,
source_url: $source_url,
raw: $raw
}]->(s)

Material → Certification
MATCH (m:Material {material_id: $material_id})
MATCH (c:Certification:ComplianceEntity {compliance_id: $compliance_id})
MERGE (m)-[:HOLDS_CERTIFICATION {
cert_scope: $cert_scope,
certificate_url: $certificate_url,
expiry_date: $expiry_date,
evidence_level: $evidence_level,
source_url: $source_url,
raw: $raw
}]->(c)

Certification → Standard (attests to)
MATCH (cert:Certification:ComplianceEntity {compliance_id: $cert_id})
MATCH (std:Standard:ComplianceEntity {compliance_id: $std_id})
MERGE (cert)-[:ATTESTS_TO]->(std)

Supplier → Material (product offering)
MATCH (s:Supplier {supplier_id: $supplier_id})
MATCH (m:Material {material_id: $material_id})
MERGE (s)-[:SUPPLIES {
product_name: $product_name,
grade: $grade,
product_id: $product_id,
source_url: $source_url,
datasheet_url: $datasheet_url
}]->(m)

Material → Material (variant)
MATCH (variant:Material {material_id: $variant_id})
MATCH (base:Material {material_id: $base_id})
MERGE (variant)-[:VARIANT_OF]->(base)

Neo4j Indexes and Constraints — Run on First Startup
// Primary key uniqueness constraints
CREATE CONSTRAINT mat_id IF NOT EXISTS
FOR (m:Material) REQUIRE m.material_id IS UNIQUE;
CREATE CONSTRAINT sup_id IF NOT EXISTS
FOR (s:Supplier) REQUIRE s.supplier_id IS UNIQUE;
CREATE CONSTRAINT comp_id IF NOT EXISTS
FOR (c:ComplianceEntity) REQUIRE c.compliance_id IS UNIQUE;

// Deduplication lookup indexes
CREATE INDEX mat_cas IF NOT EXISTS
FOR (m:Material) ON (m.cas_number);
CREATE INDEX mat_uns IF NOT EXISTS
FOR (m:Material) ON (m.uns_number);
CREATE INDEX mat_canonical IF NOT EXISTS
FOR (m:Material) ON (m.canonical_name);
CREATE INDEX sup_duns IF NOT EXISTS
FOR (s:Supplier) ON (s.duns_number);
CREATE INDEX sup_website IF NOT EXISTS
FOR (s:Supplier) ON (s.website);
CREATE INDEX sup_canonical IF NOT EXISTS
FOR (s:Supplier) ON (s.canonical_name);
CREATE INDEX comp_canonical IF NOT EXISTS
FOR (c:ComplianceEntity) ON (c.entity_canonical_name);
CREATE INDEX comp_type IF NOT EXISTS
FOR (c:ComplianceEntity) ON (c.compliance_entity_type);
CREATE INDEX comp_jurisdiction IF NOT EXISTS
FOR (c:ComplianceEntity) ON (c.jurisdiction);

## Compliance Seed Nodes
./data/seeds/compliance_seeds.json is a static committed repo file.
Never regenerate or overwrite it programmatically.
On startup, call seed_compliance_nodes() to read it and MERGE each
entry using resolve_compliance_id().