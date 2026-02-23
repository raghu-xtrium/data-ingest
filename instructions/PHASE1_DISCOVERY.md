# Phase 1 — Site Discovery

## Objective
Map the full URL structure of a supplier website to identify all pages
that contain material data, product specifications, certifications,
or compliance information. Do not extract data in this phase.

## Tool
Firecrawl map() — returns all crawlable URLs for a domain.

## Input
  supplier_url: str  — root domain, e.g. "https://www.basf.com"
  supplier_canonical_name: str  — normalized slug, e.g. "basf-se"

## Process
1. Call firecrawl.map(supplier_url, limit=500)
2. For each returned URL, assign a page_type using the rules below
3. Assign a priority score
4. Return structured output

## Page Type Classification Rules
Assign one of the following page_type values to each URL:

  product_page    — URL path contains any of:
                    /product/, /material/, /grade/, /portfolio/,
                    /solutions/, /resins/, /polymers/, /metals/,
                    /chemicals/, /adhesives/, /compounds/

  spec_sheet      — URL path contains any of:
                    /datasheet/, /tds/, /technical-data/,
                    /specifications/, /properties/, /technical-sheet/

  pdf_datasheet   — URL ends with .pdf OR path contains /pdf/,
                    /download/, /documents/ AND filename suggests
                    technical content (not brochure, report, csr)

  compliance_page — URL path contains any of:
                    /compliance/, /regulatory/, /reach/, /rohs/,
                    /certifications/, /quality/, /ehs/,
                    /environment/, /sustainability/regulatory,
                    /declarations/

  about_page      — URL path contains any of:
                    /about/, /company/, /who-we-are/,
                    /locations/, /facilities/, /manufacturing/,
                    /our-sites/

  ignore          — URL path contains any of:
                    /blog/, /news/, /press/, /career/, /jobs/,
                    /events/, /media/, /login/, /cart/, /checkout/,
                    /privacy/, /terms/, /sitemap/, /cookie/

Priority Scoring
Assign priority 1–3 to each actionable URL:
1 = spec_sheet, pdf_datasheet (highest data density)
2 = product_page, compliance_page
3 = about_page

## Output Format
```json
{
  "supplier_canonical_name": "basf-se",
  "supplier_url": "https://www.basf.com",
  "discovered_urls": [
    {
      "url": "https://www.basf.com/en/products/plastics/ultramid.html",
      "page_type": "product_page",
      "priority": 2
    }
  ],
  "total_discovered": 0,
  "total_actionable": 0
}
```

### Storage
LOCAL DEV: Write to ./data/discovery/{supplier_canonical_name}_discovery.json
GCP: Write to GCS bucket gs://{BUCKET}/discovery/{supplier_canonical_name}_discovery.json
Use STORAGE_BACKEND env var to switch: "local" | "gcs"