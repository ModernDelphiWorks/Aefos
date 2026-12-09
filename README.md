<!--
  MAINTAINER: set these before publishing
  - Replace https://moderndelphiworks.github.io/Aefos/ with the GitHub Pages / custom-domain URL (e.g. https://aefos.pubpascal.dev)
  - Replace <REPO_URL> with https://github.com/ModernDelphiWorks/Aefos
  - Releases link assumes this repo hosts the installer as a Release asset.
  This is the PUBLIC repo: source code, downloads, the manual and the issue tracker.
-->
<div align="center">

# Aefos AI

**Your favorite AI coding CLI — living *inside* RAD Studio.**

***AEFOS** — **A**gent **E**xecution **F**low **O**rchestration **S**ystem.*

In-IDE AI **Chat** + **Terminal** for RAD Studio — every Delphi from **10 Seattle
to 13** — powered by the AI CLI you already use (Claude Code, Codex, GitHub
Copilot CLI, Gemini).

[![Version](https://img.shields.io/badge/version-1.5.1-brightgreen)](CHANGELOG.md)
[![Platform](https://img.shields.io/badge/platform-Windows-0078D6)](#requirements)
[![License](https://img.shields.io/badge/license-GPL%20v3-blue)](LICENSE)
[![CRA-ready](https://img.shields.io/badge/CRA--ready-SBOM%20%2B%20Security%20policy-success)](https://www.pubpascal.dev/packages/aefos)
[![Support](https://img.shields.io/badge/support-donate-ff69b4)](https://link.mercadopago.com.br/aefosai)

[⬇️ Download](../../releases) · [📖 User Manual](https://moderndelphiworks.github.io/Aefos/) · [🐛 Report a bug](../../issues/new/choose) · [🔒 Security](SECURITY.md) · [💙 Support Aefos](https://link.mercadopago.com.br/aefosai)

**English** · [Português (PT-BR)](README.pt-BR.md)

</div>

> **This is the public home of Aefos AI** — the source code, downloads, the user
> manual, and the issue tracker. Aefos AI is **free software under the GNU GPL v3**
> (since 5 August 2026).

## What it is

Aefos AI brings the AI command-line tools you already use **into** RAD Studio Delphi
13, with deep awareness of your project. The agent doesn't just talk — it **acts** on
the open project: edits code, builds and runs (with the debugger), drives the Form
Designer, and more.

> **Bring your own CLI.** Aefos ships **no AI model and manages no credentials** — it
> is a thin, Delphi-aware harness on top of the CLI you already run.

## Features

- 💬 **In-IDE Chat** with an **Agent mode** that acts on your project (read/edit code,
  build/run, git, live Form Designer).
- 🖥️ **Docked Terminal** (real VTerm) with a command palette, profiles, and history.
- 🔀 **Multi-provider** — Claude Code, Codex, GitHub Copilot CLI, Gemini.
- ✅ **Change review** — every AI edit shows as a **stacked before/after diff** (original
  struck out in red above the new lines in green) with per-change **accept / reject /
  annotate** controls in the gutter. Nothing is applied without your approval.
- 🎨 **Design ↔ Code** flow — add a component and watch the IDE flip to Design; add
  code and watch it flip to Code.

## Screenshots

| 💬 Chat (Agent mode) | 🖥️ Terminal |
|:---:|:---:|
| ![Aefos Chat](assets/chat.png) | ![Aefos Terminal](assets/terminal.png) |

**Change review** — see exactly what each AI edit changes, then accept, reject or
annotate it right in the editor gutter:

![Change review: stacked before/after diff with gutter accept/reject/annotate controls](assets/change-review.png)

## Build from source

Everything Aefos ships is in this repository, and it builds with no absolute
paths — package files use repo-relative sources.

```powershell
scriptsuild-packages.ps1 -Version all   # 22.0 = D11, 23.0 = D12, 37.0 = D13
installer\build-installer.ps1
```

Or open `packages/Delphi/AefosGroup.groupproj` in the IDE and build the group —
the group already carries the dependency order. Only **Chat** and **Terminal**
register UI in the IDE; the other packages are runtime dependencies.

Touched `source/lazarus/`? Run `scripts/build-lazarus.ps1` — **no other
script compiles that tree.**

```
Aefos/
├─ source/          all product source code
│  ├─ chat/         Chat BPL (Core, UI, Register)
│  ├─ terminal/     Terminal BPL (Core, UI, ThirdParty/libvterm)
│  ├─ providers/    one driver per AI CLI (Claude/Codex/Copilot/Gemini)
│  ├─ harness/      Design/Code seam (WithLiveForm, EnsureCode/DesignView)
│  ├─ webview/      composition-hosted WebView2 (TAefosWebView)
│  ├─ completion/   inline completion (ghost text)
│  ├─ data/         SQLite/FireDAC persistence
│  ├─ lazarus/      the Lazarus/FPC edition
│  ├─ compat/       shims that let units compile under both compilers
│  └─ mcp/          MCP protocol + OTA tool facade + the tool suite
├─ packages/         .dpk/.dproj (Delphi) and .lpk (Lazarus)
├─ mcps/desktop/     the out-of-process desktop MCP server
├─ cli/              the `aefos` command-line tool
├─ installer/        Inno Setup installers
├─ scripts/          build scripts
└─ docs/             technical docs + the user manual
```

| Read this | For |
|---|---|
| [`docs/architecture.md`](docs/architecture.md) | how the pieces fit, and why the MCP engine is decoupled from `ToolsAPI` |
| [`docs/build-install.md`](docs/build-install.md) | build prerequisites, package order, installing the BPLs into an IDE |
| [`docs/intent-view.md`](docs/intent-view.md) | the Design/Code rule every mutating tool enforces — the thing that makes Aefos a Delphi tool rather than a text editor |
| [`docs/mcp-tools.md`](docs/mcp-tools.md) | every MCP tool the IDE exposes to the agent |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | house style, and how to open a PR that lands |

## Documentation

📖 **[User Manual](https://moderndelphiworks.github.io/Aefos/)** (PT-BR / EN) — install, first steps, Chat, Terminal,
providers, configuration, licensing, and troubleshooting.

## Requirements

Before installing, make sure you have:

| Item | Requirement |
|------|-------------|
| **IDE** | Any RAD Studio from **Delphi 10 Seattle** (BDS 17.0) to **Delphi 13** (BDS 37.0) — Seattle, 10.1 Berlin, 10.2 Tokyo, 10.3 Rio, 10.4 Sydney, 11 Alexandria, 12 Athens, 13. The installer ships all eight and lets you pick which of your installed IDEs to install into. Aefos is an IDE plugin, so the IDE must already be installed. *Inline completion (ghost text) needs 12 or newer.* |
| **OS** | **Windows** |
| **AI CLI** | At least **one** AI coding CLI you already use: Claude Code, Codex, GitHub Copilot CLI, or Gemini. *Aefos brings no AI model — you bring your own CLI.* |
| **WebView2** | [Microsoft Edge WebView2 Runtime](https://aka.ms/webview2) — used for the rich Chat. **The installer provisions it automatically;** you don't need to install it yourself. |

## Install (step by step)

> 💡 First time? Just follow these five steps — it's a normal Windows installer,
> per-user, **no administrator rights needed**.

1. **Download** the latest installer from **[Releases](../../releases)** —
   the file is named `Aefos-Setup-<version>.exe` (e.g. `Aefos-Setup-0.19.1.exe`).
   You can also grab the `.sha256` next to it to verify the download.
2. **Close RAD Studio completely.** The installer copies and registers the IDE
   packages, so the IDE must be closed (it will tell you if it's still open).
3. **Run `Aefos-Setup-<version>.exe`.** It installs per-user into
   `%LOCALAPPDATA%\Aefos` and, if the WebView2 Runtime is missing, installs it for you.
4. **Start RAD Studio** again.
5. Open the panels from the **View** menu: **View → Aefos AI (Chat)** and/or
   **View → Aefos AI (Terminal)**.

### Connect your AI CLI (first run)

The Chat talks to the AI CLI you already use. Point Aefos at it once:

1. **Tools → Options → Aefos → AI Chat** (this is editable right away — you don't even
   need a project open).
2. Pick your **Executor** (Claude Code / Codex / GitHub Copilot CLI / Gemini), set its
   **path** and **model**, and **log in** to that CLI if it asks.
3. Open **View → Aefos AI (Chat)** and start typing.

## License

**Aefos AI is free software under the [GNU GPL v3](LICENSE)** — all of it. There
is no key, no activation, no trial and no edition: every feature is in the build
you download, including the Terminal, the MCP server and the agent tools.

Three additional permissions are granted under GPLv3 section 7 (see
[`ADDITIONAL-PERMISSIONS.md`](ADDITIONAL-PERMISSIONS.md)):

1. **The code Aefos writes for you is yours**, under any licence you choose —
   using Aefos places no obligation on what you build.
2. **Linking with the RAD Studio libraries** a design-time package cannot exist
   without is expressly allowed.
3. **The [Components Suite](components/) may be incorporated into closed,
   commercial software.** It is a library meant to live inside somebody else's
   ERP, so you may embed it, change it without publishing the change, and ship
   your product under proprietary terms. The one case it does not cover is
   building a *competing developer tool* with it behind closed source — that is
   still allowed, but under the plain GPL, with the source open and the credit
   given.

One thing is asked in return, under GPLv3 section 7(b): **attribution** — keep
the notices, and name Aefos AI where your product lists the third-party software
it uses.

The licence that governed the software before 5 August 2026, when it was
proprietary, is kept for the record in [`EULA-historical.md`](EULA-historical.md).

The **code** is GPL v3; the **name and logo are not** — a fork is welcome, but it
is not "Aefos AI". See [`TRADEMARK.md`](TRADEMARK.md). Contributors sign a short
[CLA](CLA.md) and keep the copyright to their own work.

## Updating, reinstalling & moving to another machine

Close RAD Studio and run the new `Aefos-Setup-*.exe` over the old one. That is the
whole procedure — for an update, a reinstall, or a move to a different machine.
Nothing is bound to a machine any more, so there is nothing to deactivate or
transfer.

Full walkthrough in the [User Manual](https://moderndelphiworks.github.io/Aefos/).

<div align="center">

## ❤️ Support Aefos

**Aefos AI is free software (GPL v3) — built and maintained by one developer.**

### **[→ Donate / Sponsor Aefos AI ←](https://link.mercadopago.com.br/aefosai)**

*Any amount, any payment method — you choose both. Card, Pix or boleto.*

**In Brazil? Pix goes further** — it reaches the project with no processor fee.

<img src="assets/pix-qr.png" alt="Pix QR code — Aefos AI" width="220">

**Pix key (random):** `4b155305-2671-4c39-8d58-7b9b5c428e18`

</div>

If Aefos saves you or your team time, **please consider donating.** There is no
paywall and no paid tier to upgrade to: every feature is in the build you
download. What keeps it maintained, keeps it working across new RAD Studio
releases and keeps the roadmap moving are donations and the AI subscriptions its
own development runs on, which one person pays for.

**Companies:** using Aefos internally costs you nothing and obliges you to
nothing. If it is part of your toolchain, sponsoring it is the cheapest way to
keep it alive, and sponsorship is invoiceable where a personal payment link is
not — ask and it will be sorted. Contributions in code are just as welcome as
money; see [CONTRIBUTING.md](CONTRIBUTING.md).

---

## Reporting bugs & requests

- 🐛 **[Open an issue](../../issues/new/choose)** — please read the
  [Submission Terms](TERMS-ISSUES.md) first (short, important).
- 🔒 **Security vulnerability?** Do **not** open a public issue — follow
  [SECURITY.md](SECURITY.md).
- ❓ Questions / help: see [SUPPORT.md](SUPPORT.md).

## Supply-chain transparency (CRA-ready)

- 📦 **SBOM** — a machine-readable Software Bill of Materials (CycloneDX 1.5) is
  published under [`sbom/`](sbom/).
- 🔒 **Security disclosure policy** — [SECURITY.md](SECURITY.md).
- 📝 **Actively maintained** — see the [CHANGELOG](CHANGELOG.md).
- 📜 **Third-party licenses** — [THIRD-PARTY-NOTICES.txt](THIRD-PARTY-NOTICES.txt).

## Privacy & license

- 📜 [License](LICENSE) — GNU GPL v3, with [additional permissions](ADDITIONAL-PERMISSIONS.md) (including: the [Components Suite](components/) may be embedded in closed commercial products).
- 🔐 [Privacy Policy](PRIVACY.md) ([PT-BR](PRIVACY.pt-BR.md)) — LGPD-aligned.

---

<div align="center">
Distributed via <a href="https://www.pubpascal.dev">PubPascal</a> · © 2026 Aefos AI (TecSis Info)
</div>
