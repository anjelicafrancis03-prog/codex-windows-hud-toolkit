# JSON Wrapper Contract

The HUD calls a local PowerShell wrapper instead of reading secret files directly.

## Commands

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\dashboard-api.ps1 status-json
powershell -NoProfile -ExecutionPolicy Bypass -File .\dashboard-api.ps1 list-json
powershell -NoProfile -ExecutionPolicy Bypass -File .\dashboard-api.ps1 switch-json remote-a
powershell -NoProfile -ExecutionPolicy Bypass -File .\dashboard-api.ps1 test-json remote-a
powershell -NoProfile -ExecutionPolicy Bypass -File .\dashboard-api.ps1 call-json remote-a
```

## Response Shape

Every response should be compact JSON:

```json
{
  "ok": true,
  "data": {}
}
```

Errors should use:

```json
{
  "ok": false,
  "error": "short human-readable error"
}
```

## `status-json`

```json
{
  "ok": true,
  "data": {
    "effectiveProfile": "remote-a",
    "model": "example-model",
    "baseUrl": "https://example.invalid/v1",
    "openAIKey": "****1234"
  }
}
```

## `list-json`

```json
{
  "ok": true,
  "data": {
    "profiles": [
      {
        "name": "primary",
        "model": "local",
        "baseUrl": "local",
        "openAIKey": ""
      },
      {
        "name": "remote-a",
        "model": "example-model",
        "baseUrl": "https://example.invalid/v1",
        "openAIKey": "****1234"
      }
    ]
  }
}
```

## Security Rules

- Return only masked keys.
- Do not let the HUD parse auth files directly.
- Keep switching/testing/calling logic inside the wrapper.
- Return `ok=false` and `error` for failed tests or failed calls.
- Keep the wrapper local and environment-specific.
