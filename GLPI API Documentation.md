# GLPI REST API Reference

Developer reference for integrating with the GLPI REST API, rewritten from the official documentation.

> **Conventions**
> - `$GLPI_URL` is your API root, e.g. `http://path/to/glpi/apirest.php`. With URL rewriting enabled, `http://path/to/glpi/api/` also works (see [Server configuration](#server-configuration)).
> - Example JSON is shown as valid JSON (the source uses single quotes and omits some commas). `...` means "more fields omitted".
> - **⚠️ To verify** marks anything unclear, contradictory or absent in the source. Test it on your GLPI instance first.

---

## Table of contents

- [Quick start](#quick-start)
  - [Authentication options](#authentication-options)
  - [Complete example](#complete-example)
- [Global rules](#global-rules)
- [Session & Authentication](#session--authentication)
  - [initSession](#initsession)
  - [killSession](#killsession)
  - [lostPassword: request a reset](#lostpassword-request-a-reset)
  - [lostPassword: set a new password](#lostpassword-set-a-new-password)
- [Profiles & Entities](#profiles--entities)
  - [getMyProfiles](#getmyprofiles)
  - [getActiveProfile](#getactiveprofile)
  - [changeActiveProfile](#changeactiveprofile)
  - [getMyEntities](#getmyentities)
  - [getActiveEntities](#getactiveentities)
  - [changeActiveEntities](#changeactiveentities)
- [Configuration](#configuration)
  - [getFullSession](#getfullsession)
  - [getGlpiConfig](#getglpiconfig)
- [Items (CRUD)](#items-crud)
  - [Get an item](#get-an-item)
  - [Get all items](#get-all-items)
  - [Get multiple items](#get-multiple-items)
  - [Add items](#add-items)
  - [Update items](#update-items)
  - [Delete items](#delete-items)
- [Sub-items](#sub-items)
- [Search](#search)
  - [listSearchOptions](#listsearchoptions)
  - [Search items](#search-items)
  - [Searching: criteria, options and field IDs](#searching-criteria-options-and-field-ids)
  - [Search examples](#search-examples)
- [Massive actions](#massive-actions)
- [Documents & files](#documents--files)
  - [Upload a document file](#upload-a-document-file)
  - [Download a document file](#download-a-document-file)
  - [Get a user's profile picture](#get-a-users-profile-picture)
- [Sanitized content](#sanitized-content)
- [Error reference](#error-reference)
- [Common pitfalls](#common-pitfalls)
- [Server configuration](#server-configuration)
- [Glossary](#glossary)

---

## Quick start

1. **`initSession`** with your credentials → you get a `session_token`.
2. Send it in the **`Session-Token`** header on every other call.
3. **`killSession`** when done.

### Authentication options

| Item | Header | Notes |
|---|---|---|
| **App-Token** (optional) | `App-Token: <app_token>` | Required only if an App-Token is set in GLPI *General configuration → API*. |
| **Login + password** | `Authorization: Basic base64(login:password)` | HTTP Basic auth. May be disabled by GLPI setup (`ERROR_LOGIN_WITH_CREDENTIALS_DISABLED`). |
| **user_token** | `Authorization: user_token <token>` | From the user's preferences ("Remote access key"). Use instead of login/password. |

Session token and App-Token may also be sent in the query string instead of headers.

### Complete example

```bash
export GLPI_URL="http://path/to/glpi/apirest.php"
export APP_TOKEN="f7g3csp8mgatg5ebc5elnazakw20i9fyev1qopya7"
export USER_TOKEN="q56hqkniwot8wntb3z1qarka5atf365taaa2uyjrn"

# 1. Open a session
SESSION_TOKEN=$(curl -s -X GET \
  -H 'Content-Type: application/json' \
  -H "Authorization: user_token $USER_TOKEN" \
  -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/initSession" | jq -r '.session_token')
echo "Session: $SESSION_TOKEN"

# 2. Create a computer
curl -s -X POST \
  -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" \
  -H "App-Token: $APP_TOKEN" \
  -d '{"input": {"name": "My single computer", "serial": "12345"}}' \
  "$GLPI_URL/Computer/"
# → 201 Created   {"id": 15}

# 3. Read it back
curl -s -X GET \
  -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" \
  -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/Computer/15?expand_dropdowns=true"

# 4. Close the session
curl -s -X GET \
  -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" \
  -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/killSession"
# → 200 OK
```

> `jq` is just a shell JSON parser; any parser works.
>
> ⚠️ To verify: the source says sessions are read-only by default (this concerns session state such as active profile/entities). Item creation worked in the source examples without `session_write`.

---

## Global rules

- **Always send a `Content-Type` header.** Supported: `application/json`, and `multipart/form-data` (file upload only).
- **GET requests must have an empty body.** Put all parameters in the URL, otherwise HTTP 400.
- **Sessions are read-only by default.** Only `initSession`, `killSession`, `changeActiveEntities` and `changeActiveProfile` write to the session. Add `session_write=true` to override. Read-only mode allows parallel calls; in write mode sessions are locked and calls must run one at a time. ⚠️ To verify: whether `session_write` goes in the query string or the body.
- **Access filtering** (GLPI *General configuration → API*): IPv4 range, IPv6 address, App-Token. If an App-Token is set, send it on every call.
- **Content is sanitized by default.** See [Sanitized content](#sanitized-content).

| Header | Required | Value |
|---|---|---|
| `Content-Type` | Yes | `application/json` (or `multipart/form-data` for uploads) |
| `Session-Token` | Yes, except `initSession` and `lostPassword` | Value returned by `initSession` |
| `App-Token` | Only if configured in GLPI | App-Token from GLPI API configuration |

- **About the error tables.** The source lists HTTP codes per endpoint and GLPI error codes separately, without saying which pairs. The pairings below are inferred from each code's meaning. ⚠️ To verify the error response body format; it is not described in the source.

---

## Session & Authentication

### initSession

Request a session token to use all other endpoints.

**`GET /initSession`**

**Headers**

| Header | Required | Value |
|---|---|---|
| `Content-Type` | Yes | `application/json` |
| `Authorization` | Yes | `Basic base64(login:password)` **or** `user_token <token>` |
| `App-Token` | If configured | App-Token |

**Query parameters**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `get_full_session` | boolean | Optional | `false` | Also return the full session data (login and read session in one call). |

**Request body:** none.

**Example request (user_token)**

```bash
curl -X GET \
  -H 'Content-Type: application/json' \
  -H "Authorization: user_token q56hqkniwot8wntb3z1qarka5atf365taaa2uyjrn" \
  -H "App-Token: f7g3csp8mgatg5ebc5elnazakw20i9fyev1qopya7" \
  "$GLPI_URL/initSession?get_full_session=true"
```

**Example request (login/password)**

```bash
curl -X GET \
  -H 'Content-Type: application/json' \
  -H "Authorization: Basic Z2xwaTpnbHBp" \
  -H "App-Token: f7g3csp8mgatg5ebc5elnazakw20i9fyev1qopya7" \
  "$GLPI_URL/initSession"
```

`Z2xwaTpnbHBp` is `base64("glpi:glpi")`. Generate yours with `echo -n 'login:password' | base64`.

**Response: `200 OK`**

```json
{ "session_token": "83af7e620c83a50a18d3eac2f6ed05a3ca0bea62" }
```

With `get_full_session=true`:

```json
{
  "session_token": "83af7e620c83a50a18d3eac2f6ed05a3ca0bea62",
  "session": { "glpi_plugins": "...", "glpicookietest": "...", "glpicsrftokens": "..." }
}
```

**Possible errors**

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | `ERROR_LOGIN_PARAMETERS_MISSING` | Neither login+password nor `user_token` provided. | Send an `Authorization` header. |
| 400 | `ERROR_LOGIN_WITH_CREDENTIALS_DISABLED` | GLPI forbids login/password. | Use `user_token`. |
| 400/401 | `ERROR_APP_TOKEN_PARAMETERS_MISSING` | An App-Token is required. | Add the `App-Token` header. |
| 400/401 | `ERROR_WRONG_APP_TOKEN_PARAMETER` | App-Token unknown to GLPI. | Copy the correct token from GLPI. |
| 400/401 | `ERROR_NOT_ALLOWED_IP` | No active API client matches your IP. | Check *Configuration → Setup → API*. |
| 401 | `ERROR_GLPI_LOGIN_USER_TOKEN` | Invalid `user_token`. | Re-copy it from user preferences. |
| 401 | `ERROR_GLPI_LOGIN` | GLPI core login failure (not API-specific). | Check the user and `files/_logs`. |

---

### killSession

Destroy the session identified by the session token.

**`GET /killSession`**

**Headers:** `Content-Type`, `Session-Token` (required), `App-Token` (if configured). **Parameters / body:** none.

```bash
curl -X GET \
  -H 'Content-Type: application/json' \
  -H "Session-Token: 83af7e620c83a50a18d3eac2f6ed05a3ca0bea62" \
  -H "App-Token: f7g3csp8mgatg5ebc5elnazakw20i9fyev1qopya7" \
  "$GLPI_URL/killSession"
```

**Response:** `200 OK` (no body documented).

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | `ERROR_SESSION_TOKEN_MISSING` | No `Session-Token` header. | Add it. |
| 400 | `ERROR_SESSION_TOKEN_INVALID` | Token unknown or already expired. | Nothing to kill; `initSession` for a new one. |

---

### lostPassword: request a reset

Send a password-recovery notification. Requires GLPI notifications enabled and an email belonging to a user account.

**`PUT` or `PATCH /lostPassword`**

**Headers:** `Content-Type: application/json`. ⚠️ To verify whether `Session-Token` is needed (the source example sends none).

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `email` | string | Required | — | Email of the user to recover. |

```bash
curl -X PUT \
  -H 'Content-Type: application/json' \
  -d '{"email": "user@domain.com"}' \
  "$GLPI_URL/lostPassword"
```

**Response:** `200 OK` (no body documented).

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | not specified (⚠️ To verify) | Invalid/unknown email or notifications disabled. | Check email and GLPI notifications. |

---

### lostPassword: set a new password

Reset the password using the token received by email.

**`PUT` or `PATCH /lostPassword`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `email` | string | Required | — | Email of the user. |
| `password_forget_token` | string | Required | — | Reset token from the email. |
| `password` | string | Required | — | New password. |

```bash
curl -X PUT \
  -H 'Content-Type: application/json' \
  -d '{"email": "user@domain.com",
       "password_forget_token": "b0a4cfe81448299ebed57442f4f21929c80ebee5",
       "password": "NewPassword"}' \
  "$GLPI_URL/lostPassword"
```

(The source example misses a comma after the token; fixed here.)

**Response:** `200 OK` (no body documented).

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | not specified (⚠️ To verify) | Wrong/expired token or invalid parameters. | Request a new reset email. |

---

## Profiles & Entities

A user may have several **profiles** (sets of rights) and several **entities**. The active profile and entities define what the session can see and do.

All endpoints below use `GET`/`POST` with headers `Content-Type`, `Session-Token` (required), `App-Token` (if configured). Shared errors for the GET ones:

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | `ERROR_SESSION_TOKEN_MISSING` | Header missing. | Add `Session-Token`. |
| 400/401 | `ERROR_SESSION_TOKEN_INVALID` | Session invalid or expired. | Call `initSession` again. |

### getMyProfiles

Return all profiles of the logged-in user.

**`GET /getMyProfiles`**: no parameters, no body.

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/getMyProfiles"
```

**Response: `200 OK`**

```json
{ "myprofiles": [ { "id": 1, "name": "Super-admin", "entities": [ "..." ] } ] }
```

**Errors:** see the shared table above.

### getActiveProfile

Return the current active profile.

**`GET /getActiveProfile`**: no parameters, no body.

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/getActiveProfile"
```

**Response: `200 OK`**

```json
{ "name": "Super-admin", "entities": [ "..." ] }
```

**Errors:** see the shared table above.

### changeActiveProfile

Switch the session's active profile.

**`POST /changeActiveProfile`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `profiles_id` (JSON body) | integer | Required | source says `'all'` (⚠️ To verify) | New active profile ID. See [getMyProfiles](#getmyprofiles). |

> ⚠️ To verify: the source marks the parameter mandatory *and* gives a default of `'all'`. Its link example puts it in the query string, its curl example in JSON. Use JSON.

```bash
curl -X POST -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -d '{"profiles_id": 4}' \
  "$GLPI_URL/changeActiveProfile"
```

**Response:** `200 OK` (no body documented).

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | not specified | Bad input parameter. | Check the JSON body. |
| 404 | `ERROR_ITEM_NOT_FOUND` (⚠️ To verify) | Profile does not exist or is not usable. | Use an ID from `getMyProfiles`. |

### getMyEntities

Return all entities available to the user for the active profile.

**`GET /getMyEntities`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `is_recursive` | boolean | Optional | `false` | Also list sub-entities of the active entity. |

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/getMyEntities?is_recursive=true"
```

**Response: `200 OK`**

```json
{ "myentities": [ { "id": 71, "name": "my_entity" } ] }
```

**Errors:** see the shared table above.

### getActiveEntities

Return the active entities of the user.

**`GET /getActiveEntities`**: no parameters, no body.

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/getActiveEntities"
```

**Response: `200 OK`**. The text describes three keys: `active_entity`, `active_entity_recursive` (boolean) and `active_entities` (active entity and its sons). The source example nests them:

```json
{
  "active_entity": {
    "id": 1,
    "active_entity_recursive": true,
    "active_entities": [ { "id": 1 }, { "id": 71 } ]
  }
}
```

> ⚠️ To verify: whether the three keys are top-level or nested as in the example.

**Errors:** see the shared table above.

### changeActiveEntities

Change the active entity, optionally including sub-entities.

**`POST /changeActiveEntities`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `entities_id` (JSON body) | integer or `"all"` | Optional | `all` | New active entity; `"all"` loads all possible entities. See [getMyEntities](#getmyentities). |
| `is_recursive` (JSON body) | boolean | Optional | `false` | Include sub-entities. |

```bash
curl -X POST -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -d '{"entities_id": 1, "is_recursive": true}' \
  "$GLPI_URL/changeActiveEntities"
```

**Response:** `200 OK` (no body documented).

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | not specified | Bad input parameter. | Use an ID from `getMyEntities`. |

---

## Configuration

Both endpoints: `GET`, headers `Content-Type`, `Session-Token` (required), `App-Token` (if configured); no parameters, no body. Errors: same shared table as [Profiles & Entities](#profiles--entities).

### getFullSession

Return the PHP `$_SESSION` of the current session.

**`GET /getFullSession`**

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/getFullSession"
```

**Response: `200 OK`**

```json
{ "session": { "glpi_plugins": "...", "glpicookietest": "...", "glpicsrftokens": "..." } }
```

### getGlpiConfig

Return GLPI's global `$CFG_GLPI` configuration array.

**`GET /getGlpiConfig`**

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/getGlpiConfig"
```

**Response: `200 OK`**

```json
{ "cfg_glpi": { "languages": "...", "glpitables": "...", "unicity_types": "..." } }
```

---

## Items (CRUD)

`:itemtype` is a GLPI class name (e.g. `Computer`, `Ticket`, `User`, `Entity`). It must inherit from `CommonDBTM`, otherwise: `ERROR_ITEMTYPE_NOT_FOUND_NOR_COMMONDBTM`.

All endpoints use headers `Content-Type`, `Session-Token` (required), `App-Token` (if configured).

### Get an item

Return the fields of one item.

**`GET /:itemtype/:id`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `itemtype` (path) | string | Required | — | GLPI itemtype, e.g. `Computer`. |
| `id` (path) | integer | Required | — | Item ID. |
| `expand_dropdowns` | boolean | Optional | `false` | Dropdown names instead of IDs. |
| `get_hateoas` | boolean | Optional | `true` | Add a `links` attribute with related resources. |
| `get_sha1` | boolean | Optional | `false` | Return a sha1 signature instead of the full answer. |
| `with_devices` | boolean (⚠️) | Optional | — | Computer, NetworkEquipment, Peripheral, Phone, Printer only: include components. |
| `with_disks` | boolean (⚠️) | Optional | — | Computer only: include file systems. |
| `with_softwares` | boolean (⚠️) | Optional | — | Computer only: include installed software. |
| `with_connections` | boolean (⚠️) | Optional | — | Computer only: include direct connections (peripherals, printers). |
| `with_networkports` | boolean (⚠️) | Optional | — | Include network connections and details. |
| `with_infocoms` | boolean (⚠️) | Optional | — | Include financial/administrative information. |
| `with_contracts` | boolean (⚠️) | Optional | — | Include associated contracts. |
| `with_documents` | boolean (⚠️) | Optional | — | Include associated external documents. |
| `with_tickets` | boolean (⚠️) | Optional | — | Include associated tickets. |
| `with_problems` | boolean (⚠️) | Optional | — | Include associated problems. |
| `with_changes` | boolean (⚠️) | Optional | — | Include associated changes. |
| `with_notes` | boolean (⚠️) | Optional | — | Include notes. |
| `with_logs` | boolean (⚠️) | Optional | — | Include history. |
| `add_keys_names` | array | Optional | — | Friendly names. Array of foreign key(s) and/or `"id"`. |

(⚠️ To verify: the source gives no type or default for the `with_*` flags; presumably booleans.)

**Request body:** none.

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/Computer/71?expand_dropdowns=true"
```

**Response: `200 OK`**, header `Last-Modified` = item's last modification date.

```json
{
  "id": 71,
  "entities_id": "Root Entity",
  "name": "adelaunay-ThinkPad-Edge-E320",
  "serial": "12345",
  "otherserial": "test2",
  "contact": "adelaunay",
  "comment": "test222222qsdqsd",
  "date_mod": "2015-09-25 09:33:41",
  "computertypes_id": "Notebook",
  "manufacturers_id": "LENOVO",
  "states_id": "Production",
  "is_template": 0,
  "is_deleted": 0,
  "is_dynamic": 1,
  "users_id": "adelaunay",
  "links": [
    { "rel": "Entity", "href": "http://path/to/glpi/api/Entity/0" },
    { "rel": "Location", "href": "http://path/to/glpi/api/Location/3" }
  ]
}
```

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 401 | `ERROR_SESSION_TOKEN_INVALID` | Session invalid/expired. | `initSession`. |
| 401 | `ERROR_RIGHT_MISSING` | Active profile can't read this item. | Change profile/entity or adjust rights. |
| 404 | `ERROR_ITEM_NOT_FOUND` | No such `itemtype`/`id`. | Check ID and itemtype. |
| 400 | `ERROR_ITEMTYPE_NOT_FOUND_NOR_COMMONDBTM` | Unknown resource. | Check itemtype spelling. |

> To download a document's file, see [Download a document file](#download-a-document-file).

---

### Get all items

Return a paginated collection of an itemtype.

**`GET /:itemtype/`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `expand_dropdowns` | boolean | Optional | `false` | Dropdown names instead of IDs. |
| `get_hateoas` | boolean | Optional | `true` | Add `links`. |
| `only_id` | boolean | Optional | `false` | Keep only `id` keys. |
| `range` | string `start-end` | Optional | `0-49` | Pagination window, e.g. `150-199`. |
| `sort` | string | Optional | `1` | Source says "name of the field", but default `1` looks like a searchoption ID. ⚠️ To verify. |
| `order` | string | Optional | `ASC` | `ASC` or `DESC`. |
| `searchText` | array | Optional | `NULL` | Filters: key = field, value = text to search. |
| `is_deleted` | boolean | Optional | `false` | Return deleted (trashbin) items. |
| `add_keys_names` | array | Optional | — | Friendly names for fkeys and/or `"id"`. |
| `with_networkports` | boolean (⚠️) | Optional | — | Include network connections. |

**Request body:** none.

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/Computer/?expand_dropdowns=true&range=0-49"
```

**Response: `200 OK` or `206 Partial Content`**. Headers: `Content-Range: 0-49/200` (offset-limit/total), `Accept-Range: 990` (max for the itemtype, ⚠️ To verify exact meaning).

```json
[
  {
    "id": 34,
    "entities_id": "Root Entity",
    "name": "glpi",
    "serial": "VMware-42 01 f4 65 27 59 a9 fb-11 bc cd b8 64 68 1f 4b",
    "date_mod": "2011-12-16 17:52:55",
    "states_id": "Production",
    "is_deleted": 0,
    "links": [ { "rel": "Entity", "href": "http://path/to/glpi/api/Entity/0" } ]
  },
  { "id": 35, "name": "mavm1" }
]
```

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 401 | `ERROR_SESSION_TOKEN_INVALID` / `ERROR_RIGHT_MISSING` | Bad session or no right on this itemtype. | Re-init or change profile. |
| 400 | `ERROR_RANGE_EXCEED_TOTAL` | `range` start beyond total. | Use a start below the total in `Content-Range`. |
| 400 | `ERROR_FIELD_NOT_FOUND` | A `searchText` key isn't a column of the itemtype's table. | Use real column names (`name`, `serial`). |
| 400 | `ERROR_SQL` | Suspected SQL error in GLPI core. | Check `files/_logs`. |

---

### Get multiple items

Fetch several items, possibly of different itemtypes, in one request.

**`GET /getMultipleItems`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `items` | array of `{itemtype, items_id}` | Required | — | Items to fetch. |
| `expand_dropdowns`, `get_hateoas`, `get_sha1`, `with_*`, `add_keys_names` | — | Optional | as in [Get an item](#get-an-item) | Same meaning, applied to each item. |

**Request body:** none. The source's curl example also sends `-d` on this GET, contradicting the empty-body rule. Use the query string only. ⚠️ To verify.

```bash
curl -g -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/getMultipleItems?items[0][itemtype]=User&items[0][items_id]=2&items[1][itemtype]=Entity&items[1][items_id]=0"
```

**Response: `200 OK`**

```json
[ { "id": 2, "name": "glpi" }, { "id": 0, "name": "Root Entity" } ]
```

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 401 | `ERROR_SESSION_TOKEN_INVALID` / `ERROR_RIGHT_MISSING` | Bad session or missing right. | Re-init or change profile. |
| 404 | `ERROR_ITEM_NOT_FOUND` | An item doesn't exist. | Check each pair. ⚠️ To verify whether the whole call fails. |

---

### Add items

Create one or several items.

**`POST /:itemtype/`**

**Headers:** `Content-Type: application/json` (or `multipart/form-data`, see [Upload a document file](#upload-a-document-file)).

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `input` (JSON body) | object or array of objects | Required | — | Fields of the item(s) to create. An array creates several in one call. |

**Single item**

```bash
curl -X POST -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -d '{"input": {"name": "My single computer", "serial": "12345"}}' \
  "$GLPI_URL/Computer/"
```

**Response: `201 Created`**, header `Location: http://path/to/glpi/api/Computer/15`

```json
{ "id": 15 }
```

**Bulk**

```bash
curl -X POST -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -d '{"input": [{"name": "My first computer", "serial": "12345"}, {"name": "My 2nd computer", "serial": "67890"}, {"name": "My 3rd computer", "serial": "qsd12sd"}]}' \
  "$GLPI_URL/Computer/"
```

**Response: `207 Multi-Status`**, header `Link: http://path/to/glpi/api/Computer/8,http://path/to/glpi/api/Computer/9`

```json
[
  { "id": 8, "message": "" },
  { "id": false, "message": "You don't have permission to perform this action." },
  { "id": 9, "message": "" }
]
```

⚠️ To verify: status code when *every* bulk item succeeds (the source shows only 201 for single and 207 for partial).

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | `ERROR_BAD_ARRAY` | Body must be an array of objects. | Send `input` as object or array of objects. |
| 400 | `ERROR_GLPI_ADD` | GLPI core couldn't add the object. | Check `files/_logs`. |
| 207 | `ERROR_GLPI_PARTIAL_ADD` | Some items failed (missing field or rights). | Read per-item `message`. |
| 401 | `ERROR_RIGHT_MISSING` | Profile can't create this itemtype. | Change profile/rights. |

---

### Update items

Update one or several existing items.

**`PUT` or `PATCH /:itemtype/:id`** (or `/:itemtype/` with `id` inside `input`)

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` (path or body) | integer | Optional | — | Item ID. Can be omitted if each `input` object has an `id`. |
| `input` (JSON body) | object or array of objects | Required | — | Fields to update. Each object may contain `id`. |

```bash
# ID in the URL
curl -X PUT -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -d '{"input": {"otherserial": "xcvbn"}}' "$GLPI_URL/Computer/10"

# ID in the payload
curl -X PUT -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -d '{"input": {"id": 11, "otherserial": "abcde"}}' "$GLPI_URL/Computer/"

# Several items
curl -X PUT -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -d '{"input": [{"id": 16, "otherserial": "abcde"}, {"id": 17, "otherserial": "fghij"}]}' "$GLPI_URL/Computer/"
```

**Response: `200 OK`**

```json
[ { "10": true, "message": "" } ]
```

**Partial: `207 Multi-Status`**

```json
[ { "8": true, "message": "" }, { "2": false, "message": "Item not found" } ]
```

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | `ERROR_BAD_ARRAY` | Malformed `input`. | Send object or array of objects. |
| 400 | `ERROR_GLPI_UPDATE` | Core couldn't update. | Check `files/_logs`. |
| 207 | `ERROR_GLPI_PARTIAL_UPDATE` | Some items failed. | Read per-item `message`. |
| 401 | `ERROR_RIGHT_MISSING` | No update right. | Change profile/rights. |
| 404 | `ERROR_ITEM_NOT_FOUND` | Item doesn't exist. | Check the ID. |

---

### Delete items

Trash or permanently purge one or several items.

**`DELETE /:itemtype/:id`** (or `/:itemtype/` with IDs in `input`)

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` (path) | integer | Optional | — | Item ID. Takes precedence over `input`. |
| `input` (body) | object or array of `{id}` | Optional | — | IDs to delete when no URL `id`. |
| `force_purge` | boolean | Optional | `false` | If the itemtype has a trashbin, purge definitively. |
| `history` | boolean | Optional | `true` | `false` = don't log the deletion in global history. |

The source lists `force_purge`/`history` under query string, yet one example sends `force_purge` in the JSON body.

```bash
# Single, purge
curl -X DELETE -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/Computer/16?force_purge=true"

# Single, ID in body
curl -X DELETE -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -d '{"input": {"id": 11}, "force_purge": true}' "$GLPI_URL/Computer/"

# Several
curl -X DELETE -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -d '{"input": [{"id": 16}, {"id": 17}]}' "$GLPI_URL/Computer/"
```

**Responses**
- `200 OK` (multiple deletion): `[ {"16": true, "message": ""} ]`
- `204 No Content` (single deletion)
- `207 Multi-Status`: `[ {"16": true, "message": ""}, {"17": false, "message": "Item not found"} ]`

⚠️ To verify: the source says single deletion returns 204, but its first example (single item, `force_purge=true`) shows `200 OK` with a body.

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | `ERROR_NOT_DELETED` | Item must be marked for deletion before purge. | Trash it first, then purge. ⚠️ To verify exact workflow. |
| 400 | `ERROR_GLPI_DELETE` | Core couldn't delete. | Check `files/_logs`. |
| 207 | `ERROR_GLPI_PARTIAL_DELETE` | Some items failed. | Read per-item `message`. |
| 401 | `ERROR_RIGHT_MISSING` | No delete right. | Change profile/rights. |

---

## Sub-items

### Get sub-items

Return rows of a sub-itemtype linked to an item (e.g. the `Log` of a `User`).

**`GET /:itemtype/:id/:sub_itemtype`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `itemtype` (path) | string | Required | — | Parent itemtype. |
| `id` (path) | integer | Required | — | Parent item ID. |
| `sub_itemtype` (path) | string | Required | — | Sub-itemtype, e.g. `Log`. |
| `expand_dropdowns` | boolean | Optional | `false` | Dropdown names instead of IDs. |
| `get_hateoas` | boolean | Optional | `true` | Add `links`. |
| `only_id` | boolean | Optional | `false` | Keep only `id` keys. |
| `range` | string | Optional | `0-49` | Pagination, e.g. `150-199`. |
| `sort` | integer | Optional | `1` | Searchoption ID to sort by. |
| `order` | string | Optional | `ASC` | `ASC` or `DESC`. |
| `add_keys_names` | array | Optional | — | Friendly names. |

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/User/2/Log"
```

**Response: `200 OK`**, headers `Content-Range: 0-49/200`, `Accept-Range: 990`

```json
[
  {
    "id": 22117,
    "itemtype": "User",
    "items_id": 2,
    "itemtype_link": "Profile",
    "linked_action": 17,
    "user_name": "glpi (27)",
    "date_mod": "2015-10-13 10:00:59",
    "id_search_option": 0,
    "old_value": "",
    "new_value": "super-admin (4)"
  }
]
```

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 401 | `ERROR_SESSION_TOKEN_INVALID` / `ERROR_RIGHT_MISSING` | Bad session or missing right. | Re-init or change profile. |
| 404 | `ERROR_ITEM_NOT_FOUND` | Parent item not found. | Check `itemtype`/`id`. |
| 400 | `ERROR_RANGE_EXCEED_TOTAL` | `range` beyond total. | Lower the range start. |

---

## Search

### listSearchOptions

List the searchoptions (columns) of an itemtype, to find field IDs for [Search items](#search-items).

**`GET /listSearchOptions/:itemtype`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `itemtype` (path) | string | Required | — | Itemtype to describe. |
| `raw` | (⚠️ type not stated) | Optional | — | Return searchoptions uncleaned, as provided by the core. |

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/listSearchOptions/Computer"
```

**Response: `200 OK`** (format `searchoption_id: {option_content}`)

```json
{
  "common": "Characteristics",
  "1": { "name": "Name", "table": "glpi_computers", "field": "name", "linkfield": "name", "datatype": "itemlink", "uid": "Computer.name" },
  "2": { "name": "ID", "table": "glpi_computers", "field": "id", "linkfield": "id", "datatype": "number", "uid": "Computer.id" },
  "3": { "name": "Location", "table": "glpi_locations", "field": "completename", "linkfield": "locations_id", "datatype": "dropdown", "uid": "Computer.Location.completename" }
}
```

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 401 | `ERROR_SESSION_TOKEN_INVALID` | Bad session. | Re-init. |
| 400 | `ERROR_ITEMTYPE_NOT_FOUND_NOR_COMMONDBTM` | Unknown itemtype. | Check spelling. |

---

### Search items

Expose GLPI's search engine: combine criteria to list items of an itemtype. The special itemtype `AllAssets` returns all asset types combined.

**`GET /search/:itemtype/`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `criteria` | array of objects | Optional | — | Filters. See [criteria](#searching-criteria-options-and-field-ids). |
| `metacriteria` | array of objects | Optional | — | **Deprecated.** Use `criteria` with `meta=true`. |
| `sort` | integer | Optional | `1` | Searchoption ID to sort by. |
| `order` | string | Optional | `ASC` | `ASC` or `DESC`. |
| `range` | string | Optional | `0-49` | Pagination window, e.g. `150-199`. |
| `forcedisplay` | array of integers | Optional | empty | Columns to return. Empty = display preferences + searched criteria. Some columns are always present (1, 2, 80). |
| `rawdata` | boolean | Optional | `false` | Include raw search engine data (SQL, full searchoptions…). |
| `withindexes` | boolean | Optional | `false` | Rows keyed by item ID instead of an ordered array. |
| `uid_cols` | boolean | Optional | `false` | Name columns by searchoption `uid` instead of numeric ID. |
| `giveItems` | boolean | Optional | `false` | Also return core-parsed HTML in `data_html`. |

**Request body:** none.

Example: Monitors whose field 23 contains `GSM` and field 1 contains `W2`.

```bash
curl -g -G -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  --data-urlencode 'criteria[0][link]=AND' \
  --data-urlencode 'criteria[0][itemtype]=Monitor' \
  --data-urlencode 'criteria[0][field]=23' \
  --data-urlencode 'criteria[0][searchtype]=contains' \
  --data-urlencode 'criteria[0][value]=GSM' \
  --data-urlencode 'criteria[1][link]=AND' \
  --data-urlencode 'criteria[1][itemtype]=Monitor' \
  --data-urlencode 'criteria[1][field]=1' \
  --data-urlencode 'criteria[1][searchtype]=contains' \
  --data-urlencode 'criteria[1][value]=W2' \
  --data-urlencode 'range=0-2' \
  --data-urlencode 'forcedisplay[0]=1' \
  "$GLPI_URL/search/Monitor"
```

**Response: `200 OK` or `206 Partial Content`**, headers `Content-Range: 0-2/2`, `Accept-Range: 990`

```json
{
  "totalcount": 2,
  "range": "0-2",
  "data": [
    { "1": "W2242", "80": "Root Entity", "23": "GSM" },
    { "1": "W2252", "80": "Root Entity", "23": "GSM" }
  ]
}
```

(`rawdata` is added when requested.) ⚠️ To verify: the source's real example shows an extra `"count"`, no `"range"` key, and `data` keyed by item ID (`{"11": {...}, "7": {...}}`), which matches `withindexes=true` rather than the default array. Inspect a real response.

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 401 | `ERROR_SESSION_TOKEN_INVALID` / `ERROR_RIGHT_MISSING` | Bad session or no right. | Re-init or change profile. |
| 400 | `ERROR_RANGE_EXCEED_TOTAL` | `range` beyond total. | Lower the range start. |
| 400 | `ERROR_SQL` | SQL error in core (e.g. bad field ID). | Verify IDs with `listSearchOptions`; check logs. |

---

### Searching: criteria, options and field IDs

**Step 1: find field IDs.** Field IDs ("searchoptions") are integers specific to each itemtype. Look them up with [listSearchOptions](#listsearchoptions). In the source's `Computer` output: `1` = Name, `2` = ID, `3` = Location. Field `80` is documented as the Entity column.

> ⚠️ To verify: the source also says columns 1 (id), 2 (name) and 80 (Entity) are always present, which contradicts the `Computer` listing (1 = Name, 2 = ID).

**Step 2: build `criteria`.** Each criterion uses these keys:

| Key | Meaning |
|---|---|
| `link` | Logical operator with the previous criterion (optional for the first). Source lists `AND, OR, AND NOT, AND NOT` (last two identical; one is probably `OR NOT`, ⚠️ To verify). |
| `field` | Searchoption ID. |
| `searchtype` | `contains`, `equals`, `notequals`, `lessthan`, `morethan`, `under`, `notunder`. |
| `value` | Value to search. |
| `meta` | `true` if the criterion targets another itemtype linked to the searched one. |
| `itemtype` | With `meta=true`: the other itemtype. |
| `criteria` | Instead of `field`/`value`: nested criteria (grouping). |

**Search-type rules**

- `contains` is a wildcard search by default. Anchor with `^` (starts with) and/or `$` (ends with), e.g. `^W2`.
- `equals` / `notequals` are designed for **dropdown** fields; don't expect strict text equality.
- `under` / `notunder` are not explained in the source (⚠️ To verify; presumably hierarchical items like entities).

**Arrays in a URL.** Use bracket notation: `criteria[0][field]=1&criteria[0][searchtype]=contains&criteria[0][value]=abc`. With curl, use `-g -G --data-urlencode`.

**Pagination.** `range=0-49` is the default (50 rows). Read `Content-Range` (`start-end/total`) and request the next window yourself. `206` means partial content.

### Search examples

> Field IDs below are **examples to validate with `listSearchOptions`**. The source doesn't list `Ticket` searchoptions. ⚠️ To verify every ID and status value.

**Example 1: Computers in a given entity**

Field `80` (Entity, documented). ⚠️ To verify whether `equals` on 80 expects the entity ID or name; `under` may include sub-entities.

```bash
curl -g -G -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  --data-urlencode 'criteria[0][field]=80' \
  --data-urlencode 'criteria[0][searchtype]=equals' \
  --data-urlencode 'criteria[0][value]=1' \
  --data-urlencode 'forcedisplay[0]=1' \
  --data-urlencode 'forcedisplay[1]=2' \
  --data-urlencode 'range=0-49' \
  "$GLPI_URL/search/Computer"
```

**Example 2: Open tickets assigned to a user**

```bash
TECH_FIELD=5        # ⚠️ To verify: "Technician" searchoption of Ticket
STATUS_FIELD=12     # ⚠️ To verify: "Status" searchoption of Ticket
USER_ID=27
CLOSED_VALUE=6      # ⚠️ To verify: status value meaning "Closed"

curl -g -G -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  --data-urlencode "criteria[0][field]=$TECH_FIELD" \
  --data-urlencode 'criteria[0][searchtype]=equals' \
  --data-urlencode "criteria[0][value]=$USER_ID" \
  --data-urlencode 'criteria[1][link]=AND' \
  --data-urlencode "criteria[1][field]=$STATUS_FIELD" \
  --data-urlencode 'criteria[1][searchtype]=notequals' \
  --data-urlencode "criteria[1][value]=$CLOSED_VALUE" \
  --data-urlencode 'sort=1' --data-urlencode 'order=DESC' \
  --data-urlencode 'range=0-49' \
  "$GLPI_URL/search/Ticket"
```

"Open" may also mean "not solved"; decide which status values to exclude.

**Example 3: Computers whose name starts with "lap" AND linked to a given user (meta criterion)**

```bash
curl -g -G -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  --data-urlencode 'criteria[0][field]=1' \
  --data-urlencode 'criteria[0][searchtype]=contains' \
  --data-urlencode 'criteria[0][value]=^lap' \
  --data-urlencode 'criteria[1][link]=AND' \
  --data-urlencode 'criteria[1][meta]=true' \
  --data-urlencode 'criteria[1][itemtype]=User' \
  --data-urlencode 'criteria[1][field]=1' \
  --data-urlencode 'criteria[1][searchtype]=equals' \
  --data-urlencode 'criteria[1][value]=1' \
  "$GLPI_URL/search/Computer"
```

**Example 4: Nested criteria, `name contains "srv" AND (field 34 = 1 OR field 35 = 1)`**

```bash
curl -g -G -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  --data-urlencode 'criteria[0][field]=1' \
  --data-urlencode 'criteria[0][searchtype]=contains' \
  --data-urlencode 'criteria[0][value]=srv' \
  --data-urlencode 'criteria[1][link]=AND' \
  --data-urlencode 'criteria[1][criteria][0][field]=34' \
  --data-urlencode 'criteria[1][criteria][0][searchtype]=equals' \
  --data-urlencode 'criteria[1][criteria][0][value]=1' \
  --data-urlencode 'criteria[1][criteria][1][link]=OR' \
  --data-urlencode 'criteria[1][criteria][1][field]=35' \
  --data-urlencode 'criteria[1][criteria][1][searchtype]=equals' \
  --data-urlencode 'criteria[1][criteria][1][value]=1' \
  "$GLPI_URL/search/Computer"
```

Nesting follows the source's JSON example; fields 34/35 come from it, so replace them with IDs from your own `listSearchOptions`.

---

## Massive actions

Apply one operation to several items (update, clone, add note, restore…). Headers for all four endpoints: `Content-Type`, `Session-Token` (required), `App-Token` (if configured).

### Get massive actions for an itemtype

**`GET /getMassiveActions/:itemtype/`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `itemtype` (path) | string | Required | — | Itemtype. |
| `is_deleted` | boolean | Optional | `false` | Show actions specific to trashbin items. |

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/getMassiveActions/Computer?is_deleted=1"
```

**Response: `200 OK`**

```json
[
  { "key": "MassiveAction:purge_item_but_devices", "label": "Delete permanently but keep devices" },
  { "key": "MassiveAction:purge", "label": "Delete permanently and remove devices" },
  { "key": "MassiveAction:restore", "label": "Restore" },
  { "key": "Lock:unlock", "label": "Unlock components" }
]
```

Without `is_deleted`, keys include `MassiveAction:update`, `MassiveAction:clone`, `MassiveAction:delete` ("Put in trashbin"), `MassiveAction:add_note`, `MassiveAction:amend_comment`, `Document_Item:add`, `Contract_Item:add`, etc.

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | `ERROR_ITEMTYPE_NOT_FOUND_NOR_COMMONDBTM` | Unknown itemtype. | Check spelling. |
| 401 | `ERROR_SESSION_TOKEN_INVALID` | Bad session. | Re-init. |

### Get massive actions for an item

**`GET /getMassiveActions/:itemtype/:id`**: no query parameters documented.

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/getMassiveActions/Computer/4"
```

**Response: `200 OK`**. The list depends on the item's state: in the source, item 4 (in the trashbin) returns restore/purge actions, item 3 returns the normal ones.

```json
[
  { "key": "MassiveAction:purge_item_but_devices", "label": "Delete permanently but keep devices" },
  { "key": "MassiveAction:purge", "label": "Delete permanently and remove devices" },
  { "key": "MassiveAction:restore", "label": "Restore" },
  { "key": "Lock:unlock", "label": "Unlock components" }
]
```

**Errors:** same as above.

### Get massive action parameters

**Experimental:** some required parameters may be missing from the response.

**`GET /getMassiveActionParameters/:itemtype/:massive_action_key`**

⚠️ To verify: the source URL line is `getMassiveActionParameters/:itemtype/`, but both examples append the action key.

```bash
curl -X GET -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  "$GLPI_URL/getMassiveActionParameters/Computer/Contract_Item:add"
```

**Response: `200 OK`**

```json
[ { "name": "peer_contracts_id", "type": "dropdown" } ]
```

(For `MassiveAction:add_note` the source returns `[ { "name": "add_note", "type": "text" } ]`.)

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | `ERROR_MASSIVEACTION_KEY` | Missing/invalid action key. | List keys with `getMassiveActions`. |
| 401 | `ERROR_SESSION_TOKEN_INVALID` | Bad session. | Re-init. |

### Apply a massive action

**`POST /applyMassiveAction/:itemtype/:massive_action_key`**

⚠️ To verify: the source URL line is `applyMassiveAction/:itemtype/`, but its example appends the action key.

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `ids` (JSON body) | array of integers | Required | — | Items to process. |
| `input` (JSON body) | object | Depends on action | — | Action-specific parameters (see getMassiveActionParameters). Source example: `{"amendment": "newtext"}`. ⚠️ To verify structure for other actions. |

```bash
curl -X POST -H 'Content-Type: application/json' \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -d '{"ids": [2, 3], "input": {"amendment": "newtext"}}' \
  "$GLPI_URL/applyMassiveAction/Computer/MassiveAction:amend_comment"
```

**Response: `200 OK`**

```json
{ "ok": 2, "ko": 0, "noright": 0, "messages": [] }
```

Status codes: `200` all processed, `207` some failed, `422` all failed.

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | `ERROR_MASSIVEACTION_KEY` | Missing/invalid action key. | Use a key from `getMassiveActions`. |
| 400 | `ERROR_MASSIVEACTION_NO_IDS` | No `ids`. | Send a non-empty `ids` array. |
| 207 | — | Partial success. | Check `ko`, `noright`, `messages`. |
| 422 | — | Every item failed. | Check `messages`, rights, parameters. |

---

## Documents & files

### Upload a document file

Create a `Document` item with its file, using `multipart/form-data`. This is [Add items](#add-items) with a specific payload layout.

**`POST /Document/`**

**Headers:** `Content-Type: multipart/form-data`, `Session-Token` (required), `App-Token` (if configured).

| Form part | Type | Required | Description |
|---|---|---|---|
| `uploadManifest` | JSON string (`type=application/json`) | Required | Same content as Add items' JSON payload, e.g. `{"input": {"name": "...", "_filename": ["file.txt"]}}`. |
| `filename[0]` | file | Required | The file (more files via `filename[1]`…, ⚠️ To verify). |

```bash
curl -X POST \
  -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -F 'uploadManifest={"input": {"name": "Uploaded document", "_filename" : ["file.txt"]}};type=application/json' \
  -F 'filename[0]=@file.txt' \
  "$GLPI_URL/Document/"
```

The source also sets `Content-Type: multipart/form-data` manually; curl sets it (with boundary) itself when `-F` is used. ⚠️ To verify for other HTTP clients.

**Response: `201 Created`**, header `Location: http://path/to/glpi/api/Document/1`

```json
{ "id": 1, "message": "Document move succeeded.", "upload_result": { "...": "..." } }
```

**Errors:** same as [Add items](#add-items).

---

### Download a document file

Download the raw file attached to a `Document`.

**`GET /Document/:id`**

**Headers:** `Session-Token` (required), `App-Token` (if configured), and **one of**: `Accept: application/octet-stream`, or query parameter `alt=media`.

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` (path) | integer | Required | — | Document ID. |
| `alt` | string | `alt` or `Accept` header required | — | Must be `media`. |

> ⚠️ To verify: the source's examples send the ID in a `-d` body on a GET (contradicting the empty-body rule) and write the URL as `Document/&alt=media`. The forms below follow `apirest.php/Document/:id`; test them.

```bash
# Accept header
curl -X GET -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -H "Accept: application/octet-stream" -o downloaded_file \
  "$GLPI_URL/Document/11"

# alt=media
curl -X GET -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -o downloaded_file "$GLPI_URL/Document/11?alt=media"
```

**Response: `200 OK`**, body = raw file.

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | not specified | Missing `Accept`/`alt` or bad input. | Add `Accept: application/octet-stream` or `alt=media`. |
| 401 | `ERROR_SESSION_TOKEN_INVALID` / `ERROR_RIGHT_MISSING` | Bad session or no right on documents. | Re-init or change profile. |
| 404 | `ERROR_ITEM_NOT_FOUND` | Document not found. | Check the ID. |

---

### Get a user's profile picture

**`GET /User/:id/Picture`**

| Name | Type | Required | Default | Description |
|---|---|---|---|---|
| `id` (path) | integer | Required | — | User ID. |

```bash
curl -X GET -H "Session-Token: $SESSION_TOKEN" -H "App-Token: $APP_TOKEN" \
  -o picture.img "$GLPI_URL/User/2/Picture/"
```

**Response:** `200 OK` (body = raw image) or `204 No Content` (user has no picture).

| HTTP | GLPI code | Meaning | Fix |
|---|---|---|---|
| 400 | not specified | Bad input parameter. | Check the user ID. |

---

## Sanitized content

By default the API returns **sanitized** content: HTML special characters are encoded. To get raw values, send:

```
X-GLPI-Sanitized-Content: false
```

⚠️ To verify: whether this header also affects data you send. The source only describes returned content.

---

## Error reference

All GLPI error codes in the source. The source gives no code → HTTP status mapping.

| GLPI code | Meaning | How to fix it |
|---|---|---|
| `ERROR_ITEM_NOT_FOUND` | `itemtype`/`id` not in the database. | Check ID and itemtype. |
| `ERROR_BAD_ARRAY` | HTTP body must be an array of objects. | Send `input` as object or array of objects. |
| `ERROR_METHOD_NOT_ALLOWED` | Resource doesn't exist or method not allowed. | Check URL and HTTP method. |
| `ERROR_RIGHT_MISSING` | The profile lacks rights for this action. | `changeActiveProfile`, or adjust the profile in GLPI. |
| `ERROR_SESSION_TOKEN_INVALID` | Invalid `Session-Token`. | Call `initSession` again. |
| `ERROR_SESSION_TOKEN_MISSING` | No `Session-Token` header. | Add it. |
| `ERROR_APP_TOKEN_PARAMETERS_MISSING` | API requires an `App-Token` header. | Add it. |
| `ERROR_WRONG_APP_TOKEN_PARAMETER` | App-Token not in GLPI's API config. | Use the right token. |
| `ERROR_NOT_DELETED` | Item must be marked for deletion before being deleted for good. | Trash first, then purge. |
| `ERROR_NOT_ALLOWED_IP` | No active API client matches your IP. | Check *Configuration → Setup → API*. |
| `ERROR_LOGIN_PARAMETERS_MISSING` | Missing login+password or `user_token`. | Provide one. |
| `ERROR_LOGIN_WITH_CREDENTIALS_DISABLED` | Credential login disabled. | Use `user_token`. |
| `ERROR_GLPI_LOGIN_USER_TOKEN` | Invalid `user_token`. | Check user preferences. |
| `ERROR_GLPI_LOGIN` | GLPI core login failure (not API-specific). | Check user and `files/_logs`. |
| `ERROR_ITEMTYPE_NOT_FOUND_NOR_COMMONDBTM` | Neither a predefined endpoint nor a `CommonDBTM` resource. | Check endpoint/itemtype name. |
| `ERROR_SQL` | Suspected SQL error (GLPI core). | Check `files/_logs`. |
| `ERROR_RANGE_EXCEED_TOTAL` | `range` above total available count. | Lower the range start. |
| `ERROR_GLPI_ADD` | Core failed to add. | Check `files/_logs`. |
| `ERROR_GLPI_PARTIAL_ADD` | Some objects failed; results collection returned. | Read per-item messages. |
| `ERROR_GLPI_UPDATE` | Core failed to update. | Check `files/_logs`. |
| `ERROR_GLPI_PARTIAL_UPDATE` | Some updates failed; results collection returned. | Read per-item messages. |
| `ERROR_GLPI_DELETE` | Core failed to delete. | Check `files/_logs`. |
| `ERROR_GLPI_PARTIAL_DELETE` | Some deletions failed; results collection returned. | Read per-item messages. |
| `ERROR_MASSIVEACTION_KEY` | Missing/invalid massive action key. | Use `getMassiveActions`. |
| `ERROR_MASSIVEACTION_NO_IDS` | No IDs for a massive action. | Provide `ids`. |
| `ERROR_FIELD_NOT_FOUND` | A `searchText` key isn't a column of the itemtype's table. | Use existing column names. |
| `ERROR_UNKNOWN` | Unexpected condition. | Check server logs or contact support. |

---

## Common pitfalls

1. **Expired or invalid session.** `ERROR_SESSION_TOKEN_INVALID` → call `initSession` again; build your client to re-authenticate and retry once. ⚠️ To verify: session lifetime is not given in the source.
2. **Missing headers.** Always send `Content-Type`; `Session-Token` on every call except `initSession`/`lostPassword`; `App-Token` whenever one is configured (`ERROR_APP_TOKEN_PARAMETERS_MISSING`).
3. **Body on a GET.** Returns HTTP 400. Move everything to the query string (some source examples, `getMultipleItems` and document download, wrongly show a body).
4. **Rights and profile.** `ERROR_RIGHT_MISSING` refers to the *active* profile. Check `getActiveProfile`, switch with `changeActiveProfile`. Also check active entities (`getActiveEntities`, `changeActiveEntities`); `is_recursive` controls sub-entities.
5. **Session write mode.** Read-only by default (parallel calls OK). `session_write=true` locks the session and serializes calls.
6. **Pagination with `range`.** Default `0-49` = only 50 rows. Loop `50-99`, `100-149`… using the total from `Content-Range`. A start beyond the total gives `ERROR_RANGE_EXCEED_TOTAL`. `206` is partial content, not a failure.
7. **Encoding.** Array parameters contain brackets; use `curl -g -G --data-urlencode` or your HTTP library's params feature. Returned text is HTML-encoded by default (`&nbsp;` appears in the source output); send `X-GLPI-Sanitized-Content: false` for raw values.
8. **`equals` is not a strict match.** It's designed for dropdowns; `contains` is wildcard (use `^`/`$`).
9. **Field IDs vary per itemtype.** Never hard-code IDs from another instance; use `listSearchOptions`.
10. **`sort` differs by endpoint.** "Get all items" says field *name*; search and sub-items use searchoption *ID*. ⚠️ To verify.
11. **Delete in two steps.** Trash first, then purge (`ERROR_NOT_DELETED`), or use `force_purge=true` where the itemtype has a trashbin.
12. **Check bulk results item by item.** `207` = partial success; inspect each entry (`id: false`, `message`).
13. **Row order.** With `withindexes=true` rows are keyed by ID and JSON object order isn't guaranteed; the default array keeps order.
14. **Authorization header lost (Apache + PHP-FPM).** See [Server configuration](#server-configuration).
15. **Password recovery** works only if GLPI notifications are enabled and the email matches a user.
16. **Basic auth encoding.** Use `echo -n 'login:password' | base64` (`-n` avoids a trailing newline).
17. **Keep tokens secret.** Tokens in query strings can end up in server logs; prefer headers.

---

## Server configuration

`http://path/to/glpi/apirest.php` works without extra configuration. The examples below redirect `http://.../glpi/api/` to `apirest.php`.

### Apache HTTPD

Uncomment these lines in GLPI's root `.htaccess`:

```apacheconf
<IfModule mod_rewrite.c>
   RewriteEngine On
   RewriteCond %{REQUEST_FILENAME} !-f
   RewriteCond %{REQUEST_FILENAME} !-d
   RewriteRule api/(.*)$ apirest.php/$1
</IfModule>
```

Also enable the Apache rewrite module and allow GLPI's `.htaccess` (`AllowOverride`).

**Apache + PHP-FPM:** the `Authorization` header may not reach PHP. Either:

- pass `user_token` or credentials as GET parameters (⚠️ To verify exact names; `ERROR_LOGIN_PARAMETERS_MISSING` mentions `login`, `password`, `user_token`), or
- add to your virtual host: `SetEnvIf Authorization "(.*)" HTTP_AUTHORIZATION=$1`.

### Nginx

Example (Ubuntu, PHP 7 FPM):

```nginx
server {
   listen 80 default_server;
   listen [::]:80 default_server;

   # change here to match your GLPI directory
   root /var/www/html/glpi/;

   index index.html index.htm index.nginx-debian.html index.php;
   server_name localhost;

   location / {
      try_files $uri $uri/ =404;
      autoindex on;
   }

   location /api {
      rewrite ^/api/(.*)$ /apirest.php/$1 last;
   }

   location ~ [^/]\.php(/|$) {
      fastcgi_pass unix:/run/php/php7.0-fpm.sock;

      # split $uri into $fastcgi_script_name and $fastcgi_path
      fastcgi_split_path_info ^(.+\.php)(/.+)$;

      # check that the PHP script exists before passing it
      try_files $fastcgi_script_name =404;

      # bypass the fact that try_files resets $fastcgi_path_info
      # see: http://trac.nginx.org/nginx/ticket/321
      set $path_info $fastcgi_path_info;
      fastcgi_param  PATH_INFO $path_info;

      fastcgi_param  PATH_TRANSLATED    $document_root$fastcgi_script_name;
      fastcgi_param  SCRIPT_FILENAME    $document_root$fastcgi_script_name;

      include fastcgi_params;

      # allow directory index
      fastcgi_index index.php;
   }
}
```

---

## Glossary

| Term | Definition |
|---|---|
| **Endpoint** | A resource exposed by the API; the URL where a client accesses it. |
| **Method** | The HTTP verb (GET, POST, PUT, PATCH, DELETE) for the action to perform. |
| **itemtype** | A GLPI type (asset, ITIL object, configuration object…). Must be a class inheriting `CommonDBTM` (e.g. `Computer`, `Ticket`, `User`, `Entity`). |
| **searchOption** | Integer column identifier of an itemtype (e.g. 1 → name, 2 → id for `Computer` in the source). Listed by `listSearchOptions`; used as `field` in criteria. |
| **Criteria / criterion** | A search filter object (`field`, `searchtype`, `value`, `link`…). |
| **Meta-criterion** | A criterion on a different itemtype linked to the searched one (`meta=true` + `itemtype`). |
| **Entity** | An organizational scope arranged as a tree (root entity + sub-entities). Items belong to entities; the session's active entities limit what you see. Field `80` is the Entity column in searches. |
| **Recursive (`is_recursive`)** | Include the sub-entities of the active entity. |
| **Profile** | A set of rights assigned to a user. A user can have several; one is *active* per session. |
| **Active profile / active entities** | Profile and entities currently applied to the session; changed via `changeActiveProfile` / `changeActiveEntities`. |
| **Dropdown** | A field referencing another table (e.g. `locations_id`). Returns an ID by default; `expand_dropdowns=true` returns the name. |
| **HATEOAS (`get_hateoas`)** | When enabled (default), items include a `links` array (`rel` + `href`) of related resources. |
| **Trashbin** | Soft-deletion state (`is_deleted`) for itemtypes that support it. Trash before purge. |
| **Purge (`force_purge`)** | Definitive deletion. |
| **Massive action** | An operation applied to several items at once, identified by a key like `MassiveAction:update`. |
| **JSON payload** | The HTTP request body in JSON. |
| **Query string** | URL parameters after `?`. |
| **User token** | A string representing a user, used instead of login/password. Found in user settings ("Remote access key"). |
| **Session token** | A string identifying a valid GLPI session. Returned by `initSession`, required by all other endpoints. |
| **App(lication) token** | Optional API access filter. GLPI looks for an API client matching your IP and the app token (if provided); each client has its own history. |
| **Sanitized content** | API output with HTML special characters encoded (default). Disable with `X-GLPI-Sanitized-Content: false`. |