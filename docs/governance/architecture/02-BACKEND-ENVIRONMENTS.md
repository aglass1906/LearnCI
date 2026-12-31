# 02 — Backend Environments

> **Status:** Living  
> **Introduced by:** [Story ab00bc-10.1](../backlog/epic-ab00bc-0010-accounts-sync/stories/STORY-ab00bc-0010.0001-BACKEND-ENVIRONMENTS.md)  
> **Index:** [`README.md`](./README.md)

Debug builds can connect to a DEV or TEST Supabase Backend defined in a local file. Release builds always use PROD. One environment is chosen at launch and applies to the whole app for the life of the process: sign-in, sync, the story library, story media, and CarPlay.

## Components

| Component | Location | Responsibility |
|---|---|---|
| `AppConfig.Backend` | `LearnCI/AppConfig.swift` | Built-in PROD and the process-wide `AppConfig.backend` |
| `BackendStorage` | `LearnCI/Backend/BackendStorage.swift` | Per-environment locations for local data |
| `BackendEnvironmentCatalog`, `BackendLaunch`, `BackendSelectionStore` | `LearnCI/Backend/BackendEnvironments.swift` | Parsing, validation, launch resolution, and the saved choice |
| `BackendEnvironmentManager` | `LearnCI/Backend/BackendEnvironmentManager.swift` | `@Observable` state for switching, injected from `LearnCIApp.swift` |
| Views | `LearnCI/Views/Backend/BackendEnvironmentViews.swift` | Badge, picker, confirmation, **Reopen LearnCI**, and launch problem screens |

Everything except `AppConfig` and `BackendStorage` is compiled only under `#if DEBUG`.

## Environments file

Copy `Config/BackendEnvironments.example.json` to `Config/BackendEnvironments.json`, which is gitignored, and rebuild. The **Bundle Backend Environments** build phase copies the file into the app for the `Debug` configuration only. To bundle a file from elsewhere, pass `BACKEND_ENVIRONMENTS_FILE=<absolute path>` to `xcodebuild`.

| Field | Required | Meaning |
|---|---|---|
| `default_environment` | No | `id` used when nothing else is chosen. `prod` is accepted. |
| `environments` | Yes | Ordered list of entries. |
| `id` | Yes | Stable identifier. `prod` is reserved. |
| `name` | No | Display name. Defaults to `id`. |
| `supabase_url` | Yes | `http` or `https` URL without credentials, query, or fragment. |
| `publishable_key` | Yes | An `sb_publishable_` key or a JWT whose role is `anon`. |
| `media_bucket` | No | Defaults to `audio-stories`. |
| `web_portal_url` | No | Overrides `AppConfig.webPortalBaseURL`, which is otherwise `http://localhost:3000` in Debug. |

PROD comes from `AppConfig.productionBackend` and is always listed last. Without the file, PROD is the only environment. Blank optional fields count as absent.

## Validation

An entry stays listed but unavailable, with the reason, when:

- its URL or key is missing or invalid, or an optional field is invalid;
- its key starts with `sb_secret_` or is a `service_role` JWT;
- another entry has the same host and port (both are unavailable);
- it uses PROD's host on any port.

The whole file is rejected, and the app shows **Environment Configuration Error**, for malformed JSON, a field of the wrong type, a missing `environments` list, an empty or duplicate `id`, the reserved `id` `prod`, or a `default_environment` that names no environment.

Messages name fields and never include key values. `AppConfig.Backend.description` also omits the key.

## Choosing the active environment

`BackendLaunch.current` is resolved once, before `LearnCIApp` creates any manager or store.

1. The `-backendEnvironment <id>` launch argument, for that launch only.
2. The saved choice (`backendEnvironment.selectedID` in standard `UserDefaults`).
3. `default_environment`.
4. PROD.

If the chosen environment is unknown or unavailable, the app shows **Choose an Environment** with the reason and creates no Supabase client, store, or manager. It never falls through to a lower-priority choice.

```bash
xcrun simctl launch booted com.sankofaplex.LearnCI -backendEnvironment test
```

`-uiTesting` runs and the unit test host ignore the file and use the built-in configuration.

## Switching

The **Environment** menu appears on the sign-in screen and under **Development** in Profile when more than one environment is configured. Choosing one asks for confirmation, saves the choice, stops audio, and covers the app with **Reopen LearnCI**. **Cancel** restores the previously saved choice. The app never terminates itself.

A text badge with the active name appears on the sign-in screen and in `UserHeader` under the same condition. In the header it sits below the user name, or on its own row at accessibility text sizes. Profile always shows the active name and host in Debug builds.

## Local data

Non-PROD storage is namespaced by `id` plus host and port, so pointing an `id` at another host starts empty. Data returns when the user switches back. `<ns>` is a readable prefix followed by a hash.

| Data | PROD | Other environments |
|---|---|---|
| Supabase session | SDK default Keychain service and key | Keychain service `com.sankofaplex.LearnCI.session.<ns>` |
| SwiftData | `Application Support/default.store` | `Application Support/BackendEnvironments/<ns>/LearnCI.store` |
| Downloads | `Application Support/LearnCIDownloads` | `Application Support/BackendEnvironments/<ns>/LearnCIDownloads` |
| Story caches | `Caches/PublishedStories` | `Caches/BackendEnvironments/<ns>/PublishedStories` |
| Image cache | Default `URLCache` location | `Caches/BackendEnvironments/<ns>/Images` |
| Backend-related defaults | `UserDefaults.standard` | Suite `com.sankofaplex.LearnCI.backend.<ns>` |

Use `BackendStorage.currentDefaults` for any new `UserDefaults` value that refers to Backend or account data. It holds the playback queue, download records, podcast session and refresh time, and the YouTube connection and its caches. Device preferences (`@AppStorage` filters and sort order, the onboarding preview flag) and the on-device OpenAI key stay in `UserDefaults.standard`.

Profile actions that clear data go through these locations and affect only the active environment.

## Release builds

The build phase leaves the file out, and `AppConfig.launchBackend(for: .release)` returns PROD without consulting any selection. Saved choices and launch arguments are ignored.
