# OrderPulse MVP

OrderPulse combines the existing delivery-data pipeline with a FastAPI complaint
investigation service, a policy RAG index, a TorchScript model registry, and a React
resolution console. Capabilities are reported at `GET /v1/system/capabilities`.

## Current capability limits

- The authentic mentor SOPs are not in the workspace. The empty `data/policies/`
  directory is ready for them. Unsigned documents can be indexed for investigation,
  but are labeled `UNVERIFIED` and cannot authorize credits.
- Policy mode becomes `VERIFIED` only when exactly the configured number of Markdown
  files (12 by default) match a trusted HMAC-signed `manifest.json` and the configured
  `POLICY_MANIFEST_HMAC_KEY`. The manifest must be signed by the mentor or another
  trusted policy owner. Do not locally sign documents to imply authenticity. A file's
  presence, filename, content, or self-declared metadata is not proof of authenticity.
- Compensation clauses require all machine-readable eligibility fields described
  below. Missing, malformed, unsupported, or unauthenticated rules remain
  investigation-only. No policy values are supplied or inferred by OrderPulse.
- There is no trained delivery-risk artifact in this workspace, so risk estimates are
  unavailable and are not fabricated.
- Notifications and operations recommendations default to database-backed simulated
  adapters. They do not contact customers or change rider assignments. No external
  provider is implemented.
- LLM calls are optional. An OpenAI-compatible provider, model, base URL, API key,
  timeout, and retry count are configurable; without credentials the deterministic
  agent still investigates and escalates.
- Approval, rejection, and escalation require a backend-configured
  `REVIEWER_ACTION_TOKEN` sent as a bearer token. Actor IDs are audit attribution,
  not authentication; this shared-token control is not per-user identity or SSO.
  Leave the token unset to disable human actions.

## Complaint Intelligence Dashboard

The console includes Overview, Order Monitoring, AI Resolution, Complaint Database,
and Complaint Analytics pages. Submitting through AI Resolution first validates the
order/customer link, then stores an idempotent complaint record in SQLite before
running the existing investigation graph. Failed investigations remain in the
database with a `FAILED` status and reason. A browser retry uses the same
`Idempotency-Key` for unchanged form data.

The complaint APIs are `GET/POST /v1/complaints`,
`GET /v1/complaints/{complaint_id}`, and the database-backed endpoints under
`/v1/analytics/complaints/` for overview, trends, categories, resolutions, risks,
restaurants, and actions. Complaint list filters support search, category, risk,
status, date range, sort order, and pagination. Analytics are aggregated from
persisted complaint/investigation rows; the UI polls for updates and shows empty
states rather than sample metrics. Restaurant names are not present in the
configured restaurant source, so charts use actual restaurant IDs. Customer detail
is limited to facts available in support-ticket records.

Set `REVIEWER_ACTION_TOKEN` in the backend `.env` before enabling reviewer actions.
Enter that token in the console when approving, rejecting, or escalating. The
backend checks the bearer token; the actor ID is separately recorded in the audit
trail. External credit fulfillment, customer delivery, rider rerouting, and
per-user/SSO authorization are not claimed as available.

## Policy documents and trust manifest

Each `.md` file should preserve the mentor-provided clause headings and explicit
clause IDs. Compensation clauses must include these fields in the documented
`key: value` form; list values are pipe-delimited or JSON string arrays:

```text
eligibility_conditions
applicable_complaint_categories
delay_threshold_minutes
maximum_credit_amount_inr
credit_calculation_method
credit_calculation_value
order_value_limit_inr
customer_eligibility_requirements
exclusions
required_evidence
approval_required
approval_requirements
```

`source_document`, `clause_id`, and `policy_version` are attached during ingestion
from the original filename, explicit heading, and corpus content hash. No eligibility
value is defaulted. `order_value_limit_inr` must be explicitly numeric or explicitly
`unlimited`. The deterministic eligibility evaluator only authorizes conditions,
evidence, customer requirements, exclusions, and approval requirements that it knows
how to check; other authored values lead to human review.

The trusted manifest is JSON with this shape:

```json
{
  "documents": {
    "mentor-sop-01.md": "<sha256 of exact file bytes>"
  },
  "issued_by": "<trusted signer identifier>",
  "signature_hmac_sha256": "<HMAC-SHA256 of the other fields as canonical JSON>"
}
```

The signature covers the object without `signature_hmac_sha256`, serialized with
sorted keys, compact separators, and UTF-8. Obtain the manifest from the trusted policy
owner and configure its verification key through a secret manager or local `.env`.
The manifest must name exactly the configured number of `.md` files, and every digest
must match. Policy version and ingestion timestamp are recorded in the index and
investigation audit trail.

Ingestion and search:

```powershell
Invoke-RestMethod http://127.0.0.1:8000/v1/policies/status
Invoke-RestMethod -Method Post `
  -Uri http://127.0.0.1:8000/v1/policies/ingest `
  -ContentType "application/json" -Body '{"force":false}'
Invoke-RestMethod 'http://127.0.0.1:8000/v1/policies/search?query=delivery%20delay'
```

The RAG flow parses Markdown clauses, validates metadata, builds Sentence Transformer
embeddings and FAISS vectors, and combines semantic and BM25 retrieval. Demo documents
in `data/demo_policies/` remain isolated and never authorize credits.

## Delivery-risk model registry

Register only an evaluated TorchScript model created from the project’s actual
training data. The registry validates model metadata and a CPU inference probe.
Artifacts must return a tensor with two outputs per row, in this order:
`predicted_delay_minutes`, `sla_breach_probability` (probability between 0 and 1).
The manifest records model version, training dataset version, feature names, output
definitions, evaluation metrics, and training timestamp. Metrics must come from actual
evaluation; OrderPulse does not generate them.

Place a candidate artifact under `MODEL_REGISTRY_DIR`, set a private
`MODEL_REGISTRATION_TOKEN`, then register it with `POST /v1/models/register` using
`Authorization: Bearer <token>` and a manifest plus registry-relative artifact path.
Check `GET /v1/models/status`; inference is available through
`POST /v1/risk/score` and the complaint investigation tools.

## LLM and simulated integrations

Configure `LLM_API_KEY`, `LLM_PROVIDER=openai_compatible`, `LLM_BASE_URL`,
`MODEL_NAME`, `LLM_TIMEOUT_SECONDS`, and `LLM_MAX_RETRIES` in `.env`. The API key
is used only by the backend. Structured LLM output is untrusted; read-only tool calls
are validated and audited. Invalid output, unavailable providers, or absent
credentials fall back to deterministic review and escalation. Token counts are
audited when the provider supplies them.

`NOTIFICATION_ADAPTER=simulated` records proactive delay, resolution, and escalation
messages with `SIMULATED` status. `OPERATIONS_ADAPTER=simulated` records a
`REROUTE RECOMMENDED` queue item when configured model risk exceeds
`REROUTE_RISK_THRESHOLD`; it always reports `rider_actually_rerouted=false`.
`disabled` and `external` settings report disabled or unconfigured capability states.

## Windows PowerShell setup

From the project root:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -e ".[dev]"
Copy-Item .env.example .env
python -m uvicorn orderpulse.api.main:app --reload
```

The API is at `http://127.0.0.1:8000`; OpenAPI documentation is at
`http://127.0.0.1:8000/docs`.

When demo policies are the only available source, the API builds their local
synthetic-hash FAISS index at startup and reports `DEMO`; this does not authenticate
policy or authorize credits. Order search uses `data/processed/features.parquet`
through `GET /v1/orders?search=...`; a linked customer ID is included only when the
order has a unique match in `tickets.parquet`. The SQLite database stores audit data,
not the source orders. Investigation requests must reference an existing order, and
any supplied customer ID must match its known ticket link.

In another PowerShell terminal:

```powershell
Set-Location frontend
npm install
npm run dev
```

Open the Vite URL (normally `http://127.0.0.1:5173`). The Vite development server
proxies `/v1` to `http://127.0.0.1:8000`. Configure `VITE_API_PROXY_TARGET` only
when the backend uses another local address.

## Validation

```powershell
python -m pytest
ruff check orderpulse tests
ruff format --check orderpulse tests
mypy --strict orderpulse/
Set-Location frontend
npm run build
```
