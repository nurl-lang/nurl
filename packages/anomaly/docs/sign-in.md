# anomaly: sign-in, organisations and API keys

How the service decides who may do what. The configuration keys are listed
in the [README](../README.md#configuration); the routes in
[service.md](service.md).

## Two modes

```toml
[auth]
mode = "simple"   # or "oidc"
```

- **`simple`** (the default): no sign-in. Anyone who reaches the service is
  an administrator, every model is visible, and everything lands in one
  organisation, `public`.
- **`oidc`**: signed in and multi-tenant. A model belongs to an
  organisation, and nothing is created or collected without a credential
  naming one. `oidc` needs `auth.issuer` and `auth.client_id`; without them
  sign-in stays off and `serve` says so.

## Organisations, people and models

In `oidc` mode the service verifies bearer tokens with the
[`oauth`](../../oauth) package (its own JWKS fetch, signature and claim
checks).

- **An organisation is an OIDC tenant.** The `tid` claim (or the issuer,
  for a provider that publishes none) selects one SQLite database,
  `<store>/orgs/<org>.db`, which holds the organisation's members, keys and
  models. An id that is not a plain GUID is replaced by a digest of itself
  before it becomes a file name.
- **A model belongs to the organisation, not to a person.** Every member
  sees the organisation's models, and the role decides what may be done to
  them.
- **Roles:**

  | | viewer | admin |
  | --- | --- | --- |
  | the organisation's models, their data, the charts | ✓ | ✓ |
  | create, train, fine-tune, reset, delete and edit **scratch models** named `llm_…` | ✓ | ✓ |
  | train, fine-tune, reset, delete and edit any other model | | ✓ |
  | API keys, members and roles | | ✓ |

  The `llm_` rule lives in the authorisation gate
  (`az_is_scratch_model`), so the dashboard, the API and `/mcp` agree on
  it.
- The first person to sign in from an organisation becomes its admin, and
  the last admin cannot be demoted.
- **Nothing is collected without a credential.** An unauthenticated
  `POST /detect` is refused and creates nothing. `auth.open_ingest = true`
  (default false) lets producers without a key keep writing during a
  migration; their points land in the `public` organisation.
- Models that predate sign-in are unclaimed; an admin adopts them from
  `/admin.html` (`POST /models/dynamic/<m>/claim`).

### The owner tenant

```toml
owner_tenant = "<tenant-id>"
```

One organisation administers the service from `/admin.html`:

- **Which organisations may sign in.** An organisation that signs in
  without approval is recorded as `pending` and refused; the owner tenant
  approves, blocks or un-approves it. `allowed_tenants` in the
  configuration only adds approvals, so a decision made on the page is not
  undone by a restart.
- **Any organisation's members**, including promoting someone when an
  organisation's last admin has left.

The owner tenant is set in the configuration file only and is always
allowed to sign in.

### Deleting an account

`DELETE /api/me`, or the button on `/admin.html`, deletes the person's row
and their identifier on what they made. The organisation keeps its models
and the API keys that feed them (a key records the role it was issued
with). When the person was the organisation's last member, its models are
deleted, then its database.

## API keys

For machines that cannot sign in. A key authenticates as the organisation
and carries a capability of its own, so it keeps working after the person
who issued it has left.

- An **ingest** key (the default) may put data in: send points, import a
  file, and create a model by doing either. Nothing else: no retraining,
  reset, deletion or metadata edits, and no view of other keys.
- An **admin** key can do everything an administrator can.
- There is no viewer key; a key that carried that role is read as ingest.

```sh
curl -H 'Authorization: Bearer anok_<id>_<secret>' https://…/models/dynamic
curl -H 'X-API-Key: anok_<id>_<secret>'            https://…/detect/boiler -d '{…}'
```

A key is `anok_<16 hex id>_<64 hex secret>`, stored as the SHA-256 of the
secret; the plaintext appears once, in the response that creates it. An
admin can revoke any key, a viewer their own; revocation takes effect on the
next request. Keys are created on `/admin.html` or with
`POST /api/org/keys`, never through MCP.

## Setting up the identity provider

Any OIDC provider that publishes discovery and a JWKS will do. The
dashboard is a public client using the authorization-code flow with PKCE;
there is no client secret. Register:

| | |
| --- | --- |
| application type | SPA / public client, PKCE, no client secret |
| redirect URIs | `https://<your-host>/oauth/callback` and `http://localhost:8811/oauth/callback` |
| scopes | `openid profile email`, plus one scope for this API (`access_as_user`) |
| claims | `email` and `preferred_username` in the ID and access tokens |
| for agents on `/mcp` | the MCP client's redirect URI as a public client, and `https://<your-host>/mcp` as an identifier of this API (below) |

`auth.audience` defaults to `api://<client id>`; the service accepts a
token whose `aud` is the audience or the client id.

### One organisation, or any

A single-tenant registration has one issuer, and a token carries it or is
refused. A multi-tenant one has none: every organisation signs its users'
tokens with its own, and Entra's discovery document publishes the issuer as
the template `https://login.microsoftonline.com/{tenantid}/v2.0`. With
`auth.multi_tenant = true` the service requires a token's `iss` to be that
template with the token's own `tid` filled in; both claims are inside the
same signature.

For Entra, `auth.issuer` is then
`https://login.microsoftonline.com/organizations/v2.0` and the
registration's sign-in audience `AzureADMultipleOrgs`. A single-tenant
registration signed into from another organisation fails with
`AADSTS50020`.

### An agent's client

An MCP client that signs the person in (Claude, or any client following
the MCP authorization spec) differs from the dashboard in two ways:

- **Its redirect URI is its own** (Claude's are
  `https://claude.ai/api/mcp/auth_callback` and
  `https://claude.com/api/mcp/auth_callback`), and it exchanges the code
  from its servers without a secret. Register the URI as a public client —
  in Entra, the *Mobile and desktop applications* platform; *Web* demands a
  client secret and *Single-page application* demands a browser `Origin`
  header.
- **It names the resource** it wants a token for: the `resource` published
  at `/.well-known/oauth-protected-resource/mcp`, which is
  `https://<your-host>/mcp` (RFC 8707). Entra checks that the requested
  scope belongs to that resource; against `api://<client id>` the sign-in
  ends in `AADSTS9010010`. Add `https://<your-host>/mcp` as a second
  *Application ID URI* of the registration (Entra accepts an `https://`
  URI only on a domain verified in the tenant) and set `auth.audience` to
  it. The service then advertises `https://<your-host>/mcp/access_as_user`
  as the scope, and the dashboard keeps working.

Give the MCP client the dashboard's `client_id` and no secret.

### Entra ID with `az`

`az ad app create` has no flags for SPA redirect URIs, an exposed API or
the token version, so those are Graph PATCHes:

```bash
APPID=$(az ad app create --display-name anomaly \
          --sign-in-audience AzureADMultipleOrgs --query appId -o tsv)
          # ...or AzureADMyOrg for a single-organization deployment
OID=$(az ad app show --id "$APPID" --query id -o tsv)
SCOPEID=$(uuidgen)

# 1. SPA redirect URIs, the API this app exposes, and v2 access tokens.
az rest --method PATCH \
  --uri "https://graph.microsoft.com/v1.0/applications/$OID" \
  --headers "Content-Type=application/json" --body "$(cat <<JSON
{
  "spa": { "redirectUris": [
      "https://<your-host>/oauth/callback",
      "http://localhost:8811/oauth/callback" ] },
  "publicClient": { "redirectUris": [
      "https://claude.ai/api/mcp/auth_callback",
      "https://claude.com/api/mcp/auth_callback" ] },
  "identifierUris": [ "api://$APPID", "https://<your-host>/mcp" ],
  "api": {
    "requestedAccessTokenVersion": 2,
    "oauth2PermissionScopes": [ {
      "id": "$SCOPEID", "value": "access_as_user", "type": "User",
      "isEnabled": true,
      "adminConsentDisplayName": "Access anomaly as the signed-in user",
      "adminConsentDescription": "Call the anomaly API as the signed-in user.",
      "userConsentDisplayName": "Access anomaly on your behalf",
      "userConsentDescription": "Call the anomaly API as you." } ] },
  "optionalClaims": {
    "idToken":     [ {"name": "email"}, {"name": "preferred_username"} ],
    "accessToken": [ {"name": "email"}, {"name": "preferred_username"} ],
    "saml2Token":  [] }
}
JSON
)"

# 2. Pre-authorize the app against its own scope (the scope must exist first).
az rest --method PATCH \
  --uri "https://graph.microsoft.com/v1.0/applications/$OID" \
  --headers "Content-Type=application/json" \
  --body "{\"api\": {\"requestedAccessTokenVersion\": 2,
    \"oauth2PermissionScopes\": [{\"id\": \"$SCOPEID\", \"value\": \"access_as_user\",
      \"type\": \"User\", \"isEnabled\": true,
      \"adminConsentDisplayName\": \"Access anomaly as the signed-in user\",
      \"adminConsentDescription\": \"Call the anomaly API as the signed-in user.\",
      \"userConsentDisplayName\": \"Access anomaly on your behalf\",
      \"userConsentDescription\": \"Call the anomaly API as you.\"}],
    \"preAuthorizedApplications\": [{\"appId\": \"$APPID\",
      \"delegatedPermissionIds\": [\"$SCOPEID\"]}]}}"

# 3. A service principal makes the app usable for sign-in in this tenant.
az ad sp create --id "$APPID"
```

- `requestedAccessTokenVersion: 2` is required: a v1 access token is signed
  by `sts.windows.net`, not by the issuer discovery advertises, and fails
  the issuer check.
- `preAuthorizedApplications` needs the scope to exist already, hence two
  PATCHes; a single one fails with *"has a Permission Id that cannot be
  found in the AppPermissions sets"*. Without the pre-authorization the
  first sign-in stops at a consent prompt.
- `https://<your-host>/mcp` must be on a domain the tenant has verified,
  or the PATCH is refused; without it an MCP client cannot sign in (the
  dashboard does not need it).

To check a registration without a browser, build the authorize URL the
dashboard would and fetch it: a sign-in page means the client id, redirect
URI, scope and PKCE are accepted; an `AADSTS…` code in the body names what
is not.

## Moving from `simple` to `oidc`

1. Deploy in `simple` mode.
2. Switch to `oidc` with the issuer, client id and owner tenant, and sign
   in: the first person is the organisation's admin. Adopt the existing
   models from `/admin.html`.
3. Issue an API key to each producer that cannot sign in. Meanwhile
   `auth.open_ingest = true` keeps them writing, into `public`.
4. Set `open_ingest = false` once every producer carries a key.
