# JSON Wrapper Contract

Use `docs/json-wrapper-contract.md` as the source of truth.

The HUD must call a wrapper script for model/profile operations. It must not parse auth files or config files that contain secrets.

Required commands:

- `status-json`
- `list-json`
- `switch-json <profile>`
- `test-json <profile>`
- `call-json <profile>`

Every command returns JSON with either:

```json
{"ok":true,"data":{}}
```

or:

```json
{"ok":false,"error":"message"}
```

Keys must be masked before they reach the UI.
