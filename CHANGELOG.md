# Changelog

All notable changes to **Aefos AI** are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and
this project aims to follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).
Dates are in `YYYY-MM-DD`.

## [Unreleased]

### Fixed

- `RunBuild` no longer freezes the IDE or chat: `msbuild` runs on a background thread (`TMCPBuildJob`), `GetBuildStatus`/`GetCompilerErrors` wait up to 20 s without blocking the main thread (exiting on server stop or `notifications/cancelled`), `TProcessRunner` kills the full process tree on cancel/timeout via a Job Object, and `CleanProject`/`RunProject`/`RunWithoutDebugger` refuse with `build-in-progress` during an active build.
- `SaveAllFiles` and `SaveActiveFile` now treat forms modified in the Form Designer (`IOTAFormEditor`) as modified, flushing `.dfm`/`.fmx` changes to disk before `RunBuild`.
- `OpenFormDesigner` now reopens a closed form belonging to the active project instead of returning `form-not-found`.
- Pure line insertions in the editor change-review (`PureInsertionAddedRange`) no longer show red or repeat unchanged anchor lines in green, painting only the newly added lines.
- With two projects open, a tool that received a bare unit name could edit the form of the other project. The active project now decides, a full path matches only that file, and an undecided name is refused as `ambiguous-unit` with the candidate paths.
- `RunBuild` on a C++ project did not link: the compiler now receives the C++ paths the IDE keeps (Win32, Win64 and Win64x). Delphi builds are unchanged.
- `InsertMethod` in C++ shows both the `.h` and the `.cpp` for review, and keeps the line endings of the file.
- `RenameUnit` and the skill say to run `RunBuild` with mode `build` after a rename: `make` can miss a broken `#include`.
- New Delphi projects: the main form is `frmMain: TfrmMain` in the form file, the unit and the project, so the designer no longer renames it.

### Added

- C++Builder phase 4b (`Aefos.Tools.Project.PickProjectMainFile`, `Aefos.MCP.SourceLanguage.TryParseLanguageName`, `Aefos.MCP.Tools.Scaffold`, `Aefos.MCP.OTA.Lang.Contracts.IProjectCreator`, `Aefos.MCP.OTA.Lang.Pascal.ProjectCreator`, `Aefos.MCP.OTA.Lang.Cpp.ProjectCreator`, `Aefos.MCP.OTA.Lang.Registry`, `Aefos.MCP.Tools.Units`, `Aefos.MCP.Manual`): `CreateProjectVCL`, `CreateProjectFMX`, and `CreateProjectConsole` accept optional `Language: "cpp"` (scaffolding `.cbproj` from `cpp-vcl`/`cpp-fmx`/`cpp-console` templates via `TProjectOps.ScaffoldFolder` and opening `main_file`, while `CreateProjectPackage`/`CreateProjectLibrary`/`CreateProjectDUnitX` return `cpp-not-supported-yet`); `PickProjectMainFile` ranks `.cbproj` alongside `.dproj`; `ListProjectTemplates` reports `language` (`"delphi"` default | `"cpp"`).
- C++Builder phase 4a (`Aefos.MCP.SourceLanguage`, `Aefos.MCP.UnitGenerators`, `Aefos.MCP.OTA.ReviewedReplace`, `Aefos.MCP.OTA.Lang.*`, `Aefos.MCP.OTA.UnitCreatePolicy`, `Aefos.MCP.OTA.StructuralWritePolicy`, `ProjectLifecycleService`, `StructuralWriteService`, `ProjectReadService`): unit lifecycle tools follow the active project's language and framework (`GetActiveProject` returns `language` and `framework`; `GetProjectType` composes `"VCL Application"` / `"FMX Application"` / `"Console"` / `"Library"` / `"Package"`; `CreateNewUnit` creates `.cpp` + `.h` + `.dfm`/`.fmx` in `.cbproj` and honors FMX in Delphi projects; `AddUnit` accepts `.cpp`/`.h`/`.pas` with `cpp-needs-cbproj` and `unsupported-extension` guards; `RenameUnit`/`MoveUnitToFolder`/`DeleteUnit` operate all-or-nothing on `.cpp` + `.h`/`.hpp` + `.dfm`/`.fmx` with `#include`/guard/`#pragma resource` rewrites; `AddUnitToProject`/`RemoveUnitFromProject` support `.cpp`; `IEventHandlerWriter` and `Aefos.MCP.OTA.ReviewedReplace` deduplicate phase 3 strategies).
- C++Builder phase 3 (`Aefos.MCP.Cpp.Lexer`, `Aefos.MCP.Cpp.Classes`, `Aefos.MCP.Cpp.Includes`, `Aefos.MCP.Cpp.Methods`, `Aefos.MCP.OTA.Lang.*`, `Aefos.MCP.OTA.PairedWrite`, `CodeInsightWriteService`, `UsesWriteService`, `CodeIntelReadService`): support C++ `.h`/`.cpp` units in `InsertMethod` (two-file review + rollback), `GetUnitUses`/`AddToUses`/`RemoveFromUses` (`#include` management with `required-include` guard), and `GetSymbolsInUnit`/`GetClassMembers`/`GetMethodBody`/`GetInheritanceChain`.
- `aefos-mcp` skill, from live use: when red and green appear, what a save approves, Undo/Redo between two reads. `GetPendingReviews` returns `auto_save`, and the server version carries the build time of the loaded package.
- `aefos-mcp` skill field guide (`Aefos.MCP.Manual.RenderSkillMarkdown`): shortened the 5 operating rules and added task recipes, pending-review semantics, C++Builder support/Delphi-only table, unsaved-project behavior, `GetReviewFeedback` guidance, and a reason-codes reference table (under 150 lines).
- Form-changes card Undo/Redo feedback (`Aefos.MCP.OTA.ReviewGate`, `Aefos.OTA.IDE.GutterReview`, `Aefos.OTA.Chat.Adapter.FormChanges`): queue `[undone]` / `[redone]` feedback lines into `GReviewFeedback` via `TReviewGate.PushReviewFeedback` / `FormatCardFeedbackLine` when `HandleAction` completes with `'done'`.
- C++Builder phase 2 (`Aefos.MCP.Cpp.Methods`, `AddEventHandler`): wire C++ form event handlers via the live designer and splice requested C++ bodies into `.cpp` through the change-review flow.
- C++Builder phase 1 foundation (`Aefos.MCP.SourceLanguage`): resolve and enumerate `.cpp`/`.h`/`.hpp` modules alongside `.pas`, and round-trip C++ form + header snapshots in the form-changes card.
- FMX form offscreen PNG capture in `TFacadeShared.TryCaptureFormPng` (used by the form-changes card and `CaptureForm`), via `Aefos.MCP.OTA.FmxFormCapture`.

### Fixed

- Chat panel survives IDE project switches without tearing down a running turn or wiping the conversation: project-root changes only re-replicate commands, provider switches mid-turn defer until the turn ends, and CLI sessions stay pinned to their starting folder while it exists (`Aefos.Chat.Core.ReResolvePlan`, `Aefos.OTA.Chat.Register`, `Aefos.OTA.Chat.Core.CommandExecutor`).
- Overlapping MCP permission requests now queue cleanly inside the chat panel instead of opening a separate window, and a pending session grant for routine actions resolves waiting requests of the same kind (`THtmlConsentPresenter`, `TAefosChatPanel`, `Aefos.MCP.ConsentView`).
- Routine IDE tools (form design, buffer edits, navigation, unit/project creation, save/close, build/run/stop, platform/config switches, Project Manager refresh) now share the `'routine'` session grant scope (`Allow routine actions for this session`), while destructive, file-overwriting, rename, package, path, and full-buffer tools still prompt individually (`Aefos.MCP.Consent`, `Aefos.MCP.ConsentView`).
- Form-changes cards now capture before/after snapshots even when a form or project is closed before the turn ends (`TAefosFormChangesAdapter`, `GOnBeforeModuleClose`).
- Replaced raw non-ASCII characters inside string literals in BOM-less `.pas` files (`OutputPanel.Assets`, `ChatPanel`, `Register`, `Aefos.MCP.Tools.VCS`) with escape sequences so they render cleanly.
- C++Builder / editor tool defects (`Aefos.MCP.BuildDiagnostics`, `Aefos.MCP.SourceLanguage`, `Aefos.MCP.OTA.ContentWritePolicy`, `Aefos.MCP.OTA.WorkspaceOpsService`, `Aefos.MCP.EditTracker`): parse code-optional C++ linker errors (stripping `ld.lld: error:` / `Error:` and reporting the `.cbproj` path instead of `.Targets`, with a failed-build log fallback), resolve explicit `.h`/`.cpp` source editors without falling back to a sibling file, match `EditUnit`/`ReplaceInEditor` anchors EOL-insensitively while preserving the buffer's EOL, report `changed: false` (`nothing-to-undo`) or `review-pending` from `UndoEditor` instead of faking success, and clarify `EditUnit`'s stale `base_hash` message when an earlier session hash is reused.
- Gutter review (`Aefos.MCP.ReviewText`, `Aefos.OTA.IDE.GutterReview`, `TReviewGate`): agent-facing reads and `base_hash` checks now see the accepted text without pending red blocks, write tools accept or re-anchor pending unit reviews safely without deleting unverified lines, C++ modules resolve the matching `.cpp`/`.h` source editor, empty-body routine stubs (`HasEmptyRoutineBody`) are stripped to green-only immediately so IDE save never sweeps them, and edits over a pending green block accept that change first instead of nesting.
- `SetComponentProperty` / `SetFormProperty`: resolve `TComponent`-descendant `tkClass` properties (e.g. `FocusControl`, `DataSource`, `PopupMenu`, `Images`, `Action`, `ActiveControl`) by component name (or `''`/`'nil'` to clear) with explicit `component-not-found` and `incompatible-component` reasons.

### Security

**Components Suite: any web page could call the MCP server inside an ERP.** The
HTTP transport answered `Access-Control-Allow-Origin: *` and never looked at
`Origin`, so a page open in the user's browser could reach the tools on
localhost. A request carrying an `Origin` that is not listed in the new
`TAefosMCPServer.AllowedOrigins` now gets `403` before authentication and before
any tool runs. The list is empty by default; command-line clients send no
`Origin` and need no change. **A browser-based client must now be listed.**

**Components Suite: "allow for this session" approved every connected client.**
The answer was stored per tool, and the server gave the same session id to
everybody. It is now stored per tool, authenticated principal and session, and
each client that arrives without a session id gets its own random one.

**Components Suite: one client could satisfy another client's prerequisite.** A
`mgkRequirePriorTool` guard only asked whether the tool had ever run on the server.
It now asks whether this caller ran it. `TAefosMCPToolHistoryCheck` gained an
`AContext` parameter for that, so code that passes its own function must add it.
The rate limit stays server-wide on purpose: a per-session limit is escaped by
dropping the session.

**Components Suite: the server no longer opens to the network without
authentication.** With a `Host` outside loopback and neither `AuthToken` nor
`OnAuthenticate`, `Start` raises `EAefosMCPInsecureBinding`. **An installation
that relied on that must set a token, or set `AllowUnauthenticatedNetwork`.**

**Components Suite: `resources/read` now asks the authorizer with
`'resource:<uri>'`; an authorizer that refuses unknown names now refuses
resources too.** Refused static or template resource reads return `-32002`
(`AEFOS_MCP_ERR_FORBIDDEN`) without calling the resource handler.

### Added

- Chat Panel: **Undo / Redo on the form-changes card** (`TAefosFormChangesAdapter`, `Aefos.Chat.Core.FormChanges`, `window.dsFormChangesResult`) restoring both `.pas` and `.dfm` with dirty-change conflict detection and inline confirmation.
- Chat Panel: **One line per MCP tool call** (`TMCPServer.SetToolCallObserver`,
  `Aefos.Chat.Core.ToolCallLine`, `window.dsToolLine`) showing live status,
  short target (mapped from each tool's real `InputSchema` parameter names),
  duration, plain-English error reason (agent vs tool), and
  expandable Sent/Returned details with zero token cost to the agent.

- Chat Panel: **Form changes card (stage 1)** (`Aefos.Chat.Core.FormChanges`,
  `Aefos.OTA.Chat.Adapter.FormChanges`, `THarnessView.SetBeforeDesignMutation`)
  capturing before/after DFM diffs and VCL form screenshots per chat turn with
  interactive Before/After divider, change list, and collapsible `.dfm` lines.

- Components Suite: **Usage metrics & Prometheus endpoint** (`Aefos.Comp.MCP.Metrics`,
  `TAefosMCPMetrics`, `TAefosMCPServer.MetricsEnabled`/`Metrics`/`MetricsPath`/`MetricsToken`)
  with bounded-memory counters, duration histogram, Bearer-protected `/metrics` (`0.0.4`),
  and `Test44_UsageMetrics`.

- Components Suite: **Per-tool result cache** (`CacheTtlSeconds`, fluent `.Cache`,
  `[MCPCache]`, `IAefosMCPToolCache`, `ToolCacheMaxEntries`, `ClearToolCache`,
  `InvalidateToolCache`) with canonical argument keys, principal isolation,
  post-authorization lookup, `Test43_ToolResultCache`, and attribute tests.

- Components Suite: **`TAefosMCPClient`** (`Aefos.Comp.MCP.Client`, registered on
  the `Aefos AI` palette) for consuming external MCP `2025-06-18` servers over
  Streamable HTTP (`mctHttp`, JSON + SSE) and `stdio` (`mctStdio`), with
  `Test42_McpClientHttp` and `components/tests/client/AefosClientStdioTests.dpr`.

- Components Suite: **MCP Apps (`io.modelcontextprotocol/ui`) support** across
  `Types`, `ToolSet`, `Fluent`, `Resources`, `Engine`, `Server`, and optional
  `MCPUiAttribute`: `ui://` validation, `UiVisibility`, resource `_meta.ui`
  (CSP, permissions, domain, `prefersBorder`), `Test41_McpApps`, and `MCP-Apps` demo.

- Components Suite (Delphi IDE): **File > New > Other > Aefos AI > MCP Server Project**
  wizard (`Aefos.Comp.Wizard`, `Aefos.Comp.Wizard.Dialog`, `Aefos.Comp.Wizard.Generator`)
  for Console, Windows Service, ISAPI, and DataModule MCP projects (Fluent or Attributes)
  with `DCC_UnitSearchPath` setup and tests (`components/tests/wizard/`).

- Components Suite: **Optional Delphi-only attribute-based tool registration**
  (`components/source/optional/Aefos.Comp.MCP.Attributes.pas`, kept out of `.dpk`
  packages) via `TAefosMCPAttributeTools.Register` and `EAefosMCPAttributeError`,
  filling `TAefosMCPToolSet` with all-or-nothing validation, typed marshalling,
  override resolution, and lifetime tracking; added tests
  (`components/tests/attributes/`), demo (`components/demos/MCP-Attributes/`), and docs.
- Components Suite: **IIS / Apache WebBroker hosting (`mtkHosted`) and socket-free HTTP
  dispatch**. Extracted the MCP HTTP protocol rules into `Aefos.Comp.MCP.Http.Dispatch`
  (`TAefosMCPHttpDispatcher`, `IAefosMCPHttpRequestProcessor`, `TAefosMCPHttpRequest`,
  `TAefosMCPHttpResponse`, `AefosMCPHttpApplyHeader`, `AefosMCPHttpStatusText`) reused by
  `TAefosMCPHttpTransport` with byte-for-byte identical socket responses. Added
  `mtkHosted`, `ProcessHttpRequest`, and `HandlesHttpPath` to `TAefosMCPServer`; added
  the Delphi-only optional packages `Aefos.Components.WebBroker.dpk` and
  `dclAefosComponentsWebBroker.dpk` with `TAefosMCPWebBrokerDispatcher` (`IWebDispatch`);
  added ISAPI, Apache 2.4, and standalone WebBroker demos under
  `components/demos/MCP-WebBroker/`, `Test39_HttpDispatch`, and
  `components/tests/webbroker/AefosWebBrokerTests.dpr`. Added
  `Aefos.Comp.MCP.WebBroker.Isapi` (kept out of packages for ISAPI projects to
  include in `uses`) for `Transfer-Encoding: chunked` support on IIS up to the
  16 MB body limit; Apache returns `411` to chunked requests.
- Components Suite: **HTTPS (TLS 1.2) support for the embedded MCP HTTP server
  via Windows Schannel**. Added `Aefos.Comp.MCP.Tls` (`IAefosMCPTlsSession`,
  `IAefosMCPTlsProvider`, `TAefosMCPTlsStoreLocation`) and
  `Aefos.Comp.MCP.Tls.Schannel` (`TAefosMCPSchannelTlsProvider` with
  `CreateFromPfx` and `CreateFromStore` using raw `secur32.dll` / `crypt32.dll`
  imports for Delphi 10..13 and FPC 3.2.2 Win32/Win64). `TAefosMCPHttpTransport`
  adds `SetTlsProvider` with worker-thread handshakes and a unified
  `TAefosMCPConnIO` reader/writer; `TAefosMCPServer` adds published `Tls`
  (`TAefosMCPTlsSettings`), public `TlsProvider`, and `https://` URLs in
  `GetEndpointUrl` when `Tls.Enabled = True` while keeping `Tls.Enabled = False`
  byte-for-byte unchanged.
- Components Suite: **OAuth 2.1 resource-server support in the embedded MCP server**
  (protocol `2026-07-28`, RFC 9728, RFC 8707). `Aefos.Comp.MCP.Types` adds
  `TAefosMCPTokenClaims`, `IAefosMCPTokenValidator`, `IAefosMCPHttpAuthenticator`,
  `IAefosMCPResourceMetadataProvider`, `TAefosMCPValidateTokenEvent`,
  `TAefosMCPUnixTimeFunc`, and `AefosMCPCanonicalResourceUri`; `TAefosMCPServer`
  adds `OAuth` (`TAefosMCPOAuthSettings`), `TokenValidator`, `OnValidateToken`,
  `UnixTimeProvider`, `ReloadOAuth`, Protected Resource Metadata serving, and
  HTTP `401`/`403` `WWW-Authenticate` challenges while keeping `stdio` and
  `OAuth.Enabled = False` behaviour unchanged; optional Delphi-only unit
  `components/source/optional/Aefos.Comp.MCP.OAuth.Jose.pas` adds
  `TAefosMCPJoseTokenValidator` (`CreateHmac` / `CreateJwks`).
- Components Suite: **per-user scopes in the embedded MCP server**.
  `Aefos.Comp.MCP.Types` adds `TAefosMCPRequestContext.Scopes`,
  `AefosMCPScopesSatisfied`, `IAefosMCPAuthenticatorEx`, `IAefosMCPScoped`, and
  `IAefosMCPToolContextScopes` (implemented by `TAefosMCPToolContext`);
  `TAefosMCPToolItem`, `TAefosMCPPromptItem`, `TAefosMCPResourceItem`, and
  their adapters add `RequiredScopes` and `IAefosMCPScoped`, with fluent
  `.Scopes(...)` on `IAefosMCPToolBuilder` and `IAefosMCPPromptBuilder`;
  `TAefosMCPEngine` filters `tools/list`, `prompts/list`, `resources/list`,
  and `resources/templates/list` by caller scopes, treats unauthorized items as
  unknown/not found before argument validation (recording `'Insufficient scope'`
  in `tools/call` audit), and forces modern `cacheScope` to `"private"` when
  any scoped item is registered; `TAefosMCPServer` adds `Users`
  (`TAefosMCPUserCollection` / `TAefosMCPUserItem`), `ReloadUsers` (thread-safe
  user snapshot), `OnResolveScopes`, user validation (rejecting empty,
  duplicate, or reserved names/tokens), and `IAefosMCPAuthenticatorEx` on its
  bridge, propagated by both HTTP and stdio transports.
- Components Suite: **MCP 2026-07-28 protocol support** alongside `2025-06-18`
  legacy behavior. `Aefos.Comp.MCP.Types` adds `AEFOS_MCP_PROTOCOL_VERSION_2026`,
  `-32010` (`AEFOS_MCP_ERR_ACCESS_DENIED`), `-32020`, `-32021`, `-32022`, and
  `Transport` / `ProtocolVersionHeader` on `TAefosMCPRequestContext`;
  `TAefosMCPEngine` adds `server/discover`, `ProcessFrameStatus`, `_meta`
  version/capability validation, `resultType`/`ttlMs`/`cacheScope`/`serverInfo`
  envelopes, `-32010`/`-32602` modern error mapping, and `ping` removal for
  modern requests; `TAefosMCPServer` adds `Instructions`, `CacheTtlMs`, and
  `CachePublic`; `TAefosMCPHttpTransport` parses `MCP-Protocol-Version`,
  omits `Mcp-Session-Id` on modern requests, and maps modern error statuses
  (`400`/`404`/`202`/`200`).
- Components Suite: **MCP resource templates, binary resources, and file
  resources** (MCP 2025-06-18, RFC 6570 level 1). `Aefos.Comp.MCP.Types` adds
  `TAefosMCPResourceResult` (`SetText`, `SetBytes`, `SetBase64`),
  `IAefosMCPResourceEx`, `IAefosMCPResourceTemplate`, `AefosMCPIsValidUtf8`,
  `AefosMCPValidateUriTemplate`, and `AefosMCPMatchUriTemplate`;
  `TAefosMCPEngine` and `TAefosMCPServer` add `RegisterResourceTemplate` /
  `UnregisterResourceTemplate`, `resources/templates/list`, `title`/`size` in
  `resources/list`, binary `blob` content, and template matching in
  `resources/read`; `TAefosMCPResourceSet` adds `Title`, `FileName` (relative to
  the executable, `fmShareDenyNone`, UTF-8/BOM detection, extension MIME table),
  `MaxFileBytes`, and `OnReadContent`.

- Components Suite: **MCP prompts** (`prompts/list`, `prompts/get`, MCP
  2025-06-18). `Aefos.Comp.MCP.Types` adds `TAefosMCPPromptRole`,
  `TAefosMCPPromptMessage`, `TAefosMCPPromptResult` (`AddText`, `AddUserText`,
  `AddAssistantText`, `AddImage`, `AddEmbeddedText`, `AddResourceLink`),
  `TAefosMCPPromptArgument`, and `IAefosMCPPrompt`; `TAefosMCPEngine` and
  `TAefosMCPServer` add `RegisterPrompt` / `UnregisterPrompt`, announce
  `capabilities.prompts` in `initialize`, validate string arguments and
  required fields, and check `AuthorizeTool('prompt:' + name, ...)`;
  `Aefos.Comp.MCP.Prompts` adds `TAefosMCPPromptSet` with single-pass
  `{{arg}}` template expansion, main-thread `OnGet` marshaling, streaming, and
  fluent `IAefosMCPPromptBuilder` registration.
- Components Suite: **rich parameter and output schemas** (JSON Schema / MCP
  2025-06-18). `TAefosMCPParamItem` adds `ItemType`, `EnumValues`, `Properties`,
  and `BuildSchema`; `Aefos.Comp.MCP.Fluent` adds `.Enum(...)`, `.ArrayOf(...)`,
  `.Field(...)`, and `.EndObject`; and `TAefosMCPEngine` validates nested
  objects, array `items`, and `enum` constraints recursively with full paths
  for both arguments and `structuredContent` (depth limit 32).
- Components Suite: **rich tool results and tool metadata** (MCP 2025-06-18).
  `TAefosMCPToolResult` now supports multiple content items (`AddText`,
  `AddImage`, `AddAudio`, `AddResourceLink`, `AddEmbeddedText`,
  `AddEmbeddedBlob`, `Audio`, `AefosMCPBytesToBase64`) and structured output
  (`Structured`, `TAefosMCPJson.Build...DoneStructured`, `structuredContent`).
  `IAefosMCPToolMetadata`, `TAefosMCPToolItem`, and `Aefos.Comp.MCP.Fluent`
  add `Title`, `OutputParams`/`.Output(...)`, `Idempotent`, `OpenWorld`, and
  explicit `RiskDeclared` tracking; `tools/list` emits `title`, `outputSchema`,
  and `annotations`, and `tools/call` validates non-error structured output
  against `outputSchema`.
- Components Suite: **stdio transport**. With `TransportKind = mtkStdio` the AI
  client launches the program and talks through stdin/stdout: no port, no
  firewall. Stray `WriteLn` output goes to stderr instead of breaking the
  protocol, and `InstallClientConfig` writes the command entry. A configured
  `AuthToken` must come from the client in `AEFOS_MCP_TOKEN`.
- Components Suite: `IAefosMCPToolContext.GetPrincipal` and `GetSessionId`, and
  `TAefosMCPAuditEntry.Principal`. The name returned by `OnAuthenticate` used to be
  discarded, so a tool could not tell who was calling. Code that implements
  `IAefosMCPToolContext` itself must add the two methods.

### Fixed

- **MCP consent ("Allow for this session")**: grouped session grants by kind in
  `Aefos.MCP.Consent` (`'form-design'` for live Form Designer tools and
  `'code-edit'` for buffer-only code edits) while keeping file-destructive
  tools (`OverwriteFile`, `DeleteUnit`, `SetDFMContent`, renames, etc.) keyed
  by exact tool name; wired a single shared `TMCPConsentRegistry` across all
  registrars in `Aefos.OTA.Chat.Register._BuildInspectorMcpServer`; added
  distinct `'session'` vs `'session-remembered'` audit tokens; and updated
  `TAefosConsentModel.ForTool` / the chat consent card to label the session
  button with the covered kind (`Allow form design for this session` /
  `Allow code edits for this session`).

- Components Suite: **chunked request bodies (`Transfer-Encoding: chunked`, RFC 9112 §7.1)
  in the embedded MCP HTTP server**. Added `TAefosMCPChunkedDecoder` and `408`/`501`
  status texts in `Aefos.Comp.MCP.Http.Dispatch`; updated `TAefosMCPHttpTransport`
  (`Aefos.Comp.MCP.Transport.Http`) to decode `Transfer-Encoding: chunked`
  incrementally with a 60s body deadline (`408`), reject `Content-Length` +
  `Transfer-Encoding` (`400`), reject unsupported `Transfer-Encoding` values (`501`),
  return `413 Payload Too Large` when `Content-Length` or decoded chunked bodies
  exceed the 16 MB limit, and drain error connections cleanly before closing;
  added `Test40_ChunkedBodies` to the test suite.
- Components Suite (Lazarus): clean build of `dclAefosComponents.lpk` failed
  with a unit checksum mismatch because `Aefos.Comp.MCP.Guards` used
  `Aefos.Comp.MCP.Server` in its interface while `Server` used `Guards` in
  its implementation. Moved `TAefosMCPPermissionGuard` into
  `Aefos.Comp.MCP.Guards.Permission` (with a source-compatibility alias in
  `Aefos.Comp.MCP.Guards`) and updated `Server` to use the new unit, breaking
  the cycle.

- Components Suite (FPC): `TAefosMCPServer.Start` hard-cast its transport
  interface to the HTTP transport class, which on Free Pascal points at the
  interface table instead of the object. With `Port = 0` the reported port was
  garbage; the server now keeps the object reference.

- Components Suite: parameter `default` values were always emitted as JSON
  strings in `inputSchema` / `outputSchema`, so numeric, boolean, array, and
  object defaults were announced with the wrong JSON type. They are now parsed
  and emitted with the parameter's declared type (locale-independent).
- Components Suite: the README quick start used a unit that no longer exists and
  did not compile. It now shows the fluent registration.
- Components Suite: on Delphi 12 a number was accepted where a tool requires a
  string, because its `TJSONNumber` descends from `TJSONString`.
- Components Suite: reinstalling a Codex entry that had `env` or `http_headers` as
  a sub-table produced an invalid `config.toml`.

## [1.6.2] - 2026-12-16

### Fixed

**A machine with only Delphi 10 could not install Aefos at all, while the
installer carried the Delphi 10 plugin inside it.** `AnySupportedIdeInstalled()`
consulted Delphi 11, 12 and 13 only: the whole Delphi 10 family -- 17.0 Seattle,
18.0 Berlin, 19.0 Tokyo, 20.0 Rio, 21.0 Sydney -- had been added to the defines,
the `[Files]` payload, the `[Registry]` blocks, the version page and the
uninstaller, and never added to the one function that decides whether setup may
start. `InitializeSetup` aborted before any page appeared, telling the user no
supported RAD Studio was found. Shipped 1.6.0 has the defect and does carry the
Delphi 10 BPLs.

The five missing checks are in, each under the same `#if` guard the rest of the
file uses. The refusal message is now built from those same guards
(`ShippedVersionList()`), so it lists the versions the build actually ships and
cannot drift from the payload again -- the old text named "Delphi 11, 12 or 13"
months after Delphi 10 Seattle through 10.4 Sydney joined it. It also names the
per-user key it reads, `HKCU\Software\Embarcadero\BDS\<version>`, because a
RAD Studio installed and never once opened has no such key and earns the same
refusal for an entirely different reason.

**`EditUnit` refused to edit a unit the agent had just read.** The
read-before-edit gate keyed the unit by `LowerCase(Trim(path))` alone, so
`C:\Proj\Unit1.pas` and `c:/proj/./unit1.pas` were two different units to it.
`ReadUnit` recorded one key, `EditUnit` looked up the other, and the edit came
back `-32002` "unit was not read in this session" -- advice the agent cannot act
on, because re-reading stores the same mismatched pair and it loops. The key is
now the fully resolved path: `/` folded to `\` on Windows only (on POSIX a
backslash is a legal character IN a file name and rewriting it would corrupt the
key), then `ExpandFileName`, then case folded. The tool descriptions now also
demand an ABSOLUTE path and say why, since a relative path cannot be paired with
the absolute form the IDE knows.

**`ReadUnit` failed its own output schema whenever a read ended.** The schema
declared `next_cursor` as `"type": "string"`, and the server emits JSON `null`
there on the last page -- which is every single-page read. A client that
validates `structuredContent` rejected the result, which is the "returned an
invalid result" the agent was shown. `next_cursor` is now declared
`"type": ["string", "null"]`.

**The chat core pulled `ToolsAPI` and `Vcl` in for one boolean.**
`Aefos.OTA.Chat.Core.CommandExecutor` read a single setting from
`TAIFlowOptions`, which lives in an Options **frame** with `{$R *.dfm}` that uses
`ToolsAPI`, `Vcl.Menus` and `Vcl.Dialogs`. It now reads the same key, with the
same default, from the same `config.json`, through the pure
`TAefosFlowConfigStore` -- which is what `TAIFlowOptions` was calling anyway.
This surfaced because the OTA-free pure test suite could not compile at all.

**Aefos could not be built for Delphi 10 Seattle, Berlin or Tokyo at all.**
Three separate walls, each found by actually running those compilers, not by
reading code:

- `TFile.GetSize` does not exist before a later RTL. `Aefos.Compat.IO` looks
  like it covers this -- it declares `TFile.GetSize` -- but only in its FPC
  branch; the Delphi branch is a plain alias of the RTL type, so the gap stayed
  open. Four call sites inside `Aefos.MCP.Core` sat on it.
- `TDirectory.GetFiles` / `GetDirectories` return `TStringDynArray` on those
  three compilers; only from 10.3 Rio on is it an alias of `TArray<string>`.
  That is exactly why 10.3, 10.4 and Delphi 11 built clean and the three oldest
  did not.
- `TJSONAncestor.Format` does not exist there either. `Aefos.Compat.JsonFormat`
  was written for this and is used by ten units; `Aefos.MCP.Skills` had never
  listed it.

All three are fixed with patterns this codebase already uses elsewhere. The
terminal's slash-command scan needed a per-compiler declaration rather than the
house type, because that unit ships in the Lazarus package too, where
`Aefos.Compat.IO`'s FPC twin returns the other shape -- one declaration cannot
serve both, and the FPC side is left exactly as it compiles today.

Shipped 1.6.0 carried Delphi 10 BPLs built in September; every BPL in this
release is rebuilt from this commit, on all eight IDEs.

### Changed

**The Components Suite may now be incorporated into closed, commercial
software.** `components/` is a library, written to be dropped into an
application somebody else owns — an ERP, a point of sale, a warehouse system —
and under the plain GPL that incorporation would have pulled the whole host
application into the GPL, which made the suite useless for the one job it exists
to do. `ADDITIONAL-PERMISSIONS.md` now carries a third GPLv3 §7 additional
permission (**section 3, Components Runtime Incorporation Exception**) granting
exactly that: incorporate the units statically or dynamically, in source or
compiled, modify them with **no obligation to publish the modification or
contribute it back**, and convey the resulting product under proprietary and
commercial terms.

The exception names the files it covers, which includes the two
`source/compat/Aefos.Compat.Json*.pas` units the runtime package compiles in and
cannot build without. Nothing else in Aefos is covered: the IDE plugin, chat,
terminal, installer and licence client stay under the plain GPL.

The permission is conditional on the product you ship not being an
**Aefos-Class Product** — a chat, terminal, AI assistant, MCP server sold as
developer tooling, or an IDE plugin doing any of those. Building one of those
with this code is **still allowed**, under your own name included, but then the
plain GPL applies: the complete source goes out open, with attribution.
Competing with Aefos is permitted; competing with it behind closed source, on
Aefos's own code, is what the condition declines to fund.

**Attribution is now stated (section 4).** Under GPLv3 §7(b): keep the notices
in the files, and name Aefos AI wherever your product already lists the
third-party software it uses. No splash screen, no badge in the interface, no
mention in marketing. For a GPL fork or an Aefos-Class Product the credit must
be visible to its users and say where the original source is.

`components/README.md` and `components/docs/MANUAL.md` said nothing at all about
licensing while inviting developers to embed the suite in their ERP — a promise
the licence did not keep. Both now carry the terms.

## [1.6.0] - 2026-09-05

### Added

**A second doorway to the IDE's MCP server, for machines where the named pipe is
not an option.** Some corporate images block or restrict named pipes, and on
those the agent could see the IDE's tools listed and never reach them. Aefos now
also publishes its MCP server over a **loopback HTTP listener on 127.0.0.1** —
no relay executable, no bridge script, nothing off-box — and the local CLI
connects straight to it. The named pipe stays the default and is untouched; the
same server answers either door.

The port is bound to `127.0.0.1` only. Eight connections are served
concurrently, each on its own thread, so one idle client can no longer hold
every other request behind it; a ninth is refused rather than queued.

**Two diagnostics, both off unless you switch them on.** `AEFOS_HTTP_TRACE=1`
writes every step of a request — accept, read, dispatch, reply — with
microsecond timings, and `AEFOS_GATEWAY_TRACE=1` writes the PID of every addon
MCP server Aefos starts, the same number Task Manager shows.

### Fixed

**Chat sessions were never saved on Delphi 10 Seattle and 10.1 Berlin.** The
upsert reached SQLite malformed through the older FireDAC, so every session
vanished with the IDE. History is kept again on those versions.

**An installed MCP addon was started twice per question.** Aefos already
re-exposes installed addon servers to every agent, and the configuration handed
to the CLI listed them as well, so each turn started a second copy of every
addon server — two `AefosDesktopMcp.exe`, two analyzer servers — and the agent
saw the same tools twice, under two names. One server per addon now starts once
per IDE session and is reused by every turn. `AEFOS_CLI_ADDON_MCP=1` restores
the previous behaviour.

**The IDE could be held open at shutdown by the new transport.** Shutting down
now closes live connections first and waits with a five-second ceiling rather
than forever.

**A failed connection no longer costs the whole transport.** An error while
accepting could end the accept loop for the rest of the session, and every
request after it would wait with nothing in any log.

**The provisioning bridge script embedded in the plugin could ship out of date**
with the one in the repository. It is now compiled from source on every build.

## [1.5.2] - 2026-09-03

### Fixed

**With a project open, every Chat message failed instantly.** The turn never
reached the CLI — it died in the spawn with
`CreateProcess failed for "…\claude.exe" (last error: 206)`. Closing the project
made the same question work, which made the bug look like it was about the
project and not about the message.

Error 206 is `ERROR_FILENAME_EXCED_RANGE`, and despite the name it is not a path
problem: `CreateProcess` returns it when the command line passes 32767
characters. The prompt was the last token of that command line, and the prompt
carries the rendered project context — whose active-unit body alone is capped at
32 KB (`ProjectContextBuilder.ACTIVE_UNIT_MAX_BYTES`). That cap is already one
byte past what a command line can hold, before the executable, the flags and the
quoting are added. Hence the exact correlation: with no project open the context
degrades to a single short line and the same prompt fits.

The prompt now travels on **stdin** for Claude Code, which reads it there and
which the dispatcher has always opened a pipe for (it just closed it empty). A
dedicated writer thread feeds it, so a payload larger than the pipe buffer cannot
deadlock against a child that writes output before draining its input. Off the
command line, the 32 KB limit no longer applies at all.

**GitHub Copilot was hit by the same 206, and is fixed the same way.** The CLI
documents its own second channel — with an empty stdin and no `-p` it answers
*"No prompt provided. Run in an interactive terminal or provide a prompt with -p
or via standard in."* — and it was measured live, in the exact shape the driver
builds (`copilot --session-id=<uuid> --allow-all-tools -s`, prompt piped in):
it answers and exits 0. The trailing `-p` left the driver's arguments in the same
breath, because a flag whose value never arrives swallows whatever follows it.

Each driver declares its own answer (`IExecutorProfile.PromptViaStdin`), because
where a CLI accepts its prompt is that CLI's dialect: Codex, Gemini and the local
agent CLI keep the command line, unchanged, until their stdin form can be
verified against a real binary. For those, an over-long command line is now
refused up front with a message that says what actually happened, instead of
surfacing as a bare `last error: 206`.

## [1.5.1] - 2026-08-10

**Two things the addon store and the MCP list disagreed about.** Both were found
on a machine running Delphi 10 Seattle and Delphi 13 side by side, one day after
1.5.0 reached it.

### Fixed

**On Seattle and Berlin, an installed MCP addon was invisible — and the agent
could not reach it.** The Desktop MCP was missing from `/MCP` on Delphi 10 while
the same user profile's Delphi 13 listed it, reading the very same file.

The cause is in the old RTL: on **10 Seattle (17.0)** and **10.1 Berlin (18.0)**,
`TFile.ReadAllText(path, TEncoding.UTF8)` discards the first three bytes of a
file that carries no BOM — it charges the preamble whether or not the file paid
it. **10.2 Tokyo (19.0)** and up return the file whole (measured on all six).
The addon aggregate is written UTF-8 *without* a BOM on purpose, so on those two
IDEs it arrived with its opening brace gone, failed to parse, and degraded to
"no servers" — in the modal **and** in the `.mcp.json` handed to the CLI, which
is how the agent lost the addon's tools there.

It now reads the bytes and strips a BOM only when one is present — the method
the in-IDE gateway already used, which is why the tools inside the IDE kept
working while the config leg went silent.

**The store said "Update" on a current addon, forever.** The installer seeds the
Desktop MCP offline from a copy this repository builds, and the catalogue decided
the button by comparing sha256 with the gallery. Two honest builds of the same
version have two different sha256, so every freshly installed machine was told
to update an addon that was already the newest release.

The button now answers the question a user actually reads in it — *is there a
newer release?* — by version. `aefos update <slug>` still compares sha256, so a
re-published bundle can be pulled deliberately; only the catalogue stops calling
a rebuild an upgrade.

## [1.5.0] - 2026-08-10

**Every RAD Studio from Delphi 10 Seattle up, and an addon store inside the IDE.**
The installer now carries eight payloads (17.0 Seattle through 37.0), each built
against its own compiler, and the chat grew an `/addons` window that browses and
installs bundles without leaving the IDE.

### Added

**Delphi 10 Seattle, 10.1 Berlin, 10.2 Tokyo, 10.3 Rio and 10.4 Sydney (BDS 17.0
to 21.0).** Reaching back a decade cost less than it looks: nothing in the RTL
Aefos uses is newer than XE8, the WebView2 layer is our own COM import rather
than `Vcl.Edge`, and the source has been free of inline `var` by house rule. What
did have to change was measured, never guessed — static SQLite is now detected in
the project instead of assumed from the version, an IDE with no C++ personality is
named as such instead of failing on a missing `stdint.h`, DFM character escapes
are written in decimal (Seattle rejects hex), and the BPL staging hook moved to
`_PostCompileTargets`, inside the `Base` group, where an old IDE's own build
engine still reads it.

Installed and run on a Delphi 10 Seattle machine, not merely compiled for it.

**The addon store, in the chat.** `/addons` opens a window that lists what an
Aefos store offers, installs a bundle, and updates one already installed —
including an MCP addon whose server is running at that moment. There is one
official store nobody can move, and the user's own stores beside it: add one by
picking a folder, and a folder that *is* an addon is read as a store of one. A
Format tab documents the bundle format where the addons are, and an installed
addon's tools reach every executor, namespaced `<slug>__<tool>`.

`/install` and `/store` still answer, but the command the picker offers is
`/addons` — the word the product already uses for the store, for the contract and
for `~/.aefos/addons`.

**One bundle format: `addon.json` v1.** A bundle may carry several commands and
several skills. The four foreign-plugin readers are gone: reading someone else's
format made Aefos responsible for four moving contracts it does not own.

### Fixed

**Two RAD Studios were answering for each other's packages.** Every BPL carried
the same file name on every version, so whichever install came first on `PATH`
served them all — a Seattle IDE could load Sydney's Core and die as an access
violation with no visible parent. Each BPL now carries the IDE's own suffix
(`Aefos.MCP.Core230.bpl` … `370`), each IDE's search path points at its own
folder, and an unsuffixed BPL is refused from inside the IDE too, where no build
script can reach. The suffix is gated on `VERxxx`, because `CompilerVersion` is
not declared inside a `.dpk` and an `{$IF}` on it is silently always true.

**A link in a chat message navigated the chat away**, taking the transcript with
it. A link now opens the file.

**The store window opened blank, or not at all.** It is shown modeless — a
WebView2 control never completes its initialization under `ShowModal` — and it
receives its own user-data folder and its configuration before anything can
allocate its handle.

**Installing from a folder store copied the bundle** instead of registering it,
so a change at the source never reached the install.

**The addon manager (`aefos.exe`) did not build below Delphi 12.** Two
structurally identical `reference to procedure` declarations are two different
types, which Athens forgives and Delphi 11 does not; the addon stack now declares
one log type and aliases it everywhere else.

**A published Python tool installed where the loader did not look.**

## [1.4.0] - 2026-08-05

**Delphi 13's 64-bit IDE is supported.** Aefos now installs into the 64-bit IDE
as well as the classic 32-bit one, with its own set of packages.

### Added

**Delphi 13 (BDS 37.0), 64-bit IDE.** Delphi 13 ships two IDE executables, and a
design-time package is loaded into the IDE *process* — so a 32-bit package is
invisible to the 64-bit IDE and always was. The installer now carries a second set
of packages built for Win64, installs them into `Bpl\Win64`, and registers them
under the `Known Packages x64` key the 64-bit IDE reads. Confirmed running: chat
panel, WebView2 rendering and the MCP server, all inside the 64-bit process.

Nothing changes for the 32-bit IDE, and the two sets coexist: different files,
different folders, different registry keys.

### Fixed

**The 64-bit build reported version 1.0.0.** Delphi writes a default version block
for every new platform configuration, and the version bump deliberately skipped
untagged blocks — correct while only the 32-bit build shipped, wrong the day the
64-bit one did. The 64-bit blocks now carry the same keys as the 32-bit build.

## [1.3.0] - 2026-08-05

**Delphi 11 Alexandria is supported.** The installer now carries a BDS 22.0
payload beside 23.0 and 37.0, built and proven in a Delphi 11 VM from this
repository.

### Added

**Delphi 11 Alexandria (BDS 22.0)**, with one feature withheld: **inline
completion (ghost text) needs Delphi 12 or newer.** It is built on
`ToolsAPI.Editor.INTACodeEditorEvents.PaintLine`, and that unit does not exist
before Athens. Everything else — Chat, Terminal, the MCP server, the agent
tools — is present.

### Fixed

**The build scripts did not parse under Windows PowerShell 5.1**, which is what a
stock Windows has. `build-packages.ps1` used `&&` in argument position, which 5.1
rejects at parse time: sixteen errors, nothing runs. Nine scripts also carried
non-ASCII characters with no BOM, and 5.1 reads a BOM-less `.ps1` as CP1252 — so
the third byte of a UTF-8 em dash became a typographic quote, which 5.1 accepts as
a string delimiter, closing the string mid-sentence and turning the rest of the
words into code. Anyone who cloned this repository without PowerShell 7 could not
build it.

**String literals over 255 characters** stopped the compiler on Delphi 11 and
anything older (`E2056`). There were 108, 107 of them in the generated assets, up
to 900 characters each; all are re-chunked to 250, with the payload verified
byte-identical.

**The libvterm objects would not link on Delphi 11.** Its `bcc32c` reaches the
standard streams through the C runtime `FILE` table rather than the helper the
unit already stubs; an empty table satisfies the linker and is never read, since
every stdio call here is stubbed.

**The CLI build scripts gave up on a machine with only Delphi 11**, looking for
37.0 then 23.0 and stopping. They now fall through to 22.0.

**The Lazarus installer shipped a README** into the user's Lazarus folder along
with the 64-bit runtime DLLs. It ships only the DLLs now.

## [1.2.0] - 2026-08-05

**Aefos AI is free software.** The source is published, the licence gate is gone,
and every feature ships enabled. **Delphi 12 Athens (BDS 23.0)** and **Delphi 13
(BDS 37.0)**; the installer detects what you have and lets you pick.

### Changed

**The installer no longer bundles an AI CLI.** 1.1.0 shipped Codex and Gemini
beside the agent so a fresh install was productive immediately. With the source
public that trade stopped being worth it: redistributing third-party binaries
adds licence surface and ships versions that go stale between releases, and the
installer drops from 109 MB to about 5 MB. Aefos is, and is documented as,
**bring your own CLI** — install the one you already use and point Aefos at it,
or leave the path empty and let it be found on PATH.

Nothing is taken away from anyone: the bundled binaries were installed with
`uninsneveruninstall`, so a 1.1.0 user keeps the copy already in
`%APPDATA%\Aefos\bin`. New installs simply do not get one.

### Removed

**The licence gate is gone.** There is no key, no activation, no trial and no
editions: every feature ships enabled, including the Terminal, the MCP server
and the agent tools.

With the source public, the gate had stopped being a lock and become a liability:
under the GPL any fork could remove it in five minutes, while the client kept
registering a machine fingerprint in the maintainer's own database — which
would have meant every build by every stranger phoning home to it.

So the whole feature was removed rather than disabled: the `Aefos.License` package
and its four units, the activation dialog, the menu items, the trial badge, the
"(Pro)" tags, and all 44 call sites across both the RAD Studio and Lazarus
editions. The installer now ships 10 runtime packages instead of 11.

The licence code remains in this repository's HISTORY, in the commit that first
published the source. That is a fact of git, not an oversight.

### Licence

**Aefos AI became free software on 2026-08-05.** The software is now licensed
under the **GNU General Public License version 3**, with two additional
permissions granted under GPLv3 section 7 (`ADDITIONAL-PERMISSIONS.md`):

- the code Aefos generates for you is **yours**, under any licence you choose,
  including a proprietary one — using Aefos places no obligation on what you
  build with it;
- linking with the Embarcadero RAD Studio libraries is expressly permitted,
  without which a design-time package could not be distributed at all.

Until this date the software was proprietary, governed by an EULA. That agreement
is kept in the repository as `EULA-historical.md` — the record of what the licence
used to be, not a document that still governs the software.

Releases continue to be published from this repository.

### Fixed

Publication left references behind, and they are corrected here: the chat package
listed two test units under a directory that is not published, so a DEBUG build
could not resolve them; the Lazarus register still declared a License menu and
described it in four comments; the third-party notices pointed at vendor
directories for components that ship embedded in a `.pas`; and `CONTRIBUTING.md`
still told visitors the source was private, on the page GitHub links from every
new issue and pull request.

The READMEs advertised Delphi 11 support, which had never been built. They now say
12 and 13, which this release ships and was built from this tree.


## [1.1.0] - 2026-07-15

**Aefos AI now works out of the box.** This release bundles a ready-to-use AI CLI right in the installer, so a fresh install is productive immediately — no separate CLI download, no PATH setup. **Delphi 12 Athens (BDS 23.0)** and **Delphi 13 (BDS 37.0)**; the installer detects your installed versions and lets you pick.

**New — a ready-to-use AI CLI is bundled**
- The installer ships **Codex** (and **Gemini**) beside the Aefos agent, installed to your user profile. After setup, open Tools → Options → Aefos → AI Chat and Codex is already selected and working — the executor path can stay empty; Aefos finds the bundled binary.
- The binaries are refreshed to the current upstream version at each Aefos release (evergreen), not frozen — you always get a recent build, and updating your own CLI keeps working exactly as before.
- Prefer your own install? A CLI you already have on PATH still takes precedence over the bundled one, so nothing changes for existing setups.

**How the CLIs are provided**
- **Codex** and **Gemini** are bundled (both Apache-2.0). Gemini has no official Windows binary, so Aefos compiles a standalone one from the published package.
- **GitHub Copilot** can be **downloaded during setup** — an optional checkbox fetches its official release directly, with an integrated progress page (Aefos never repackages it; Copilot needs its own subscription).
- **Claude Code** is user-supplied: Aefos detects it on PATH, and the one-click **Download CLI** action in Options opens the official page.

**Under the hood**
- New resolver step: a bundled CLI in your Aefos user folder resolves with zero configuration, after PATH so your own install always wins.
- The AI Chat settings (executor, model, path) are confirmed IDE-wide per user profile — editable on the Welcome page with no project open.

Carried forward from 1.0.0: the in-house clean-room WebView2 engine (Chat + MCP Tool Inspector), installed-addon MCP merge, the Reasoning Effort selector, the 17 live debugger tools, local models (Ollama), the live Form Designer tools, RULE #1 intent-guard, and the change-review gutter.

## [1.0.0] - 2026-07-15
**Aefos AI leaves beta** — the first stable release.

### Added
- **Our own WebView2 engine.** The Chat and the MCP Tool Inspector now render on an
  in-house, clean-room WebView2 integration built directly on Microsoft's public COM
  API — decoupled from any specific RTL edition, opening the path to older Delphi
  releases (and, ahead, Lazarus).
- **Installed addons show up everywhere.** `aefos install <addon>` now reaches both the
  Chat and the raw terminal: the addon's MCP servers are merged into the project
  configuration automatically, and a read-only **MCP Servers** panel lists what the
  agent can reach.
- **Reasoning Effort selector.** For CLIs that expose it, pick the reasoning effort in
  the chat footer next to the model pill; remembered per executor.
- **Download CLI link.** A subtle link under the Executor path field opens the official download page for the
  selected CLI — the plugin still bundles none and owns no credentials.

### Fixed
- Typed model labels are normalized to real model ids before reaching the CLI, and the
- Agent mode now works with CLIs that sandbox MCP tool calls: some CLIs auto-deny
  MCP calls in non-interactive turns ("user cancelled MCP tool call"); the agent
  dispatch now grants the CLI the access it needs — safety stays in the Aefos guards.
  suggested model list was re-seeded to currently valid entries.
- The Gemini / Ollama provider box in the AI Chat options no longer clips its
  bottom link.
- `aefos --version` now reports the real product version.

### Changed
- A broad internal code-quality overhaul across the entire codebase — no behavior
  change, a cleaner foundation for what comes next.


## [0.30.0-beta] - 2026-07-12
The biggest release since the plugin launched: the agent can now **drive the Delphi
debugger**, and it can run entirely on **local models** — no cloud, no key.

### Added
- **The agent debugs your code — 17 debug tools, live in the IDE.** It sets and clears
  breakpoints (conditional ones too), runs and stops the project, walks the code with
  step-over / step-into / step-out, reads the call stack and local variables, and
  evaluates expressions in the current frame — the same loop you would do by hand,
  driven from chat or the terminal. Ask it to *"find why this returns nil"* and it
  actually breaks, inspects state and tells you, instead of guessing from the source.
- **Local models (Ollama).** Pick **"Local models (Ollama)"** in the AI Flow options and
  the chat runs against your own machine. **Test CLI** pings your Ollama and fills the
  model list with the models you actually have installed. Free tier — no API key, and
  nothing leaves your computer.

### Fixed
- **The Form Designer is no longer bypassable.** `SetDFMContent` could be used to author
  UI as raw DFM text — controls that never sprout in the Designer, fields Delphi never
  declares. The tool now refuses it and steers the agent to the proper Design-mode tools,
  so a form the agent builds is a form the Designer really owns.
- **The terminal no longer freezes on Ctrl+D.** The bundled `claude` profile ran the CLI
  as the root of the terminal session; exiting it with Ctrl+D left the session alive but
  dead inside, and the terminal hung. The profile is gone — open your AI CLI inside a
  normal shell instead, where exiting it just returns you to the prompt. An existing
  profile is removed for you.
- **The chat no longer gets stuck on "working…" after switching provider**, and Stop is
  guarded so it cannot strand the composer.
- **Local models never spawn the wrong CLI** — a stale shared executor path could launch
  a foreign CLI for an Ollama run.

### Changed
- The bundled agent CLI got a leaner tool catalog, better orientation and conversation
  compaction, so long sessions stay coherent and cheaper.

> ⬇️ Free edition: <https://www.pubpascal.dev> · 💎 Subscription plans (Pro): <https://isaquepinheiro.com.br/>

## [0.29.0-beta] - 2026-07-07
### Fixed (refresh 2026-07-08 — installer assets updated in place)
- **MCP now connects on default-policy Windows.** The stdio↔pipe bridge is launched
  with `-ExecutionPolicy Bypass`; a `Restricted` policy (the Windows client default)
  used to kill it at startup, so every CLI reported "handshaking with MCP server
  failed: connection closed".
- **"Test MCP" is now truthful for Codex.** It performs a live MCP handshake through
  the same per-run wiring the chat uses, instead of probing `codex mcp list` (which
  can never see it) and always reporting "aefos not found in this project".
- **The chat header honors your saved executor on the Welcome page.** The model list
  showed the default executor's models and a picked model never took until the first
  message; the header now resolves the executor exactly like sending does.
- **Fixed an IDE crash from the Terminal "Test MCP" button** (`External exception
  C0150014`, then "Unknown Hard Error" on IDE close). The MCP host is no longer
  restarted on a no-op apply, and its shutdown can no longer deadlock against an
  in-flight tool call.
- **The Login button now shows "Logged in"** when the Codex CLI reports an
  authenticated session.
- **Codex model list refreshed to the current generation** (`gpt-5.5`, `gpt-5.4`,
  `gpt-5.4-mini`) — the backend retired the old `gpt-5-codex`/`gpt-5` slugs. An
  untouched old list migrates automatically; a customized list is never modified.
- **"Test CLI" now discovers the models your account actually supports** — for
  Codex it reads the CLI's own per-account catalog and fills the model list
  ("Connected … - N model(s) on your account"), the same way the Ollama Test
  fills the list from your local models. CLIs that publish no list keep the
  curated suggestions plus the "+" button.

> ⬇️ Free edition: <https://www.pubpascal.dev> · 💎 Subscription plans (Pro): <https://isaquepinheiro.com.br/>

### Fixed
- **Sending from the Welcome page now works.** With no project open, the chat used
  to echo your message and silently do nothing (the report behind most 0.28.0
  complaints). The agent now answers from the Welcome page and can even open or
  create the project for you.
- **A stuck "working..." never bricks the chat again.** If the completion signal is
  ever lost, the composer detects the stale state and heals itself; your typed text
  is preserved.
- **Blank assistant bubbles auto-recover.** A corrupted chat page (the cause of
  empty responses) is detected and reloaded automatically, replaying the conversation.
- **Garbled characters fixed** (`â€"` instead of `—`) in the consent dialog title,
  the audit log and the tool descriptions the agent reads.

### Added
- **Send while the agent works.** Type and press Enter mid-run: the message shows as
  a bubble at once, a "⏳ N messages queued" line tracks what's waiting, and each
  queued message dispatches automatically as its own turn when the current one
  finishes — the agent keeps the full conversation context. **Stop cancels only the
  current turn**; queued messages survive and run next. Starting a new session (or
  switching Chat↔Agent) discards the leftover queue.
- **`.pas` ↔ `.dfm` desync guard.** Bulk writes that would orphan a component (form
  declares it, code doesn't) are refused with a machine-actionable reason, steering
  the agent to the proper Design-mode tools.

### Changed
- **Faster first reaction on screenshot prompts.** The agent is instructed to start
  building immediately (project first, then component by component) instead of
  planning in silence.

## [0.28.0-beta] - 2026-07-04

### Added
- **Screenshot the form (`CaptureForm`).** The agent can capture the live form
  designer to *see* what it built.
- **Design↔Code guidance.** The agent receives advisory next-prompts that conduct it
  smoothly through the Design/Code flow.
- **`SetComponentProperty` accepts named constants.** Set a `TColor`/`TCursor` by
  name (e.g. `clSkyBlue`, `crHandPoint`), not just a raw value.

### Changed
- **Change-review gutter (the Cursor-style ✓/✗ diff).** Real unified-diff `+`/`-`
  markers; per-unit review state (opening another file no longer disturbs a review
  in progress); "Wait for my approval" is honoured (a save never silently
  auto-accepts); `InsertCodeAtCursor` and `ReplaceEditorSelection` now route through
  the same review gate; a pending change re-anchors when you edit the lines above it.
- **Smarter Save-All guard.** Aefos refuses a Save-All while a `.dfm` event still has
  no handler (no more "handler does not exist — remove the reference?" popup); the
  guard also covers Save-Active-File.
- **`AddComponent` requires a Parent** — components land where you intend, first time.

### Fixed
- Audit-remediation robustness pass: UTF-8 no longer truncated mid-character on large
  frames; the whole edit buffer is read (256 KB cap removed);
  `_RefreshModuleFromDisk` no longer clobbers an unsaved sibling buffer; the pipe
  send timeout scales to the frame size; consent prompts are interpreter-aware and
  tool descriptions are honest about what each tool does.

## [0.27.0-beta] - 2026-06-29

### Fixed
- **IDE version reported correctly.** `GetIDEVersion` no longer hard-codes "13.0";
  it reports the actual running IDE (Delphi 12 / BDS 23.0 → 12.0; Delphi 13 /
  BDS 37.0 → 13.0).
- **Terminal find-bar teardown** — fixed a use-after-free (the `pnlFind` window-proc
  subclass was never restored before the panel was freed).

### Changed
- The MCP workspace facade (an 8,200-line god-object) was decomposed into **24
  focused SOLID services** — a pure delegation shell (−86%), every step validated
  and build-clean on D12 + D13.
- New **`WithLiveSource`** harness seam: all six code-write tools flip the IDE to
  Code and edit the live buffer through one battle-tested transaction.
- The terminal dock form (4,400 lines) was decomposed into **5 focused helpers** (−26%).
- Debug breadcrumbs no longer ship in release builds; dead code removed.

## [0.26.0-beta] - 2026-06-24

### Added
- **Manage your Python tools from the IDE (Pro).** A new **Aefos PyTools** item in
  the IDE **View** menu opens a manager to **create, edit and delete** the Python
  tools the agent can use (in both Chat and Terminal) — no more hand-editing files.
  Each tool stays a folder under `%APPDATA%\Aefos\pytools` (`tool.json` + `main.py`);
  the manager writes them for you. New tools load on the next MCP session.

## [0.25.1-beta] - 2026-06-24

### Changed
- **Issue reporting is now opt-in.** A new **Issue reporting** toggle in
  **Tools → Options → Aefos → AI Flow** controls whether the agent's bug/suggestion
  dialog (`ProposeAefosIssue`) can open. **Off by default** — turn it on to send
  feedback; otherwise the agent can never pop the dialog.

## [0.25.0-beta] - 2026-06-24

### Added
- **Built-in project templates.** The agent (and the chat **New Project** picker)
  scaffolds a ready-to-build project from a template: **Console, VCL, FMX, Library,
  Package, DUnitX**. Each renders the name you choose, ships a clean `.dproj`, and
  gets a fresh project GUID so two projects from the same template never collide.
  Installed to `%APPDATA%\Aefos\templates` — drop your own folder there to add one.
- **DUnitX projects come ready to run.** A new DUnitX test project includes the
  canonical runner (console + NUnit-XML loggers, RTTI discovery) **and** a sample
  `[TestFixture]`, so it builds and runs a test out of the box.
- **Report an Aefos issue from the agent.** When it hits a genuine defect the agent
  can *propose* a bug/suggestion: an editable window opens (your text pre-filled,
  IDE/Aefos/OS versions attached) and **Send** opens a pre-filled GitHub issue for
  you to review and submit. The agent never files anything itself.

## [0.24.1-beta] - 2026-06-24

### Added
- **Auto-approve tool permissions.** A new "Tool permissions" mode in
  **Tools → Options → Aefos → AI Flow**: *Ask every time* (default), *Auto-approve
  edits, ask before destructive*, or *Auto-approve everything*. Works for both Chat
  and Terminal; auto-approvals are still recorded in the audit log.

### Changed
- **Cleaner AI Flow options page** — reorganized into clear sections (Tool
  permissions, Agent edits, IDE behavior, Diagnostics).

## [0.23.0-beta] - 2026-06-22

### Fixed
- **Black Chat panel, attacked at the root.** The Microsoft WebView2 loader
  (`WebView2Loader.dll`) is now **shipped next to the plugin** and loaded by full path,
  so it's found even when it isn't beside the IDE executable (a cause of the black panel
  on some Windows 10 machines).

### Changed
- **The installer now checks the WebView2 Runtime up front.** If it's missing, setup
  **stops with a clear message and the download link** instead of installing into a panel
  that can't render — and it tells you explicitly when the machine is **offline** (so you
  know it couldn't download or verify it). Install the Runtime, then re-run setup.

## [0.22.0-beta] - 2026-06-22

### Added
- **WebView2 diagnostic trace toggle** in **Tools → Options → Aefos → AI Flow**. If the
  Chat panel ever shows a blank/black screen, turn this on to capture a diagnostic log
  (`%TEMP%\aefos_comp.log`) to send with a bug report — no need to touch environment
  variables. Leave it off for normal use.

## [0.21.0-beta] - 2026-06-21

### Added
- **The Chat welcome shortcuts now do real work.** Explain, Refactor, Test, Document,
  Find and Optimize each run a focused, built-in command — **Refactor / Test / Document /
  Optimize apply their changes through the editor** so they show up in the change-review
  for you to accept or reject; Explain and Find answer read-only. They're also available
  by typing `/` in the message box.
- **Polished slash-command picker.** Typing `/` shows a tidy panel — header, scrollable
  list and a footer with the keyboard hints (↑↓ navigate · Enter run · Esc close).

### Changed
- **"Thinking…" indicator** now shows an animated robot while the assistant works, with
  cleaner spacing.
- Clicking a welcome shortcut now fills the message box directly (it previously popped an
  empty bar).

## [0.20.0-beta] - 2026-06-21

### Added
- **See what an AI edit changes before you accept it.** When the assistant edits
  your code, the change now shows inline as a **before/after diff** — the original
  lines struck out in red, stacked above the new lines in green — so you can tell at
  a glance what was replaced (works for wide and multi-line edits).
- **Per-change Approve / Reject / Annotate, right in the gutter.** Each pending change
  gets ✓ (keep), ✗ (undo) and ✎ (leave a note) controls, plus an **Approve All / Reject
  All** pill. Multiple changes accumulate without blocking the assistant.
- **Your notes reach the assistant.** A note you attach to a change is delivered back
  to the AI, tagged as approved or rejected, so it learns your feedback on each edit.
- **Available in both Chat and Terminal.** The change-review works the same in the AI
  Chat and the AI Terminal.

### Changed
- **Saving accepts pending changes.** Saving the file (or running) keeps the new text
  and clears the review markers — it never writes a half-reviewed, duplicated file.

## [0.19.1-beta] - 2026-06-20

### Fixed
- **No more crash on a click in the Chat right after it opens.** A mouse event
  arriving while the WebView host was still initialising could raise an error inside
  the IDE; mouse input is now ignored until the host is ready (and never fatal).

## [0.19.0-beta] - 2026-06-20

### Fixed
- **Chat no longer shows a black panel on machines where it failed to render.** GPU
  compositing is now **off by default** (it was the cause of the black screen on some
  GPUs/drivers/VMs — the Chat is text, so there's no visible cost), and if the WebView2
  host still can't start, the Chat **falls back to plain text with a clear "install
  WebView2" notice** instead of a black panel.
- **Docked Chat/Terminal reliably comes back.** If the pane disappears after a
  desktop/layout switch, clicking its menu entry now brings it forward again (it used
  to stay hidden until you switched profiles or restarted the IDE).
- **About dialog no longer clips its last line** (Chat and Terminal) — it sizes to
  its content.
- **Version is consistent across Chat and Terminal** (the splash/About showed
  mismatched versions before).

### Changed
- **Chat/executor settings are now editable without an open project** (on the
  Welcome page) — they are machine-global, so you can pick your AI CLI, path, model
  and log in before opening any project.
- **Smoother Chat first-open**: a dark "Loading…" placeholder replaces the brief
  black flash while the WebView2 engine warms up; the panel background paints dark
  from the first frame.
- **More tools show the reviewable diff**: inserting a method now routes through the
  same inline red/green diff (accept/reject, with an optional reason) as editing.
- **Installer only asks you to close RAD Studio when it's actually running** (no more
  unconditional prompt).

### Notes
- Advanced: set `AEFOS_WEBVIEW_ENABLE_GPU=1` to opt back into GPU compositing if your
  machine has a good GPU.

## [0.18.0-beta] - 2026-06-20

### Added
- **Reject with a reason.** When you reject an agent's inline edit, a themed
  dialog (matching the IDE's dark/light theme) asks for an optional note — and
  that note is sent back to the agent, so it learns *why* the change was refused
  instead of just *that* it was.
- **Reveal on code insertion.** Tools that write code (`AddEventHandler`,
  `InsertMethod`, insert-at-cursor) now flip the IDE to Code view and scroll to
  the freshly written method, so what the agent wrote is on-screen — not buried
  below the form's component declarations.

### Changed
- **Inline diff scrolls to the change.** When a diff appears it now jumps to the
  first changed line, so the red/green block and its Accept/Reject buttons are
  always visible (no more hunting for them).
- **Cleaner generated code.** Event handlers added by the agent are now separated
  by a single blank line (the IDE convention), not two.

### Fixed
- **Editor crash on diff preview.** Fixed an access violation (use-after-free in
  the editor's diff painting) that could crash the IDE while previewing an inline
  edit.

## [0.17.0-beta] - 2026-06-19

### Added
- **Composition-hosted WebView2** (`TAefosWebView`) for the docked Chat — renders
  smoothly while docked, fixing the blank/flicker on focus changes.
- **Provider drivers** for four AI CLIs: Claude Code, Codex, GitHub Copilot CLI, and
  Gemini, each with its own MCP wiring and remembered model.
- **Design ↔ Code (intent → view)** harness: design-mutation tools end in the Form
  Designer; code-mutation tools end in the editor.
- **Atomic `AddEventHandler`** — creates the handler in the correct section and wires
  the `.dfm` event in one step.
- Node-locked single-seat **licensing** (Community / Pro / Enterprise) with offline
  grace and a built-in trial.

### Changed
- **Inline diff** routing broadened (edit unit, replace-in-editor, full-buffer
  rewrite) with accept/reject (Tab/Esc).
- License terms moved to a proprietary **EULA** with a free Community edition
  (including internal business use).

### Security / supply chain
- Published a machine-readable **SBOM** (CycloneDX 1.5) and a **security disclosure
  policy** (coordinated vulnerability disclosure).

[Unreleased]: https://github.com/ModernDelphiWorks/Aefos/compare/v1.6.2...HEAD
[1.6.2]: https://github.com/ModernDelphiWorks/Aefos/compare/v1.6.0...v1.6.2
[1.6.0]: https://github.com/ModernDelphiWorks/Aefos/compare/v1.5.2...v1.6.0
[1.5.1]: https://github.com/ModernDelphiWorks/Aefos/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/ModernDelphiWorks/Aefos/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/ModernDelphiWorks/Aefos/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/ModernDelphiWorks/Aefos/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/ModernDelphiWorks/Aefos/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/ModernDelphiWorks/Aefos/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/ModernDelphiWorks/Aefos/compare/v0.30.0...v1.0.0
[0.30.0-beta]: https://github.com/ModernDelphiWorks/Aefos/compare/v0.29.0...v0.30.0
[0.19.1-beta]: https://github.com/ModernDelphiWorks/Aefos/compare/v0.19.0...v0.19.1
[0.19.0-beta]: https://github.com/ModernDelphiWorks/Aefos/compare/v0.18.0...v0.19.0
[0.18.0-beta]: https://github.com/ModernDelphiWorks/Aefos/compare/v0.17.0...v0.18.0
[0.17.0-beta]: https://github.com/ModernDelphiWorks/Aefos/releases/tag/v0.17.0
