# Cache schema (version 1)

Each endpoint record directory contains:

- `body.bin`: response body bytes written by curl after transfer decoding.
- `headers.txt`: response header blocks captured by curl, including redirect headers.
- `metadata.json`: JSON metadata containing `schema_version`, `request_url`, `request_identity`, `requested_at`, `http_status`, `effective_url`, `content_type`, `download_size`, `duration_seconds`, `curl_exit`, and `body_transfer_decoding`.
- `diagnostics.log`: present only when verbose mode is enabled.

The directory path is `CACHE_DIR/origins/<sha256-origin>/endpoints/<sha256-endpoint>`. The cache inventory is currently reconstructed by finding `metadata.json` files; there is no separately maintained index/manifest. Metadata is parsed as JSON with `jq`, never sourced as shell code.
